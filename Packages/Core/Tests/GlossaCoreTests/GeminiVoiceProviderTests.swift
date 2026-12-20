import Foundation
import XCTest
@testable import GlossaCore

final class GeminiVoiceProviderTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testProcessVoiceBuildsGemini3ThinkingLevelRequestAndDecodesStructuredJSON() async throws {
        let audioBytes = Data([0x52, 0x49, 0x46, 0x46, 0x01, 0x02])
        let responsePayload = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  {
                    "text": "{\\"raw_transcript\\":\\"add 那个下拉菜单\\",\\"final_text\\":\\"Add a dropdown menu.\\",\\"corrections\\":[{\\"original\\":\\"那个下拉菜单\\",\\"improved\\":\\"a dropdown menu\\",\\"type\\":\\"zh_gap\\",\\"note\\":\\"UI 控件常用说法\\"}]}"
                  }
                ]
              }
            }
          ]
        }
        """

        MockURLProtocol.setHandler { request in
            XCTAssertEqual(
                request.url?.absoluteString,
                "https://proxy.example.com/v1beta/models/gemini-3.8-flash:generateContent"
            )
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "secret-key-123")
            XCTAssertNil(request.url?.query)

            let bodyData = request.bodyBytes()
            let json = try XCTUnwrap(
                JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
            )
            let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
            let parts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
            let inlineData = try XCTUnwrap(parts.compactMap { $0["inline_data"] as? [String: Any] }.first)
            XCTAssertEqual(inlineData["mime_type"] as? String, "audio/wav")
            XCTAssertEqual(inlineData["data"] as? String, audioBytes.base64EncodedString())

            let genConfig = try XCTUnwrap(json["generationConfig"] as? [String: Any])
            XCTAssertEqual(genConfig["responseMimeType"] as? String, "application/json")
            XCTAssertNotNil(genConfig["responseSchema"])
            let thinking = try XCTUnwrap(genConfig["thinkingConfig"] as? [String: Any])
            XCTAssertEqual(thinking["thinkingLevel"] as? String, "low")
            XCTAssertNil(thinking["thinkingBudget"])

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(responsePayload.utf8))
        }

        let provider = GeminiVoiceProvider(
            session: makeSession(),
            apiKeyProvider: { "secret-key-123" },
            baseURLProvider: { "https://proxy.example.com/v1beta/" }
        )

        let result = try await provider.processVoice(
            VoiceProcessRequest(
                audioData: audioBytes,
                mimeType: "audio/wav",
                systemInstruction: "You are Glossa.",
                modelID: "models/gemini-3.8-flash",
                thinkingLevel: .off
            )
        )

        XCTAssertEqual(result.rawTranscript, "add 那个下拉菜单")
        XCTAssertEqual(result.finalText, "Add a dropdown menu.")
        XCTAssertEqual(result.corrections.count, 1)
        XCTAssertEqual(result.corrections[0].type, .zhGap)
    }

    func testGemini25UsesThinkingBudget() async throws {
        let okResponse = """
        {
          "candidates": [{
            "content": { "parts": [{ "text": "{\\"raw_transcript\\":\\"hi\\",\\"final_text\\":\\"Hi.\\",\\"corrections\\":[]}" }] }
          }]
        }
        """

        MockURLProtocol.setHandler { request in
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.bodyBytes()) as? [String: Any])
            let genConfig = try XCTUnwrap(body["generationConfig"] as? [String: Any])
            let thinking = try XCTUnwrap(genConfig["thinkingConfig"] as? [String: Any])
            XCTAssertEqual(thinking["thinkingBudget"] as? Int, 0)
            XCTAssertNil(thinking["thinkingLevel"])

            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(okResponse.utf8))
        }

        let provider = GeminiVoiceProvider(session: makeSession(), apiKeyProvider: { "k" })
        let result = try await provider.processVoice(
            VoiceProcessRequest(
                audioData: Data([0x01]),
                systemInstruction: "sys",
                modelID: "gemini-2.5-flash",
                thinkingLevel: .off
            )
        )
        XCTAssertEqual(result.finalText, "Hi.")
    }

    func testProcessVoiceFiltersOutThoughtPartsAndStripsLeadingProseAroundFence() async throws {
        let responsePayload = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  {
                    "thought": true,
                    "text": "Let me analyze the audio carefully..."
                  },
                  {
                    "text": "Here is the JSON:\\n```json\\n{\\"raw_transcript\\":\\"fix 那个 bug\\",\\"final_text\\":\\"Fix that bug.\\",\\"corrections\\":[]}\\n```"
                  }
                ]
              }
            }
          ]
        }
        """

        MockURLProtocol.setHandler { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(responsePayload.utf8))
        }

        let provider = GeminiVoiceProvider(session: makeSession(), apiKeyProvider: { "k" })
        let result = try await provider.processVoice(
            VoiceProcessRequest(audioData: Data([0x01]), systemInstruction: "sys", modelID: "gemini-3.8-flash")
        )
        XCTAssertEqual(result.finalText, "Fix that bug.")
    }

    func testProcessVoiceCachesUnsupportedThinkingConfigModelAcrossCalls() async throws {
        let attempts = CounterBox()
        let okResponse = """
        {
          "candidates": [{
            "content": { "parts": [{ "text": "{\\"raw_transcript\\":\\"hello\\",\\"final_text\\":\\"Hello.\\",\\"corrections\\":[]}" }] }
          }]
        }
        """

        MockURLProtocol.setHandler { request in
            let attempt = attempts.increment()
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.bodyBytes()) as? [String: Any])
            let genConfig = try XCTUnwrap(body["generationConfig"] as? [String: Any])

            if attempt == 1 {
                XCTAssertNotNil(genConfig["thinkingConfig"])
                let err = #"{"error":{"code":400,"message":"Field thinking_config is rejected for this model"}}"#
                let resp = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
                return (resp, Data(err.utf8))
            } else {
                // Both retry (attempt 2) and second call (attempt 3) must omit thinkingConfig
                XCTAssertNil(genConfig["thinkingConfig"])
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(okResponse.utf8))
            }
        }

        let provider = GeminiVoiceProvider(
            session: makeSession(),
            apiKeyProvider: { "key" }
        )

        let r1 = try await provider.processVoice(
            VoiceProcessRequest(
                audioData: Data([0x01]),
                systemInstruction: "sys",
                modelID: "gemini-legacy-custom",
                thinkingLevel: .off
            )
        )
        let r2 = try await provider.processVoice(
            VoiceProcessRequest(
                audioData: Data([0x01]),
                systemInstruction: "sys",
                modelID: "gemini-legacy-custom",
                thinkingLevel: .off
            )
        )

        XCTAssertEqual(attempts.value, 3)
        XCTAssertEqual(r1.finalText, "Hello.")
        XCTAssertEqual(r2.finalText, "Hello.")
    }

    func testMissingAPIKeyFailsBeforeNetworkCall() async {
        let provider = GeminiVoiceProvider(
            session: makeSession(),
            apiKeyProvider: { "   " }
        )

        do {
            _ = try await provider.processVoice(
                VoiceProcessRequest(audioData: Data([0x01]), systemInstruction: "sys", modelID: "gemini-3.8-flash")
            )
            XCTFail("Expected missingAPIKey error")
        } catch let error as GlossaAPIError {
            XCTAssertEqual(error, .missingAPIKey)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testHTTPErrorRedactsAPIKeyFromProxyEcho() async {
        MockURLProtocol.setHandler { request in
            let body = "Upstream rejected request for key AIzaSuperSecretKey999"
            let resp = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (resp, Data(body.utf8))
        }

        let provider = GeminiVoiceProvider(session: makeSession(), apiKeyProvider: { "AIzaSuperSecretKey999" })
        do {
            _ = try await provider.processVoice(
                VoiceProcessRequest(audioData: Data([0x01]), systemInstruction: "sys", modelID: "gemini-3.8-flash")
            )
            XCTFail("Expected 401 error")
        } catch let GlossaAPIError.httpError(code, message) {
            XCTAssertEqual(code, 401)
            XCTAssertFalse(message.contains("AIzaSuperSecretKey999"))
            XCTAssertTrue(message.contains("[REDACTED]"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFetchAvailableModelsFollowsNextPageTokenPagination() async throws {
        let page1 = """
        {
          "models": [
            { "name": "models/gemini-3.8-flash", "supportedGenerationMethods": ["generateContent", "countTokens"] },
            { "name": "models/text-embedding-004", "supportedGenerationMethods": ["embedContent"] }
          ],
          "nextPageToken": "page-2-token"
        }
        """
        let page2 = """
        {
          "models": [
            { "name": "models/gemini-3.5-flash-lite", "supportedGenerationMethods": ["generateContent"] }
          ]
        }
        """

        MockURLProtocol.setHandler { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "k1")
            let urlStr = request.url?.absoluteString ?? ""
            if urlStr.contains("pageToken=page-2-token") {
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(page2.utf8))
            } else {
                XCTAssertEqual(urlStr, "https://generativelanguage.googleapis.com/v1beta/models")
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(page1.utf8))
            }
        }

        let provider = GeminiVoiceProvider(session: makeSession(), apiKeyProvider: { "k1" })
        let models = try await provider.fetchAvailableModels()
        XCTAssertEqual(models, ["gemini-3.5-flash-lite", "gemini-3.8-flash"])
    }
}

private final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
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
        let currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private extension URLRequest {
    func bodyBytes() -> Data {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: 4096)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data
    }
}
