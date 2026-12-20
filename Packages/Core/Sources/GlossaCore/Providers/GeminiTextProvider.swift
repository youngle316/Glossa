import Foundation

public final class GeminiTextProvider: TextProcessingProvider, @unchecked Sendable {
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

    public func polishWriting(_ request: WritingDiffRequest) async throws -> WritingDiffResult {
        let schema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "minimal_text": ["type": "STRING"],
                "natural_text": ["type": "STRING"],
                "summary_note": ["type": "STRING"],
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
            "required": ["minimal_text", "natural_text", "summary_note", "corrections"],
        ]

        let raw: WritingDiffResult = try await executeJSONGenerateContent(
            modelID: request.modelID,
            thinkingLevel: request.thinkingLevel,
            systemInstruction: request.systemInstruction,
            userPrompt: "Draft to polish:\n\n\(request.draftText)",
            responseSchema: schema,
            temperature: 0.2
        )

        let cleanCorrections = raw.corrections
            .filter {
                !$0.original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !$0.improved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .prefix(3)

        let minimal = raw.minimalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let natural = raw.naturalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !minimal.isEmpty || !natural.isEmpty else {
            throw GlossaAPIError.emptyResponse
        }

        let resolvedMinimal = minimal.isEmpty ? natural : minimal
        let resolvedNatural = natural.isEmpty ? minimal : natural

        return WritingDiffResult(
            minimalText: resolvedMinimal,
            naturalText: resolvedNatural,
            summaryNote: raw.summaryNote.trimmingCharacters(in: .whitespacesAndNewlines),
            corrections: Array(cleanCorrections)
        )
    }

