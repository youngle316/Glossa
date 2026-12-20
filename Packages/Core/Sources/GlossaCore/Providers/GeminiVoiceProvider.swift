import Foundation

public final class GeminiVoiceProvider: VoiceProcessingProvider, @unchecked Sendable {
    public let providerID = "gemini"

    private let session: URLSession
    private let apiKeyProvider: @Sendable () -> String?
    private let baseURLProvider: @Sendable () -> String
    private let timeoutInterval: TimeInterval

    public init(
        session: URLSession = .shared,
        apiKeyProvider: @escaping @Sendable () -> String?,
        baseURLProvider: @escaping @Sendable () -> String = { GlossaConfiguration.defaultBaseURL },
        timeoutInterval: TimeInterval = 45
    ) {
        self.session = session
        self.apiKeyProvider = apiKeyProvider
        self.baseURLProvider = baseURLProvider
        self.timeoutInterval = timeoutInterval
    }

    public func processVoice(_ request: VoiceProcessRequest) async throws -> VoiceProcessResult {
        let apiKey = try requireAPIKey()
        let endpoint = try generateContentURL(modelID: request.modelID)

        do {
            return try await sendGenerateContent(
                endpoint: endpoint,
                apiKey: apiKey,
                request: request,
                includeThinkingConfig: true
            )
        } catch let GlossaAPIError.httpError(statusCode, message)
            where statusCode == 400 && Self.isThinkingConfigUnsupported(message) {
            return try await sendGenerateContent(
                endpoint: endpoint,
                apiKey: apiKey,
                request: request,
                includeThinkingConfig: false
            )
        }
    }

    public func fetchAvailableModels() async throws -> [String] {
        let apiKey = try requireAPIKey()
        let endpoint = try modelsListURL()

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "GET"
        urlRequest.timeoutInterval = min(timeoutInterval, 20)
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let (data, response) = try await perform(urlRequest)
        try validateHTTP(response: response, data: data)

        let decoded: GeminiModelsListResponse
        do {
            decoded = try JSONDecoder().decode(GeminiModelsListResponse.self, from: data)
        } catch {
            throw GlossaAPIError.malformedJSON(error.localizedDescription)
        }

        let filtered = (decoded.models ?? [])
            .filter { model in
                (model.supportedGenerationMethods ?? []).contains("generateContent")
            }
            .map { Self.normalizeModelID($0.name) }
            .filter { !$0.isEmpty }

        return Array(Set(filtered)).sorted()
    }

    // MARK: - Private

    private func sendGenerateContent(
        endpoint: URL,
        apiKey: String,
        request: VoiceProcessRequest,
        includeThinkingConfig: Bool
    ) async throws -> VoiceProcessResult {
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = timeoutInterval
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload = Self.buildGenerateContentBody(
            request: request,
            includeThinkingConfig: includeThinkingConfig
        )
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, response) = try await perform(urlRequest)
        try validateHTTP(response: response, data: data)

        let envelope: GeminiGenerateContentResponse
        do {
            envelope = try JSONDecoder().decode(GeminiGenerateContentResponse.self, from: data)
        } catch {
            throw GlossaAPIError.malformedJSON(error.localizedDescription)
        }

        guard let parts = envelope.candidates?.first?.content?.parts else {
            throw GlossaAPIError.emptyResponse
        }

