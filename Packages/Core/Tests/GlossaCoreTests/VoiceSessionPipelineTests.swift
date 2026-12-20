import Foundation
import XCTest
@testable import GlossaCore

final class VoiceSessionPipelineTests: XCTestCase {
    func testPipelinePersistsUtteranceCapsToastAtTwoAndInjectsGlossary() async throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)
        try repo.upsertGlossaryTerm(term: "Sanity", hint: "Headless CMS")

        let tempAudio = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-test-\(UUID().uuidString).wav")
        try WAVEncoder.encode(samples: [0.1, -0.1, 0.2]).write(to: tempAudio)
        defer { try? FileManager.default.removeItem(at: tempAudio) }

        let stubProvider = StubVoiceProvider(
            result: .success(
                VoiceProcessResult(
                    rawTranscript: "sync 那个定价目录 with sanity and fixing bug",
                    finalText: "Sync the pricing catalog with Sanity and fix the bug.",
                    corrections: [
                        CorrectionItem(original: "那个定价目录", improved: "the pricing catalog", type: .zhGap, note: "商业目录常用"),
                        CorrectionItem(original: "fixing bug", improved: "fix the bug", type: .grammar, note: "并列祈使句用原形"),
                        CorrectionItem(original: "with sanity", improved: "with Sanity", type: .phrasing, note: "保留专有名词大小写"),
                    ]
                )
            )
        )

        let pipeline = VoiceSessionPipeline(provider: stubProvider, repository: repo)
        let output = try await pipeline.process(
            VoiceSessionInput(
                audioFileURL: tempAudio,
                audioDurationMs: 2800,
                mode: .coding,
                appContext: AppContext(bundleIdentifier: "com.todesktop.cursor", appName: "Cursor"),
                modelID: "gemini-3.8-flash",
                thinkingLevel: .off
            )
        )

        XCTAssertFalse(output.isEmptySpeech)
        XCTAssertEqual(output.finalText, "Sync the pricing catalog with Sanity and fix the bug.")
        XCTAssertEqual(output.expressions.count, 3)
        XCTAssertEqual(output.toastExpressions.count, 2)
        XCTAssertEqual(output.utterance?.sourceAppName, "Cursor")

        // Verify glossary was passed into the provider's systemInstruction
        let capturedRequest = await stubProvider.lastRequest
        XCTAssertTrue(capturedRequest?.systemInstruction.contains("Sanity: Headless CMS") == true)

        // Verify SQLite has both utterance and 3 expressions
        XCTAssertEqual(try repo.fetchRecentUtterances(limit: 5).count, 1)
        XCTAssertEqual(try repo.fetchAllExpressions(limit: 10).count, 3)
    }

    func testEmptySpeechSkipsPersistence() async throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)

        let tempAudio = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-silent-\(UUID().uuidString).wav")
        try Data([0x01, 0x02, 0x03]).write(to: tempAudio)
        defer { try? FileManager.default.removeItem(at: tempAudio) }

        let stub = StubVoiceProvider(
            result: .success(VoiceProcessResult(rawTranscript: "", finalText: "   ", corrections: []))
        )
        let pipeline = VoiceSessionPipeline(provider: stub, repository: repo)
        let output = try await pipeline.process(
            VoiceSessionInput(audioFileURL: tempAudio, audioDurationMs: 900)
        )

        XCTAssertTrue(output.isEmptySpeech)
        XCTAssertNil(output.utterance)
        XCTAssertTrue(try repo.fetchRecentUtterances(limit: 5).isEmpty)
    }

    func testProviderFailurePreservesAudioFileForRetry() async throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)

        let tempAudio = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-fail-\(UUID().uuidString).wav")
        try Data([0x01, 0x02, 0x03]).write(to: tempAudio)
        defer { try? FileManager.default.removeItem(at: tempAudio) }

        let stub = StubVoiceProvider(result: .failure(GlossaAPIError.networkError("offline")))
        let pipeline = VoiceSessionPipeline(provider: stub, repository: repo)

        do {
            _ = try await pipeline.process(
                VoiceSessionInput(audioFileURL: tempAudio, audioDurationMs: 1200)
            )
            XCTFail("Expected network error")
        } catch let error as GlossaAPIError {
            XCTAssertEqual(error, .networkError("offline"))
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: tempAudio.path))
        XCTAssertTrue(try repo.fetchRecentUtterances(limit: 5).isEmpty)
    }

    func testRejectsAudioExceedingInlineSizeLimitBeforeCallingProvider() async throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)

        let tempAudio = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-oversize-\(UUID().uuidString).wav")
        try Data(repeating: 0x01, count: 2048).write(to: tempAudio)
        defer { try? FileManager.default.removeItem(at: tempAudio) }

        let stub = StubVoiceProvider(
            result: .success(VoiceProcessResult(rawTranscript: "a", finalText: "A", corrections: []))
        )
        let pipeline = VoiceSessionPipeline(
            provider: stub,
            repository: repo,
            maxInlineAudioBytes: 1024
        )

        do {
            _ = try await pipeline.process(VoiceSessionInput(audioFileURL: tempAudio, audioDurationMs: 600_000))
            XCTFail("Expected audioTooLarge error")
        } catch let error as VoiceSessionPipelineError {
            if case .audioTooLarge = error {
                // Expected
            } else {
                XCTFail("Unexpected pipeline error: \(error)")
            }
        }

        let called = await stub.lastRequest
        XCTAssertNil(called)
    }
}

private actor StubVoiceProvider: VoiceProcessingProvider {
    nonisolated let providerID = "stub-gemini"
    private let result: Result<VoiceProcessResult, Error>
    private(set) var lastRequest: VoiceProcessRequest?

    init(result: Result<VoiceProcessResult, Error>) {
        self.result = result
    }

    func processVoice(_ request: VoiceProcessRequest) async throws -> VoiceProcessResult {
        lastRequest = request
        return try result.get()
    }

    func fetchAvailableModels() async throws -> [String] {
        ["gemini-3.8-flash"]
    }
}
