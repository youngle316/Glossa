import Foundation

public struct WritingDiffSessionOutput: Sendable, Equatable {
    public let originalText: String
    public let result: WritingDiffResult
    public let minimalDiff: [WordDiffSegment]
    public let naturalDiff: [WordDiffSegment]
    public let latencyMs: Int

    public init(
        originalText: String,
        result: WritingDiffResult,
        minimalDiff: [WordDiffSegment],
        naturalDiff: [WordDiffSegment],
        latencyMs: Int
    ) {
        self.originalText = originalText
        self.result = result
        self.minimalDiff = minimalDiff
        self.naturalDiff = naturalDiff
        self.latencyMs = latencyMs
    }
}

public struct InlineAskSessionOutput: Sendable, Equatable {
    public let result: InlineAskResult
    public let latencyMs: Int

    public init(result: InlineAskResult, latencyMs: Int) {
        self.result = result
        self.latencyMs = latencyMs
    }
}

public enum WritingSessionPipelineError: Error, LocalizedError, Sendable, Equatable {
    case emptyInput

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Please enter or select text first."
        }
    }
}

public final class WritingSessionPipeline: @unchecked Sendable {
    private let provider: TextProcessingProvider
    private let repository: StorageRepository
    private let promptBuilder: PromptBuilder

    public init(
        provider: TextProcessingProvider,
        repository: StorageRepository,
        promptBuilder: PromptBuilder = PromptBuilder()
    ) {
        self.provider = provider
        self.repository = repository
        self.promptBuilder = promptBuilder
    }

    public func polishWriting(
        text: String,
        appContext: AppContext?,
        modelID: String,
        thinkingLevel: ThinkingLevel = .low
    ) async throws -> WritingDiffSessionOutput {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw WritingSessionPipelineError.emptyInput
        }

        let glossary = try repository.fetchGlossary()
        let systemInstruction = try promptBuilder.buildWritingDiffInstruction(
            glossary: glossary,
            appContext: appContext
        )

        let startedAt = Date()
        let result = try await provider.polishWriting(
            WritingDiffRequest(
                draftText: cleaned,
                systemInstruction: systemInstruction,
                modelID: modelID,
                thinkingLevel: thinkingLevel
            )
        )
        let latencyMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))

        return WritingDiffSessionOutput(
            originalText: cleaned,
            result: result,
            minimalDiff: WordDiff.diff(original: cleaned, revised: result.minimalText),
            naturalDiff: WordDiff.diff(original: cleaned, revised: result.naturalText),
            latencyMs: latencyMs
        )
    }

    public func askInline(
        query: String,
        appContext: AppContext?,
        modelID: String,
        thinkingLevel: ThinkingLevel = .low
    ) async throws -> InlineAskSessionOutput {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw WritingSessionPipelineError.emptyInput
        }

        let glossary = try repository.fetchGlossary()
        let systemInstruction = try promptBuilder.buildInlineAskInstruction(
            glossary: glossary,
            appContext: appContext
        )

        let startedAt = Date()
        let result = try await provider.askInline(
            InlineAskRequest(
                chineseQuery: cleaned,
                surroundingText: appContext?.selectedText,
                systemInstruction: systemInstruction,
                modelID: modelID,
                thinkingLevel: thinkingLevel
            )
        )
        let latencyMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))

        return InlineAskSessionOutput(result: result, latencyMs: latencyMs)
    }

    @discardableResult
    public func recordWritingDiffAccepted(
        originalText: String,
        chosenText: String,
        corrections: [CorrectionItem],
        appContext: AppContext?,
        modelID: String,
        latencyMs: Int
    ) throws -> [ExpressionRecord] {
        let utterance = UtteranceRecord(
            createdAt: Date(),
            sourceAppBundleID: appContext?.bundleIdentifier,
            sourceAppName: appContext?.appName,
            mode: .writing,
            rawTranscript: originalText,
            finalText: chosenText,
            provider: provider.providerID,
            model: modelID,
            audioDurationMs: 0,
            latencyMs: latencyMs,
            audioFilePath: nil
        )
        return try repository.saveVoiceSession(utterance: utterance, corrections: corrections)
    }

    @discardableResult
    public func recordInlineAskAccepted(
        query: String,
        suggestion: InlineAskSuggestion,
        appContext: AppContext?,
        modelID: String,
        latencyMs: Int
    ) throws -> [ExpressionRecord] {
        let utterance = UtteranceRecord(
            createdAt: Date(),
            sourceAppBundleID: appContext?.bundleIdentifier,
            sourceAppName: appContext?.appName,
            mode: .writing,
            rawTranscript: query,
            finalText: suggestion.expression,
            provider: provider.providerID,
            model: modelID,
            audioDurationMs: 0,
            latencyMs: latencyMs,
            audioFilePath: nil
        )
        let item = CorrectionItem(
            original: query,
            improved: suggestion.expression,
            type: .zhGap,
            note: suggestion.note
        )
        let exampleTrimmed = suggestion.example.trimmingCharacters(in: .whitespacesAndNewlines)
        let contextTrimmed = appContext?.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let contextSentence: String? = !exampleTrimmed.isEmpty
            ? exampleTrimmed
            : (!contextTrimmed.isEmpty ? contextTrimmed : nil)
        return try repository.saveVoiceSession(
            utterance: utterance,
            corrections: [item],
            contextSentenceOverride: contextSentence
        )
    }
}
