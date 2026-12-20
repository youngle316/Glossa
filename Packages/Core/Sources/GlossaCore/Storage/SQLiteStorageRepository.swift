import Foundation
import GRDB

public protocol StorageRepository: Sendable {
    func seedDefaultGlossaryIfNeeded() throws
    @discardableResult
    func saveVoiceSession(
        utterance: UtteranceRecord,
        corrections: [CorrectionItem],
        contextSentenceOverride: String?
    ) throws -> [ExpressionRecord]
    func fetchTodayUtterances(referenceDate: Date, calendar: Calendar) throws -> [UtteranceRecord]
    func fetchRecentUtterances(limit: Int) throws -> [UtteranceRecord]
    func fetchTodayExpressions(referenceDate: Date, calendar: Calendar) throws -> [ExpressionRecord]
    func fetchAllExpressions(limit: Int) throws -> [ExpressionRecord]
    func fetchExpressions(forUtteranceID utteranceID: String) throws -> [ExpressionRecord]
    func setExpressionStatus(id: String, status: ExpressionStatus) throws
    func fetchGlossary() throws -> [GlossaryTerm]
    @discardableResult
    func upsertGlossaryTerm(term: String, hint: String) throws -> GlossaryTerm
    func deleteGlossaryTerm(id: String) throws
    func todayStats(referenceDate: Date, calendar: Calendar) throws -> TodayStats
    func statsForRecentDays(days: Int, referenceDate: Date, calendar: Calendar) throws -> TodayStats
}

public extension StorageRepository {
    @discardableResult
    func saveVoiceSession(
        utterance: UtteranceRecord,
        corrections: [CorrectionItem]
    ) throws -> [ExpressionRecord] {
        try saveVoiceSession(utterance: utterance, corrections: corrections, contextSentenceOverride: nil)
    }
}

public final class DatabaseManager: @unchecked Sendable {
    public let dbQueue: DatabaseQueue

    public init(dbQueue: DatabaseQueue) throws {
        self.dbQueue = dbQueue
        try Self.migrator.migrate(dbQueue)
    }

    public static func inMemory() throws -> DatabaseManager {
        try DatabaseManager(dbQueue: DatabaseQueue())
    }

    public static func atPath(_ path: String) throws -> DatabaseManager {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        return try DatabaseManager(dbQueue: DatabaseQueue(path: path, configuration: config))
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial_schema") { db in
            try db.create(table: "utterances") { t in
                t.column("id", .text).primaryKey()
                t.column("created_at", .double).notNull().indexed()
                t.column("source_app_bundle_id", .text)
                t.column("source_app_name", .text)
                t.column("mode", .text).notNull()
                t.column("raw_transcript", .text).notNull()
                t.column("final_text", .text).notNull()
                t.column("provider", .text).notNull()
                t.column("model", .text).notNull()
                t.column("audio_duration_ms", .integer).notNull()
                t.column("latency_ms", .integer).notNull()
                t.column("audio_file_path", .text)
            }

            try db.create(table: "expressions") { t in
                t.column("id", .text).primaryKey()
                t.column("utterance_id", .text).notNull()
                    .references("utterances", onDelete: .cascade)
                t.column("original", .text).notNull()
                t.column("improved", .text).notNull()
                t.column("normalized_key", .text).notNull().unique()
                t.column("type", .text).notNull()
                t.column("note", .text).notNull()
                t.column("context_sentence", .text).notNull()
                t.column("occurrence_count", .integer).notNull().defaults(to: 1)
                t.column("status", .text).notNull().defaults(to: ExpressionStatus.new.rawValue)
                t.column("created_at", .double).notNull()
                t.column("last_seen_at", .double).notNull().indexed()
            }

            try db.create(table: "glossary") { t in
                t.column("id", .text).primaryKey()
                t.column("term", .text).notNull().collate(.nocase).unique()
                t.column("hint", .text).notNull().defaults(to: "")
                t.column("created_at", .double).notNull()
            }
        }

        return migrator
    }
}

public enum StorageRepositoryError: Error, LocalizedError, Sendable {
    case emptyGlossaryTerm

