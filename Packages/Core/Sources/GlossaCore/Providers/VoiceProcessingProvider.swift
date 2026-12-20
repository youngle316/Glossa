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
            return "Gemini API Key 未配置，请在 Settings → Gemini API 中填写。"
        case .invalidBaseURL(let url):
            return "无效的 API Base URL：\(url)"
        case .httpError(let statusCode, let message):
            return "Gemini API 请求失败 (HTTP \(statusCode))：\(message)"
        case .emptyResponse:
            return "Gemini API 返回了空内容。"
        case .malformedJSON(let detail):
            return "Gemini 返回的 JSON 格式异常：\(detail)"
        case .networkError(let detail):
            return "网络连接失败：\(detail)"
        }
    }
}