        let combinedText = parts
            .compactMap(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !combinedText.isEmpty else {
            throw GlossaAPIError.emptyResponse
        }

        let cleanedJSON = Self.stripCodeFences(from: combinedText)
        guard let jsonData = cleanedJSON.data(using: .utf8) else {
            throw GlossaAPIError.malformedJSON("Non-UTF8 response payload")
        }

        let rawResult: VoiceProcessResult
        do {
            rawResult = try JSONDecoder().decode(VoiceProcessResult.self, from: jsonData)
        } catch {
            throw GlossaAPIError.malformedJSON(error.localizedDescription)
        }

        let sanitizedCorrections = rawResult.corrections
            .filter {
                !$0.original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !$0.improved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .prefix(3)

        return VoiceProcessResult(
            rawTranscript: rawResult.rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines),
            finalText: rawResult.finalText.trimmingCharacters(in: .whitespacesAndNewlines),
            corrections: Array(sanitizedCorrections)
        )
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw GlossaAPIError.networkError(error.localizedDescription)
        }
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GlossaAPIError.networkError("Unexpected non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let apiMessage = Self.extractErrorMessage(from: data)
                ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw GlossaAPIError.httpError(statusCode: http.statusCode, message: apiMessage)
        }
    }

    private func requireAPIKey() throws -> String {
        let key = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else {
            throw GlossaAPIError.missingAPIKey
        }
        return key
    }

    private func normalizedBaseURLString() throws -> String {
        var raw = baseURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            raw = GlossaConfiguration.defaultBaseURL
        }
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        if raw.hasSuffix("/v1beta/models") {
            raw.removeLast("/v1beta/models".count)
        } else if raw.hasSuffix("/v1beta") {
            raw.removeLast("/v1beta".count)
        }
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        guard let parsed = URL(string: raw),
              let scheme = parsed.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              parsed.host != nil else {
            throw GlossaAPIError.invalidBaseURL(raw)
        }
        return raw
    }

    private func generateContentURL(modelID: String) throws -> URL {
        let base = try normalizedBaseURLString()
        let cleanModel = Self.normalizeModelID(modelID)
        guard !cleanModel.isEmpty else {
            throw GlossaAPIError.invalidBaseURL("Empty model ID")
        }
        let encodedModel = cleanModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanModel
        guard let url = URL(string: "\(base)/v1beta/models/\(encodedModel):generateContent") else {
            throw GlossaAPIError.invalidBaseURL("\(base)/v1beta/models/\(cleanModel):generateContent")
        }
        return url
    }

    private func modelsListURL() throws -> URL {
        let base = try normalizedBaseURLString()
        guard let url = URL(string: "\(base)/v1beta/models") else {
            throw GlossaAPIError.invalidBaseURL("\(base)/v1beta/models")
        }
        return url
    }

    private static func normalizeModelID(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("models/") {
            value.removeFirst("models/".count)
        }
        return value
    }

    private static func isThinkingConfigUnsupported(_ message: String) -> Bool {
        let lowered = message.lowercased()
        return lowered.contains("thinking")
            && (lowered.contains("unknown") || lowered.contains("not supported") || lowered.contains("invalid"))
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(GeminiErrorEnvelope.self, from: data),
           let message = envelope.error?.message,
           !message.isEmpty {
            return message
        }
        if let plain = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !plain.isEmpty {
            return String(plain.prefix(240))
        }
        return nil
    }

    private static func stripCodeFences(from text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }

        if let firstNewline = trimmed.firstIndex(of: "\n") {
            trimmed = String(trimmed[trimmed.index(after: firstNewline)...])
        }
        if trimmed.hasSuffix("```") {
            trimmed = String(trimmed.dropLast(3))
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func buildGenerateContentBody(
        request: VoiceProcessRequest,
        includeThinkingConfig: Bool
    ) -> [String: Any] {
        let responseSchema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "raw_transcript": ["type": "STRING"],
                "final_text": ["type": "STRING"],
                "corrections": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "original": ["type": "STRING"],
                            "improved": ["type": "STRING"],
                            "type": [
                                "type": "STRING",
                                "enum": [
                                    CorrectionType.zhGap.rawValue,
                                    CorrectionType.grammar.rawValue,
                                    CorrectionType.phrasing.rawValue,
                                ],
                            ],
                            "note": ["type": "STRING"],
                        ],
                        "required": ["original", "improved", "type", "note"],
                    ],
                ],
            ],
            "required": ["raw_transcript", "final_text", "corrections"],
        ]

        var generationConfig: [String: Any] = [
            "temperature": 0.1,
            "responseMimeType": "application/json",
            "responseSchema": responseSchema,
        ]

        if includeThinkingConfig {
            generationConfig["thinkingConfig"] = [
                "thinkingBudget": request.thinkingLevel.thinkingBudget,
            ]
        }

        return [
            "system_instruction": [
                "parts": [
                    ["text": request.systemInstruction],
                ],
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [
                        ["text": "Transcribe and refine this audio according to the system instructions."],
                        [
                            "inline_data": [
                                "mime_type": request.mimeType,
                                "data": request.audioData.base64EncodedString(),
                            ],
                        ],
                    ],
                ],
            ],
            "generationConfig": generationConfig,
        ]
    }
}

private struct GeminiGenerateContentResponse: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable {
                let text: String?
            }
            let parts: [Part]?
        }
        let content: Content?
    }
    let candidates: [Candidate]?
}

private struct GeminiModelsListResponse: Decodable {
    struct ModelItem: Decodable {
        let name: String
        let supportedGenerationMethods: [String]?
    }
    let models: [ModelItem]?
}

private struct GeminiErrorEnvelope: Decodable {
    struct APIErrorBody: Decodable {
        let code: Int?
        let message: String?
    }
    let error: APIErrorBody?
}