    public var errorDescription: String? {
        switch self {
        case .emptyGlossaryTerm:
            return "Glossary term cannot be empty."
        }
    }
}

public final class SQLiteStorageRepository: StorageRepository, @unchecked Sendable {
    private let databaseManager: DatabaseManager

    private static let defaultGlossarySeeds: [(term: String, hint: String)] = [
        ("TypeScript", "Typed JavaScript language"),
        ("Next.js", "React full-stack framework"),
        ("Supabase", "Postgres backend platform"),
        ("Tailwind CSS", "Utility-first CSS framework"),
        ("Sanity", "Headless CMS"),
        ("pnpm", "Node package manager"),
        ("SwiftUI", "Apple declarative UI framework"),
        ("Cursor", "AI code editor"),
        ("Substack", "Newsletter and essay platform"),
    ]

    public init(databaseManager: DatabaseManager) {
        self.databaseManager = databaseManager
    }

    public func seedDefaultGlossaryIfNeeded() throws {
        try databaseManager.dbQueue.write { db in
            let existingCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM glossary") ?? 0
            guard existingCount == 0 else { return }

            let now = Date().timeIntervalSince1970
            for item in Self.defaultGlossarySeeds {
                try db.execute(
                    sql: """
                    INSERT OR IGNORE INTO glossary (id, term, hint, created_at)
                    VALUES (?, ?, ?, ?)
                    """,
                    arguments: [UUID().uuidString, item.term, item.hint, now]
                )
            }
        }
    }

