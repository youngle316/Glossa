import Foundation

public final class GeminiVoiceProvider: VoiceProcessingProvider, @unchecked Sendable {
    public let providerID = "gemini"

    private let session: URLSession
    private let apiKeyProvider: @Sendable () -> String?
    private let baseURLProvider: @Sendable () -> String
    private let timeoutInterval: TimeInterval

    private let cacheLock = NSLock()
    private var modelsWithoutThinkingConfig: Set<String> = []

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
        let cleanModel = Self.normalizeModelID(request.modelID)
        let endpoint = try generateContentURL(cleanModelID: cleanModel)

        let shouldIncludeThinking = !isModelCachedWithoutThinking(cleanModel)

        do {
            return try await sendGenerateContent(
                endpoint: endpoint,
                apiKey: apiKey,
                cleanModelID: cleanModel,
                request: request,
                includeThinkingConfig: shouldIncludeThinking
            )
        } catch let GlossaAPIError.httpError(statusCode, message)
            where shouldIncludeThinking && statusCode == 400 && Self.isThinkingConfigRejected(message) {
            markModelWithoutThinking(cleanModel)
            return try await sendGenerateContent(
                endpoint: endpoint,
                apiKey: apiKey,
                cleanModelID: cleanModel,
                request: request,
                includeThinkingConfig: false
            )
        }
    }

    public func fetchAvailableModels() async throws -> [String] {
        let apiKey = try requireAPIKey()
        var collected: Set<String> = []
        var nextPageToken: String? = nil
        let maxPages = 10

        for _ in 0..<maxPages {
            let endpoint = try modelsListURL(pageToken: nextPageToken)
            var urlRequest = URLRequest(url: endpoint)
            urlRequest.httpMethod = "GET"
            urlRequest.timeoutInterval = min(timeoutInterval, 20)
            urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

            let (data, response) = try await perform(urlRequest, apiKeyToRedact: apiKey)
            try validateHTTP(response: response, data: data, apiKeyToRedact: apiKey)

            let decoded: GeminiModelsListResponse
            do {
                decoded = try JSONDecoder().decode(GeminiModelsListResponse.self, from: data)
            } catch {
                throw GlossaAPIError.malformedJSON(error.localizedDescription)
            }

            for model in decoded.models ?? [] {
                guard (model.supportedGenerationMethods ?? []).contains("generateContent") else { continue }
                let normalized = Self.normalizeModelID(model.name)
                if !normalized.isEmpty {
                    collected.insert(normalized)
                }
            }

            if let token = decoded.nextPageToken, !token.isEmpty {
                nextPageToken = token
            } else {
                break
            }
        }

        return collected.sorted()
    }

    // MARK: - Private

    private func isModelCachedWithoutThinking(_ modelID: String) -> Bool {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return modelsWithoutThinkingConfig.contains(modelID)
    }

    private func markModelWithoutThinking(_ modelID: String) {
        cacheLock.lock()
        modelsWithoutThinkingConfig.insert(modelID)
        cacheLock.unlock()
    }

    private func sendGenerateContent(
        endpoint: URL,
        apiKey: String,
        cleanModelID: String,
        request: VoiceProcessRequest,
        includeThinkingConfig: Bool
    ) async throws -> VoiceProcessResult {
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = timeoutInterval
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload = Self.buildGenerateContentBody(
            cleanModelID: cleanModelID,
            request: request,
            includeThinkingConfig: includeThinkingConfig
        )
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, response) = try await perform(urlRequest, apiKeyToRedact: apiKey)
        try validateHTTP(response: response, data: data, apiKeyToRedact: apiKey)

        let envelope: GeminiGenerateContentResponse
        do {
            envelope = try JSONDecoder().decode(GeminiGenerateContentResponse.self, from: data)
        } catch {
            throw GlossaAPIError.malformedJSON(error.localizedDescription)
        }

        guard let parts = envelope.candidates?.first?.content?.parts else {
            throw GlossaAPIError.emptyResponse
        }

        // Exclude thinking/reasoning parts (`thought: true`) so they never corrupt JSON decoding
        let combinedText = parts
            .filter { $0.thought != true }
            .compactMap(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !combinedText.isEmpty else {
            throw GlossaAPIError.emptyResponse
        }

        let cleanedJSON = Self.extractJSONPayload(from: combinedText)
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

    private func perform(_ request: URLRequest, apiKeyToRedact: String) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            let redacted = Self.redact(error.localizedDescription, secret: apiKeyToRedact)
            throw GlossaAPIError.networkError(redacted)
        }
    }

    private func validateHTTP(response: URLResponse, data: Data, apiKeyToRedact: String) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GlossaAPIError.networkError("Unexpected non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let rawMessage = Self.extractErrorMessage(from: data)
                ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            let safeMessage = Self.redact(rawMessage, secret: apiKeyToRedact)
            throw GlossaAPIError.httpError(statusCode: http.statusCode, message: safeMessage)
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

    private func generateContentURL(cleanModelID: String) throws -> URL {
        let base = try normalizedBaseURLString()
        guard !cleanModelID.isEmpty else {
            throw GlossaAPIError.invalidBaseURL("Empty model ID")
        }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/:")
        let encodedModel = cleanModelID.addingPercentEncoding(withAllowedCharacters: allowed) ?? cleanModelID
        guard let url = URL(string: "\(base)/v1beta/models/\(encodedModel):generateContent") else {
            throw GlossaAPIError.invalidBaseURL("\(base)/v1beta/models/\(cleanModelID):generateContent")
        }
        return url
    }

    private func modelsListURL(pageToken: String?) throws -> URL {
        let base = try normalizedBaseURLString()
        guard var components = URLComponents(string: "\(base)/v1beta/models") else {
            throw GlossaAPIError.invalidBaseURL("\(base)/v1beta/models")
        }
        if let pageToken, !pageToken.isEmpty {
            components.queryItems = [URLQueryItem(name: "pageToken", value: pageToken)]
        }
        guard let url = components.url else {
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

    /// Gemini 2.5 models use integer `thinkingBudget`; Gemini 3.x/4.x models use string `thinkingLevel`.
    private static func usesThinkingBudget(for modelID: String) -> Bool {
        let lower = modelID.lowercased()
        return lower.contains("gemini-2.5") || lower.contains("gemini-2.0")
    }

    private static func isThinkingConfigRejected(_ message: String) -> Bool {
        let lowered = message.lowercased()
        return lowered.contains("thinking")
    }

    private static func redact(_ text: String, secret: String) -> String {
        guard !secret.isEmpty else { return text }
        return text.replacingOccurrences(of: secret, with: "[REDACTED]")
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

    private static func extractJSONPayload(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Extract content inside markdown code fences even if preceded by prose
        if let fenceStart = trimmed.range(of: "```") {
            let afterStart = trimmed[fenceStart.upperBound...]
            if let newline = afterStart.firstIndex(of: "\n") {
                let bodyStart = afterStart.index(after: newline)
                let remainder = afterStart[bodyStart...]
                if let fenceEnd = remainder.range(of: "```") {
                    return String(remainder[..<fenceEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        return trimmed
    }

    private static func buildGenerateContentBody(
        cleanModelID: String,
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
            if usesThinkingBudget(for: cleanModelID) {
                generationConfig["thinkingConfig"] = [
                    "thinkingBudget": request.thinkingLevel.thinkingBudget,
                ]
            } else {
                generationConfig["thinkingConfig"] = [
                    "thinkingLevel": request.thinkingLevel.gemini3ThinkingLevel,
                ]
            }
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
                let thought: Bool?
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
    let nextPageToken: String?
}

private struct GeminiErrorEnvelope: Decodable {
    struct APIErrorBody: Decodable {
        let code: Int?
        let message: String?
    }
    let error: APIErrorBody?
}
