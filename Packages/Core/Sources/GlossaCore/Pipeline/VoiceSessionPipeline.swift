import Foundation

public struct VoiceSessionInput: Sendable, Equatable {
    public let audioFileURL: URL
    public let audioDurationMs: Int
    public let mode: InputMode
    public let appContext: AppContext?
    public let modelID: String
    public let thinkingLevel: ThinkingLevel

    public init(
        audioFileURL: URL,
        audioDurationMs: Int,
        mode: InputMode = .coding,
        appContext: AppContext? = nil,
        modelID: String = GlossaConfiguration.defaultModelID,
        thinkingLevel: ThinkingLevel = .off
    ) {
        self.audioFileURL = audioFileURL
        self.audioDurationMs = audioDurationMs
        self.mode = mode
        self.appContext = appContext
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
    }
}

public struct VoiceSessionOutput: Sendable, Equatable {
    public let utterance: UtteranceRecord?
    public let expressions: [ExpressionRecord]
    public let toastExpressions: [ExpressionRecord]
    public let finalText: String
    public let isEmptySpeech: Bool

    public init(
        utterance: UtteranceRecord?,
        expressions: [ExpressionRecord],
        toastExpressions: [ExpressionRecord],
        finalText: String,
        isEmptySpeech: Bool
    ) {
        self.utterance = utterance
        self.expressions = expressions
        self.toastExpressions = toastExpressions
        self.finalText = finalText
        self.isEmptySpeech = isEmptySpeech
    }
}

public struct FailedRecording: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let audioFilePath: String
    public let audioDurationMs: Int
    public let mode: InputMode
    public let appContext: AppContext?
    public let createdAt: Date
    public let lastErrorMessage: String

    public init(
        id: String = UUID().uuidString,
        audioFilePath: String,
        audioDurationMs: Int,
        mode: InputMode,
        appContext: AppContext?,
        createdAt: Date = Date(),
        lastErrorMessage: String
    ) {
        self.id = id
        self.audioFilePath = audioFilePath
        self.audioDurationMs = audioDurationMs
        self.mode = mode
        self.appContext = appContext
        self.createdAt = createdAt
        self.lastErrorMessage = lastErrorMessage
    }
}

public enum VoiceSessionPipelineError: Error, LocalizedError, Sendable {
    case emptyAudioFile
    case audioTooLarge(bytes: Int, limit: Int)

    public var errorDescription: String? {
        switch self {
        case .emptyAudioFile:
            return "Audio recording is empty and was not sent to Gemini."
        case .audioTooLarge(let bytes, let limit):
            let mb = String(format: "%.1f", Double(bytes) / (1024 * 1024))
            let limitMB = String(format: "%.1f", Double(limit) / (1024 * 1024))
            return "Audio file (\(mb) MB) exceeds the inline upload limit (\(limitMB) MB). Please shorten the recording."
        }
    }
}

public final class VoiceSessionPipeline: @unchecked Sendable {
    /// 14 MB raw WAV (~18.7 MB base64) stays safely within Gemini's 20 MB inline_data request cap.
    public static let defaultMaxInlineAudioBytes = 14 * 1024 * 1024

    private let provider: VoiceProcessingProvider
    private let repository: StorageRepository
    private let promptBuilder: PromptBuilder
    private let maxToastCorrections: Int
    private let maxInlineAudioBytes: Int

    public init(
        provider: VoiceProcessingProvider,
        repository: StorageRepository,
        promptBuilder: PromptBuilder = PromptBuilder(),
        maxToastCorrections: Int = 2,
        maxInlineAudioBytes: Int = VoiceSessionPipeline.defaultMaxInlineAudioBytes
    ) {
        self.provider = provider
        self.repository = repository
        self.promptBuilder = promptBuilder
        self.maxToastCorrections = maxToastCorrections
        self.maxInlineAudioBytes = maxInlineAudioBytes
    }

    public func process(_ input: VoiceSessionInput) async throws -> VoiceSessionOutput {
        let audioData = try Data(contentsOf: input.audioFileURL)
        guard !audioData.isEmpty else {
            throw VoiceSessionPipelineError.emptyAudioFile
        }
        guard audioData.count <= maxInlineAudioBytes else {
            throw VoiceSessionPipelineError.audioTooLarge(bytes: audioData.count, limit: maxInlineAudioBytes)
        }

        let glossary = try repository.fetchGlossary()
        let systemInstruction = try promptBuilder.buildSystemInstruction(
            mode: input.mode,
            glossary: glossary,
            appContext: input.appContext
        )

        let startedAt = Date()
        let result = try await provider.processVoice(
            VoiceProcessRequest(
                audioData: audioData,
                mimeType: "audio/wav",
                systemInstruction: systemInstruction,
                modelID: input.modelID,
                thinkingLevel: input.thinkingLevel
            )
        )
        let latencyMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))

        let cleanedFinalText = result.finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedFinalText.isEmpty else {
            return VoiceSessionOutput(
                utterance: nil,
                expressions: [],
                toastExpressions: [],
                finalText: "",
                isEmptySpeech: true
            )
        }

        let utterance = UtteranceRecord(
            createdAt: Date(),
            sourceAppBundleID: input.appContext?.bundleIdentifier,
            sourceAppName: input.appContext?.appName,
            mode: input.mode,
            rawTranscript: result.rawTranscript,
            finalText: cleanedFinalText,
            provider: provider.providerID,
            model: input.modelID,
            audioDurationMs: input.audioDurationMs,
            latencyMs: latencyMs,
            audioFilePath: nil
        )

        let persistedExpressions = try repository.saveVoiceSession(
            utterance: utterance,
            corrections: result.corrections
        )

        return VoiceSessionOutput(
            utterance: utterance,
            expressions: persistedExpressions,
            toastExpressions: Array(persistedExpressions.prefix(maxToastCorrections)),
            finalText: cleanedFinalText,
            isEmptySpeech: false
        )
    }
}