    public func askInline(_ request: InlineAskRequest) async throws -> InlineAskResult {
        let schema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "query": ["type": "STRING"],
                "suggestions": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "expression": ["type": "STRING"],
                            "register": ["type": "STRING"],
                            "note": ["type": "STRING"],
                            "example": ["type": "STRING"],
                        ],
                        "required": ["expression", "register", "note", "example"],
                    ],
                ],
            ],
            "required": ["query", "suggestions"],
        ]

        var userText = "Chinese intent / question: \(request.chineseQuery)"
        if let context = request.surroundingText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !context.isEmpty {
            userText += "\n\nSurrounding English context:\n\(context)"
        }

        let raw: InlineAskResult = try await executeJSONGenerateContent(
            modelID: request.modelID,
            thinkingLevel: request.thinkingLevel,
            systemInstruction: request.systemInstruction,
            userPrompt: userText,
            responseSchema: schema,
            temperature: 0.3
        )

        let cleanSuggestions = raw.suggestions
            .filter { !$0.expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .prefix(3)
            .map {
                InlineAskSuggestion(
                    expression: $0.expression.trimmingCharacters(in: .whitespacesAndNewlines),
                    register: $0.register.trimmingCharacters(in: .whitespacesAndNewlines),
                    note: $0.note.trimmingCharacters(in: .whitespacesAndNewlines),
                    example: $0.example.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }

        guard !cleanSuggestions.isEmpty else {
            throw GlossaAPIError.emptyResponse
        }

        let resolvedQuery = raw.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return InlineAskResult(
            query: resolvedQuery.isEmpty ? request.chineseQuery : resolvedQuery,
            suggestions: Array(cleanSuggestions)
        )
    }

    // MARK: - Transport

    private func executeJSONGenerateContent<T: Decodable>(
        modelID: String,
        thinkingLevel: ThinkingLevel,
        systemInstruction: String,
        userPrompt: String,
        responseSchema: [String: Any],
        temperature: Double
    ) async throws -> T {
        let apiKey = try requireAPIKey()
        let cleanModel = Self.normalizeModelID(modelID)
        let endpoint = try generateContentURL(cleanModelID: cleanModel)
        let shouldIncludeThinking = !isModelCachedWithoutThinking(cleanModel)

        do {
            return try await sendRequest(
                endpoint: endpoint,
                apiKey: apiKey,
                cleanModelID: cleanModel,
                thinkingLevel: thinkingLevel,
                includeThinkingConfig: shouldIncludeThinking,
                systemInstruction: systemInstruction,
                userPrompt: userPrompt,
                responseSchema: responseSchema,
                temperature: temperature
            )
        } catch let GlossaAPIError.httpError(statusCode, message)
            where shouldIncludeThinking && statusCode == 400 && message.lowercased().contains("thinking") {
            markModelWithoutThinking(cleanModel)
            return try await sendRequest(
                endpoint: endpoint,
                apiKey: apiKey,
                cleanModelID: cleanModel,
                thinkingLevel: thinkingLevel,
                includeThinkingConfig: false,
                systemInstruction: systemInstruction,
                userPrompt: userPrompt,
                responseSchema: responseSchema,
                temperature: temperature
            )
        }
    }

    private func sendRequest<T: Decodable>(
        endpoint: URL,
        apiKey: String,
        cleanModelID: String,
        thinkingLevel: ThinkingLevel,
        includeThinkingConfig: Bool,
        systemInstruction: String,
        userPrompt: String,
        responseSchema: [String: Any],
        temperature: Double
    ) async throws -> T {
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = timeoutInterval
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        var generationConfig: [String: Any] = [
            "temperature": temperature,
            "responseMimeType": "application/json",
            "responseSchema": responseSchema,
        ]
        if includeThinkingConfig {
            if Self.usesThinkingBudget(for: cleanModelID) {
                generationConfig["thinkingConfig"] = ["thinkingBudget": thinkingLevel.thinkingBudget]
            } else {
                generationConfig["thinkingConfig"] = ["thinkingLevel": thinkingLevel.gemini3ThinkingLevel]
            }
        }

        let payload: [String: Any] = [
            "system_instruction": [
                "parts": [["text": systemInstruction]],
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": userPrompt]],
                ],
            ],
            "generationConfig": generationConfig,
        ]
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw GlossaAPIError.networkError(Self.redact(error.localizedDescription, secret: apiKey))
        }

        guard let http = response as? HTTPURLResponse else {
            throw GlossaAPIError.networkError("Unexpected non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let rawMsg = Self.extractErrorMessage(from: data)
                ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw GlossaAPIError.httpError(
                statusCode: http.statusCode,
                message: Self.redact(rawMsg, secret: apiKey)
            )
        }

        let envelope: TextGenerateContentEnvelope
        do {
            envelope = try JSONDecoder().decode(TextGenerateContentEnvelope.self, from: data)
        } catch {
            throw GlossaAPIError.malformedJSON(error.localizedDescription)
        }

        guard let parts = envelope.candidates?.first?.content?.parts else {
            throw GlossaAPIError.emptyResponse
        }

        let combined = parts
            .filter { $0.thought != true }
            .compactMap(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !combined.isEmpty else {
            throw GlossaAPIError.emptyResponse
        }

        let cleaned = Self.extractJSONPayload(from: combined)
        guard let jsonData = cleaned.data(using: .utf8) else {
            throw GlossaAPIError.malformedJSON("Non-UTF8 response payload")
        }

        do {
            return try JSONDecoder().decode(T.self, from: jsonData)
        } catch {
            throw GlossaAPIError.malformedJSON(error.localizedDescription)
        }
    }

    // MARK: - Helpers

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

    private func requireAPIKey() throws -> String {
        let key = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { throw GlossaAPIError.missingAPIKey }
        return key
    }

    private func normalizedBaseURLString() throws -> String {
        var raw = baseURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { raw = GlossaConfiguration.defaultBaseURL }
        while raw.hasSuffix("/") { raw.removeLast() }
        if raw.hasSuffix("/v1beta/models") {
            raw.removeLast("/v1beta/models".count)
        } else if raw.hasSuffix("/v1beta") {
            raw.removeLast("/v1beta".count)
        }
        while raw.hasSuffix("/") { raw.removeLast() }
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
        let encoded = cleanModelID.addingPercentEncoding(withAllowedCharacters: allowed) ?? cleanModelID
        guard let url = URL(string: "\(base)/v1beta/models/\(encoded):generateContent") else {
            throw GlossaAPIError.invalidBaseURL("\(base)/v1beta/models/\(cleanModelID):generateContent")
        }
        return url
    }

    private static func normalizeModelID(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("models/") { value.removeFirst("models/".count) }
        return value
    }

    private static func usesThinkingBudget(for modelID: String) -> Bool {
        let lower = modelID.lowercased()
        return lower.contains("gemini-2.5") || lower.contains("gemini-2.0")
    }

    private static func redact(_ text: String, secret: String) -> String {
        guard !secret.isEmpty else { return text }
        return text.replacingOccurrences(of: secret, with: "[REDACTED]")
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(TextErrorEnvelope.self, from: data),
           let msg = envelope.error?.message, !msg.isEmpty {
            return msg
        }
        if let plain = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !plain.isEmpty {
            return String(plain.prefix(240))
        }
        return nil
    }

    private static func extractJSONPayload(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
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
}

private struct TextGenerateContentEnvelope: Decodable {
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

private struct TextErrorEnvelope: Decodable {
    struct ErrorBody: Decodable {
        let code: Int?
        let message: String?
    }
    let error: ErrorBody?
}
