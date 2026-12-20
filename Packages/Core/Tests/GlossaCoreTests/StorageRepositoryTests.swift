import XCTest
@testable import GlossaCore

final class StorageRepositoryTests: XCTestCase {
    func testExpressionDeduplicatorNormalizesCaseSpacingAndOuterPunctuation() {
        let k1 = ExpressionDeduplicator.normalizedKey(
            original: "  Mapping the   service ID. ",
            improved: "to map the service ID!"
        )
        let k2 = ExpressionDeduplicator.normalizedKey(
            original: "mapping the service id",
            improved: "  To Map   the Service ID "
        )
        XCTAssertEqual(k1, "mapping the service id=>to map the service id")
        XCTAssertEqual(k1, k2)

        let zhKey = ExpressionDeduplicator.normalizedKey(
            original: " 那个下拉菜单， ",
            improved: "a dropdown menu"
        )
        XCTAssertEqual(zhKey, "那个下拉菜单=>a dropdown menu")
    }

    func testSaveVoiceSessionPersistsUtteranceAndDeduplicatesExpressions() throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)

        let t1 = Date(timeIntervalSince1970: 1_766_200_000)
        let t2 = t1.addingTimeInterval(120)

        let u1 = UtteranceRecord(
            id: "u1",
            createdAt: t1,
            sourceAppBundleID: "com.todesktop.cursor",
            sourceAppName: "Cursor",
            mode: .coding,
            rawTranscript: "add 那个下拉菜单 to mapping service id",
            finalText: "Add a dropdown menu to map the service ID.",
            provider: "gemini",
            model: "gemini-3.8-flash",
            audioDurationMs: 3200,
            latencyMs: 910
        )
        let c1 = [
            CorrectionItem(original: "那个下拉菜单", improved: "a dropdown menu", type: .zhGap, note: "UI 组件常用表达"),
            CorrectionItem(original: "mapping service id", improved: "to map the service ID", type: .grammar, note: "表目的用不定式"),
        ]

        let saved1 = try repo.saveVoiceSession(utterance: u1, corrections: c1)
        XCTAssertEqual(saved1.count, 2)
        XCTAssertEqual(saved1[0].occurrenceCount, 1)

        // Mark first expression as mastered, then stumble on the same expression again
        try repo.setExpressionStatus(id: saved1[0].id, status: .mastered)

        let u2 = UtteranceRecord(
            id: "u2",
            createdAt: t2,
            sourceAppBundleID: "com.todesktop.cursor",
            sourceAppName: "Cursor",
            mode: .coding,
            rawTranscript: "update 那个下拉菜单 styling",
            finalText: "Update a dropdown menu styling.",
            provider: "gemini",
            model: "gemini-3.8-flash",
            audioDurationMs: 2100,
            latencyMs: 740
        )
        let c2 = [
            CorrectionItem(original: " 那个下拉菜单 ", improved: "A Dropdown Menu", type: .zhGap, note: "UI 控件表达"),
        ]

        let saved2 = try repo.saveVoiceSession(utterance: u2, corrections: c2)
        XCTAssertEqual(saved2.count, 1)
        XCTAssertEqual(saved2[0].id, saved1[0].id)
        XCTAssertEqual(saved2[0].occurrenceCount, 2)
        XCTAssertEqual(saved2[0].status, .new)
        XCTAssertEqual(saved2[0].utteranceID, "u2")
        XCTAssertEqual(saved2[0].lastSeenAt.timeIntervalSince1970, t2.timeIntervalSince1970, accuracy: 0.01)

        let recent = try repo.fetchRecentUtterances(limit: 10)
        XCTAssertEqual(recent.map(\.id), ["u2", "u1"])

        let allExpressions = try repo.fetchAllExpressions(limit: 10)
        XCTAssertEqual(allExpressions.count, 2)
    }

    func testTodayFilteringAndStatsRespectCalendarBoundaries() throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let todayNoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12, minute: 0))!
        let yesterdayNoon = calendar.date(byAdding: .day, value: -1, to: todayNoon)!

        let yesterdayUtterance = UtteranceRecord(
            id: "old",
            createdAt: yesterdayNoon,
            rawTranscript: "old raw",
            finalText: "Old final",
            provider: "gemini",
            model: "gemini-3.8-flash",
            audioDurationMs: 1000,
            latencyMs: 500
        )
        try repo.saveVoiceSession(
            utterance: yesterdayUtterance,
            corrections: [CorrectionItem(original: "旧词", improved: "old term", type: .zhGap, note: "旧记录")]
        )

        let todayUtterance = UtteranceRecord(
            id: "today",
            createdAt: todayNoon,
            rawTranscript: "today raw",
            finalText: "Today final",
            provider: "gemini",
            model: "gemini-3.8-flash",
            audioDurationMs: 1500,
            latencyMs: 600
        )
        let todayExpressions = try repo.saveVoiceSession(
            utterance: todayUtterance,
            corrections: [
                CorrectionItem(original: "新词1", improved: "new term 1", type: .zhGap, note: "今天1"),
                CorrectionItem(original: "新词2", improved: "new term 2", type: .phrasing, note: "今天2"),
            ]
        )
        try repo.setExpressionStatus(id: todayExpressions[0].id, status: .mastered)

        let fetchedUtterances = try repo.fetchTodayUtterances(referenceDate: todayNoon, calendar: calendar)
        XCTAssertEqual(fetchedUtterances.map(\.id), ["today"])

        let fetchedExpressions = try repo.fetchTodayExpressions(referenceDate: todayNoon, calendar: calendar)
        XCTAssertEqual(fetchedExpressions.count, 2)

        let stats = try repo.todayStats(referenceDate: todayNoon, calendar: calendar)
        XCTAssertEqual(stats, TodayStats(utteranceCount: 1, expressionCount: 2, masteredCount: 1))

        let sevenDayStats = try repo.statsForRecentDays(days: 7, referenceDate: todayNoon, calendar: calendar)
        XCTAssertEqual(sevenDayStats, TodayStats(utteranceCount: 2, expressionCount: 3, masteredCount: 1))

        let todayByUtterance = try repo.fetchExpressions(forUtteranceID: "today")
        XCTAssertEqual(todayByUtterance.count, 2)
    }

    func testGlossarySeedUpsertAndDelete() throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)

        try repo.seedDefaultGlossaryIfNeeded()
        let seeded = try repo.fetchGlossary()
        XCTAssertGreaterThanOrEqual(seeded.count, 5)
        XCTAssertTrue(seeded.contains(where: { $0.term == "TypeScript" }))

        // Calling seed again is idempotent
        try repo.seedDefaultGlossaryIfNeeded()
        XCTAssertEqual(try repo.fetchGlossary().count, seeded.count)

        // Upsert new term and update hint case-insensitively
        let added = try repo.upsertGlossaryTerm(term: "Sanity CMS", hint: "Headless CMS")
        let updated = try repo.upsertGlossaryTerm(term: "sanity cms", hint: "Structured content platform")
        XCTAssertEqual(updated.id, added.id)
        XCTAssertEqual(updated.hint, "Structured content platform")

        try repo.deleteGlossaryTerm(id: added.id)
        XCTAssertFalse(try repo.fetchGlossary().contains(where: { $0.id == added.id }))
    }

    func testDatabaseManagerAtPathCreatesParentDirReopensAndEnforcesForeignKeys() throws {
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-db-test-\(UUID().uuidString)", isDirectory: true)
        let dbPath = rootDir.appendingPathComponent("nested/glossa.sqlite").path
        defer { try? FileManager.default.removeItem(at: rootDir) }

        do {
            let db = try DatabaseManager.atPath(dbPath)
            let repo = SQLiteStorageRepository(databaseManager: db)
            let utterance = UtteranceRecord(
                id: "disk-u1",
                rawTranscript: "hello",
                finalText: "Hello.",
                provider: "gemini",
                model: "gemini-3.8-flash",
                audioDurationMs: 1000,
                latencyMs: 300
            )
            try repo.saveVoiceSession(
                utterance: utterance,
                corrections: [CorrectionItem(original: "a", improved: "b", type: .phrasing, note: "n")]
            )
        }

        // Reopen existing database on disk and verify persistence + foreign key cascade
        let reopened = try DatabaseManager.atPath(dbPath)
        let repo2 = SQLiteStorageRepository(databaseManager: reopened)
        XCTAssertEqual(try repo2.fetchRecentUtterances(limit: 5).map(\.id), ["disk-u1"])
        XCTAssertEqual(try repo2.fetchAllExpressions(limit: 5).count, 1)

        try reopened.dbQueue.write { db in
            try db.execute(sql: "DELETE FROM utterances WHERE id = 'disk-u1'")
        }
        XCTAssertTrue(try repo2.fetchAllExpressions(limit: 5).isEmpty)
    }
}
