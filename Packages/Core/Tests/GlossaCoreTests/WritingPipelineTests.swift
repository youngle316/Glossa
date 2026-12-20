import Foundation
import XCTest
@testable import GlossaCore

final class WritingPipelineTests: XCTestCase {
    override func tearDown() {
        TextMockURLProtocol.reset()
        super.tearDown()
    }

    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TextMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testGeminiTextProviderPolishWritingBuildsSchemaFiltersThoughtsAndDecodes() async throws {
        let payload = """
        {
          "candidates": [{
            "content": {
              "parts": [
                { "thought": true, "text": "Checking grammar..." },
                { "text": "{\\"minimal_text\\":\\"Please change the pinned panel's background color.\\",\\"natural_text\\":\\"Could you adjust the pinned panel's background color?\\",\\"summary_note\\":\\"补充所有格并优化请求语气\\",\\"corrections\\":[{\\"original\\":\\"pinned panel background color\\",\\"improved\\":\\"pinned panel's background color\\",\\"type\\":\\"grammar\\",\\"note\\":\\"所有格修饰更自然\\"}]}" }
              ]
            }
          }]
        }
        """

        TextMockURLProtocol.setHandler { request in
            XCTAssertEqual(
                request.url?.absoluteString,
                "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent"
            )
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "test-key")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.textBodyBytes()) as? [String: Any])
            let genConfig = try XCTUnwrap(body["generationConfig"] as? [String: Any])
            XCTAssertEqual(genConfig["responseMimeType"] as? String, "application/json")
            let thinking = try XCTUnwrap(genConfig["thinkingConfig"] as? [String: Any])
            XCTAssertEqual(thinking["thinkingLevel"] as? String, "low")

            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let provider = GeminiTextProvider(session: makeSession(), apiKeyProvider: { "test-key" })
        let result = try await provider.polishWriting(
            WritingDiffRequest(
                draftText: "Please change the pinned panel background color.",
                systemInstruction: "You are Glossa.",
                modelID: "gemini-3.8-flash",
                thinkingLevel: .low
            )
        )

        XCTAssertEqual(result.minimalText, "Please change the pinned panel's background color.")
        XCTAssertEqual(result.naturalText, "Could you adjust the pinned panel's background color?")
        XCTAssertEqual(result.corrections.count, 1)
    }

    func testGeminiTextProviderAskInlineDecodesSuggestions() async throws {
        let payload = """
        {
          "candidates": [{
            "content": {
              "parts": [{
                "text": "{\\"query\\":\\"把注意力收回来\\",\\"suggestions\\":[{\\"expression\\":\\"reclaim my attention\\",\\"register\\":\\"Editorial\\",\\"note\\":\\"写长文最地道\\",\\"example\\":\\"I left social feeds to reclaim my attention.\\"},{\\"expression\\":\\"regain focus\\",\\"register\\":\\"Concise\\",\\"note\\":\\"日常精炼说法\\",\\"example\\":\\"Quiet mornings help me regain focus.\\"}]}"
              }]
            }
          }]
        }
        """

        TextMockURLProtocol.setHandler { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let provider = GeminiTextProvider(session: makeSession(), apiKeyProvider: { "test-key" })
        let result = try await provider.askInline(
            InlineAskRequest(
                chineseQuery: "把注意力收回来",
                surroundingText: "I stopped scrolling social feeds to ...",
                systemInstruction: "You are Glossa.",
                modelID: "gemini-3.8-flash"
            )
        )

        XCTAssertEqual(result.query, "把注意力收回来")
        XCTAssertEqual(result.suggestions.count, 2)
        XCTAssertEqual(result.suggestions[0].expression, "reclaim my attention")
    }

    func testWritingPipelinePersistsAcceptedDiffAndInlineAskToSameSQLiteNotebook() async throws {
        let db = try DatabaseManager.inMemory()
        let repo = SQLiteStorageRepository(databaseManager: db)
        try repo.upsertGlossaryTerm(term: "Substack", hint: "Newsletter platform")

        let stub = StubTextProvider(
            diffResult: WritingDiffResult(
                minimalText: "I write essays on Substack.",
                naturalText: "I publish essays on Substack.",
                summaryNote: "修正动词搭配",
                corrections: [
                    CorrectionItem(original: "make essays", improved: "write essays", type: .phrasing, note: "写文章用 write/publish"),
                ]
            ),
            askResult: InlineAskResult(
                query: "把注意力收回来",
                suggestions: [
                    InlineAskSuggestion(
                        expression: "reclaim my attention",
                        register: "Editorial",
                        note: "主动夺回注意力，适合长文",
                        example: "I quit feeds to reclaim my attention."
                    ),
                ]
            )
        )

        let pipeline = WritingSessionPipeline(provider: stub, repository: repo)
        let ctx = AppContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome")

        let diffOutput = try await pipeline.polishWriting(
            text: "I make essays on Substack.",
            appContext: ctx,
            modelID: "gemini-3.8-flash"
        )
        XCTAssertFalse(diffOutput.minimalDiff.isEmpty)
        // Running polish does not pollute SQLite before user accepts
        XCTAssertTrue(try repo.fetchAllExpressions(limit: 10).isEmpty)

        let savedDiff = try pipeline.recordWritingDiffAccepted(
            originalText: diffOutput.originalText,
            chosenText: diffOutput.result.naturalText,
            corrections: diffOutput.result.corrections,
            appContext: ctx,
            modelID: "gemini-3.8-flash",
            latencyMs: diffOutput.latencyMs
        )
        XCTAssertEqual(savedDiff.count, 1)

        let askOutput = try await pipeline.askInline(
            query: "把注意力收回来",
            appContext: ctx,
            modelID: "gemini-3.8-flash"
        )
        let savedAsk = try pipeline.recordInlineAskAccepted(
            query: askOutput.result.query,
            suggestion: askOutput.result.suggestions[0],
            appContext: ctx,
            modelID: "gemini-3.8-flash",
            latencyMs: askOutput.latencyMs
        )
        XCTAssertEqual(savedAsk.count, 1)
        XCTAssertEqual(savedAsk[0].type, .zhGap)
        XCTAssertEqual(savedAsk[0].improved, "reclaim my attention")
        XCTAssertEqual(savedAsk[0].contextSentence, "I quit feeds to reclaim my attention.")

        let utterances = try repo.fetchRecentUtterances(limit: 10)
        XCTAssertEqual(utterances.count, 2)
        XCTAssertTrue(utterances.allSatisfy { $0.mode == .writing })
        XCTAssertEqual(try repo.fetchAllExpressions(limit: 10).count, 2)
    }

    func testGeminiTextProviderRejectsEmptyPolishAndEmptySuggestions() async throws {
        let emptyDiffPayload = """
        {
          "candidates": [{
            "content": {
              "parts": [{
                "text": "{\\"minimal_text\\":\\"   \\",\\"natural_text\\":\\"\\",\\"summary_note\\":\\"\\",\\"corrections\\":[]}"
              }]
            }
          }]
        }
        """

        TextMockURLProtocol.setHandler { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(emptyDiffPayload.utf8))
        }

        let provider = GeminiTextProvider(session: makeSession(), apiKeyProvider: { "test-key" })
        do {
            _ = try await provider.polishWriting(
                WritingDiffRequest(
                    draftText: "Keep my text safe.",
                    systemInstruction: "You are Glossa.",
                    modelID: "gemini-3.8-flash"
                )
            )
            XCTFail("Expected emptyResponse error")
        } catch let error as GlossaAPIError {
            XCTAssertEqual(error, .emptyResponse)
        }

        let emptyAskPayload = """
        {
          "candidates": [{
            "content": {
              "parts": [{
                "text": "{\\"query\\":\\"测试\\",\\"suggestions\\":[]}"
              }]
            }
          }]
        }
        """

        TextMockURLProtocol.setHandler { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(emptyAskPayload.utf8))
        }

        do {
            _ = try await provider.askInline(
                InlineAskRequest(
                    chineseQuery: "测试",
                    surroundingText: nil,
                    systemInstruction: "You are Glossa.",
                    modelID: "gemini-3.8-flash"
                )
            )
            XCTFail("Expected emptyResponse error")
        } catch let error as GlossaAPIError {
            XCTAssertEqual(error, .emptyResponse)
        }
    }
}

private actor StubTextProvider: TextProcessingProvider {
    nonisolated let providerID = "stub-gemini"
    let diffResult: WritingDiffResult
    let askResult: InlineAskResult

    init(diffResult: WritingDiffResult, askResult: InlineAskResult) {
        self.diffResult = diffResult
        self.askResult = askResult
    }

    func polishWriting(_ request: WritingDiffRequest) async throws -> WritingDiffResult {
        diffResult
    }

    func askInline(_ request: InlineAskRequest) async throws -> InlineAskResult {
        askResult
    }
}

private final class TextMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ newHandler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let current = Self.handler
        Self.lock.unlock()
        guard let current else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (resp, data) = try current(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private extension URLRequest {
    func textBodyBytes() -> Data {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: 4096)
            if read > 0 { data.append(buffer, count: read) } else { break }
        }
        return data
    }
}
