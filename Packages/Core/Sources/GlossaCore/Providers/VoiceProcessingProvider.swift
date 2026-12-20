import Foundation

public struct VoiceProcessRequest: Sendable, Equatable {
    public let audioData: Data
    public let mimeType: String
    public let systemInstruction: String
    public let modelID: String
    public let thinkingLevel: ThinkingLevel

    public init(
        audioData: Data,
        mimeType: String = "audio/wav",
        systemInstruction: String,
        modelID: String,
        thinkingLevel: ThinkingLevel = .off
    ) {
        self.audioData = audioData
        self.mimeType = mimeType
        self.systemInstruction = systemInstruction
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
    }
}

public protocol VoiceProcessingProvider: Sendable {
    var providerID: String { get }
    func processVoice(_ request: VoiceProcessRequest) async throws -> VoiceProcessResult
    func fetchAvailableModels() async throws -> [String]
}

public struct WritingDiffRequest: Sendable, Equatable {
    public let draftText: String
    public let systemInstruction: String
    public let modelID: String
    public let thinkingLevel: ThinkingLevel

    public init(
        draftText: String,
        systemInstruction: String,
        modelID: String,
        thinkingLevel: ThinkingLevel = .low
    ) {
        self.draftText = draftText
        self.systemInstruction = systemInstruction
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
    }
}

public struct InlineAskRequest: Sendable, Equatable {
    public let chineseQuery: String
    public let surroundingText: String?
    public let systemInstruction: String
    public let modelID: String
    public let thinkingLevel: ThinkingLevel

    public init(
        chineseQuery: String,
        surroundingText: String? = nil,
        systemInstruction: String,
        modelID: String,
        thinkingLevel: ThinkingLevel = .low
    ) {
        self.chineseQuery = chineseQuery
        self.surroundingText = surroundingText
        self.systemInstruction = systemInstruction
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
    }
}

public protocol TextProcessingProvider: Sendable {
    var providerID: String { get }
    func polishWriting(_ request: WritingDiffRequest) async throws -> WritingDiffResult
    func askInline(_ request: InlineAskRequest) async throws -> InlineAskResult
}

public enum GlossaAPIError: Error, LocalizedError, Sendable, Equatable {
    case missingAPIKey
    case invalidBaseURL(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case malformedJSON(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Gemini API key is not configured. Add it in Settings → Gemini API."
        case .invalidBaseURL(let url):
            return "Invalid API Base URL: \(url)"
        case .httpError(let statusCode, let message):
            return "Gemini API request failed (HTTP \(statusCode)): \(message)"
        case .emptyResponse:
            return "Gemini API returned an empty response."
        case .malformedJSON(let detail):
            return "Unexpected JSON response from Gemini: \(detail)"
        case .networkError(let detail):
            return "Network request failed: \(detail)"
        }
    }
}