    @discardableResult
    public func saveVoiceSession(
        utterance: UtteranceRecord,
        corrections: [CorrectionItem],
        contextSentenceOverride: String? = nil
    ) throws -> [ExpressionRecord] {
        let trimmedOverride = contextSentenceOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedContextSentence = (trimmedOverride?.isEmpty == false) ? trimmedOverride! : utterance.finalText
        return try databaseManager.dbQueue.write { db in
            try db.execute(
                sql: """
                INSERT INTO utterances (
                    id, created_at, source_app_bundle_id, source_app_name, mode,
                    raw_transcript, final_text, provider, model,
                    audio_duration_ms, latency_ms, audio_file_path
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    utterance.id,
                    utterance.createdAt.timeIntervalSince1970,
                    utterance.sourceAppBundleID,
                    utterance.sourceAppName,
                    utterance.mode.rawValue,
                    utterance.rawTranscript,
                    utterance.finalText,
                    utterance.provider,
                    utterance.model,
                    utterance.audioDurationMs,
                    utterance.latencyMs,
                    utterance.audioFilePath,
                ]
            )

            var persisted: [ExpressionRecord] = []
            var seenKeysInSession = Set<String>()
            let timestamp = utterance.createdAt.timeIntervalSince1970

            for correction in corrections {
                let original = correction.original.trimmingCharacters(in: .whitespacesAndNewlines)
                let improved = correction.improved.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !original.isEmpty, !improved.isEmpty else { continue }

                let key = ExpressionDeduplicator.normalizedKey(original: original, improved: improved)
                guard seenKeysInSession.insert(key).inserted else { continue }

                if let existingRow = try Row.fetchOne(
                    db,
                    sql: "SELECT * FROM expressions WHERE normalized_key = ?",
                    arguments: [key]
                ) {
                    let existingID: String = existingRow["id"]
                    let nextCount = (existingRow["occurrence_count"] as Int) + 1
                    let createdAtSeconds: Double = existingRow["created_at"]

                    try db.execute(
                        sql: """
                        UPDATE expressions
                        SET utterance_id = ?,
                            original = ?,
                            improved = ?,
                            type = ?,
                            note = ?,
                            context_sentence = ?,
                            occurrence_count = ?,
                            status = ?,
                            last_seen_at = ?
                        WHERE id = ?
                        """,
                        arguments: [
                            utterance.id,
                            original,
                            improved,
                            correction.type.rawValue,
                            correction.note,
                            resolvedContextSentence,
                            nextCount,
                            ExpressionStatus.new.rawValue,
                            timestamp,
                            existingID,
                        ]
                    )

                    persisted.append(
                        ExpressionRecord(
                            id: existingID,
                            utteranceID: utterance.id,
                            original: original,
                            improved: improved,
                            normalizedKey: key,
                            type: correction.type,
                            note: correction.note,
                            contextSentence: resolvedContextSentence,
                            occurrenceCount: nextCount,
                            status: .new,
                            createdAt: Date(timeIntervalSince1970: createdAtSeconds),
                            lastSeenAt: utterance.createdAt
                        )
                    )
                } else {
                    let newID = UUID().uuidString
                    try db.execute(
                        sql: """
                        INSERT INTO expressions (
                            id, utterance_id, original, improved, normalized_key,
                            type, note, context_sentence, occurrence_count,
                            status, created_at, last_seen_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        arguments: [
                            newID,
                            utterance.id,
                            original,
                            improved,
                            key,
                            correction.type.rawValue,
                            correction.note,
                            resolvedContextSentence,
                            1,
                            ExpressionStatus.new.rawValue,
                            timestamp,
                            timestamp,
                        ]
                    )

                    persisted.append(
                        ExpressionRecord(
                            id: newID,
                            utteranceID: utterance.id,
                            original: original,
                            improved: improved,
                            normalizedKey: key,
                            type: correction.type,
                            note: correction.note,
                            contextSentence: resolvedContextSentence,
                            occurrenceCount: 1,
                            status: .new,
                            createdAt: utterance.createdAt,
                            lastSeenAt: utterance.createdAt
                        )
                    )
                }
            }

            return persisted
        }
    }

    public func fetchTodayUtterances(
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [UtteranceRecord] {
        let start = calendar.startOfDay(for: referenceDate).timeIntervalSince1970
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate))?
            .timeIntervalSince1970 ?? (start + 86_400)

        return try databaseManager.dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT * FROM utterances
                WHERE created_at >= ? AND created_at < ?
                ORDER BY created_at DESC
                """,
                arguments: [start, end]
            )
            return rows.map(Self.utterance(from:))
        }
    }

    public func fetchRecentUtterances(limit: Int) throws -> [UtteranceRecord] {
        try databaseManager.dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM utterances ORDER BY created_at DESC LIMIT ?",
                arguments: [max(1, limit)]
            )
            return rows.map(Self.utterance(from:))
        }
    }

    public func fetchTodayExpressions(
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [ExpressionRecord] {
        let start = calendar.startOfDay(for: referenceDate).timeIntervalSince1970
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate))?
            .timeIntervalSince1970 ?? (start + 86_400)

        return try databaseManager.dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT * FROM expressions
                WHERE last_seen_at >= ? AND last_seen_at < ?
                ORDER BY last_seen_at DESC
                """,
                arguments: [start, end]
            )
            return rows.map(Self.expression(from:))
        }
    }

    public func fetchAllExpressions(limit: Int) throws -> [ExpressionRecord] {
        try databaseManager.dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM expressions ORDER BY last_seen_at DESC, occurrence_count DESC LIMIT ?",
                arguments: [max(1, limit)]
            )
            return rows.map(Self.expression(from:))
        }
    }

    public func fetchExpressions(forUtteranceID utteranceID: String) throws -> [ExpressionRecord] {
        try databaseManager.dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM expressions WHERE utterance_id = ? ORDER BY last_seen_at DESC",
                arguments: [utteranceID]
            )
            return rows.map(Self.expression(from:))
        }
    }

    public func setExpressionStatus(id: String, status: ExpressionStatus) throws {
        try databaseManager.dbQueue.write { db in
            try db.execute(
                sql: "UPDATE expressions SET status = ? WHERE id = ?",
                arguments: [status.rawValue, id]
            )
        }
    }

    public func fetchGlossary() throws -> [GlossaryTerm] {
        try databaseManager.dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM glossary ORDER BY term COLLATE NOCASE ASC"
            )
            return rows.map { row in
                GlossaryTerm(
                    id: row["id"],
                    term: row["term"],
                    hint: row["hint"],
                    createdAt: Date(timeIntervalSince1970: row["created_at"])
                )
            }
        }
    }

    @discardableResult
    public func upsertGlossaryTerm(term: String, hint: String) throws -> GlossaryTerm {
        let cleanedTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTerm.isEmpty else {
            throw StorageRepositoryError.emptyGlossaryTerm
        }
        let cleanedHint = hint.trimmingCharacters(in: .whitespacesAndNewlines)

        return try databaseManager.dbQueue.write { db in
            if let existing = try Row.fetchOne(
                db,
                sql: "SELECT * FROM glossary WHERE term = ? COLLATE NOCASE",
                arguments: [cleanedTerm]
            ) {
                let id: String = existing["id"]
                let createdAt: Double = existing["created_at"]
                try db.execute(
                    sql: "UPDATE glossary SET term = ?, hint = ? WHERE id = ?",
                    arguments: [cleanedTerm, cleanedHint, id]
                )
                return GlossaryTerm(
                    id: id,
                    term: cleanedTerm,
                    hint: cleanedHint,
                    createdAt: Date(timeIntervalSince1970: createdAt)
                )
            } else {
                let id = UUID().uuidString
                let now = Date()
                try db.execute(
                    sql: "INSERT INTO glossary (id, term, hint, created_at) VALUES (?, ?, ?, ?)",
                    arguments: [id, cleanedTerm, cleanedHint, now.timeIntervalSince1970]
                )
                return GlossaryTerm(id: id, term: cleanedTerm, hint: cleanedHint, createdAt: now)
            }
        }
    }

    public func deleteGlossaryTerm(id: String) throws {
        try databaseManager.dbQueue.write { db in
            try db.execute(sql: "DELETE FROM glossary WHERE id = ?", arguments: [id])
        }
    }

    public func todayStats(
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> TodayStats {
        try statsForRecentDays(days: 1, referenceDate: referenceDate, calendar: calendar)
    }

    public func statsForRecentDays(
        days: Int,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> TodayStats {
        let clampedDays = max(1, days)
        let todayStart = calendar.startOfDay(for: referenceDate)
        let startDate = calendar.date(byAdding: .day, value: -(clampedDays - 1), to: todayStart) ?? todayStart
        let endDate = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)

        let start = startDate.timeIntervalSince1970
        let end = endDate.timeIntervalSince1970

        return try databaseManager.dbQueue.read { db in
            let utteranceCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM utterances WHERE created_at >= ? AND created_at < ?",
                arguments: [start, end]
            ) ?? 0
            let expressionCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM expressions WHERE last_seen_at >= ? AND last_seen_at < ?",
                arguments: [start, end]
            ) ?? 0
            let masteredCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM expressions WHERE last_seen_at >= ? AND last_seen_at < ? AND status = ?",
                arguments: [start, end, ExpressionStatus.mastered.rawValue]
            ) ?? 0
            return TodayStats(
                utteranceCount: utteranceCount,
                expressionCount: expressionCount,
                masteredCount: masteredCount
            )
        }
    }

    private static func utterance(from row: Row) -> UtteranceRecord {
        UtteranceRecord(
            id: row["id"],
            createdAt: Date(timeIntervalSince1970: row["created_at"]),
            sourceAppBundleID: row["source_app_bundle_id"],
            sourceAppName: row["source_app_name"],
            mode: InputMode(rawValue: row["mode"]) ?? .coding,
            rawTranscript: row["raw_transcript"],
            finalText: row["final_text"],
            provider: row["provider"],
            model: row["model"],
            audioDurationMs: row["audio_duration_ms"],
            latencyMs: row["latency_ms"],
            audioFilePath: row["audio_file_path"]
        )
    }

    private static func expression(from row: Row) -> ExpressionRecord {
        ExpressionRecord(
            id: row["id"],
            utteranceID: row["utterance_id"],
            original: row["original"],
            improved: row["improved"],
            normalizedKey: row["normalized_key"],
            type: CorrectionType(rawValue: row["type"]) ?? .phrasing,
            note: row["note"],
            contextSentence: row["context_sentence"],
            occurrenceCount: row["occurrence_count"],
            status: ExpressionStatus(rawValue: row["status"]) ?? .new,
            createdAt: Date(timeIntervalSince1970: row["created_at"]),
            lastSeenAt: Date(timeIntervalSince1970: row["last_seen_at"])
        )
    }
}
