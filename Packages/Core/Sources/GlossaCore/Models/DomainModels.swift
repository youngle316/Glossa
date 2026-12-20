import Foundation

public enum InputMode: String, Codable, Sendable, CaseIterable {
    case coding
    case writing
}

public enum CorrectionType: String, Codable, Sendable, CaseIterable {
    case zhGap = "zh_gap"
    case grammar
    case phrasing

    public var displayBadge: String {
        switch self {
        case .zhGap: return "Word Gap"
        case .grammar: return "Grammar"
        case .phrasing: return "Phrasing"
        }
    }
}

public enum ExpressionStatus: String, Codable, Sendable, CaseIterable {
    case new
    case mastered
}

public struct CorrectionItem: Codable, Sendable, Equatable, Hashable {
    public let original: String
    public let improved: String
    public let type: CorrectionType
    public let note: String

    public init(original: String, improved: String, type: CorrectionType, note: String) {
        self.original = original
        self.improved = improved
        self.type = type
        self.note = note
    }
}

public struct VoiceProcessResult: Codable, Sendable, Equatable {
    public let rawTranscript: String
    public let finalText: String
    public let corrections: [CorrectionItem]

    enum CodingKeys: String, CodingKey {
        case rawTranscript = "raw_transcript"
        case finalText = "final_text"
        case corrections
    }

    public init(rawTranscript: String, finalText: String, corrections: [CorrectionItem]) {
        self.rawTranscript = rawTranscript
        self.finalText = finalText
        self.corrections = corrections
    }
}

public struct AppContext: Codable, Sendable, Equatable {
    public let bundleIdentifier: String?
    public let appName: String?
    public let selectedText: String?

    public init(
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        selectedText: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.selectedText = selectedText
    }
}

public struct UtteranceRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let createdAt: Date
    public let sourceAppBundleID: String?
    public let sourceAppName: String?
    public let mode: InputMode
    public let rawTranscript: String
    public let finalText: String
    public let provider: String
    public let model: String
    public let audioDurationMs: Int
    public let latencyMs: Int
    public let audioFilePath: String?

    public init(
        id: String = UUID().uuidString,
        createdAt: Date = Date(),
        sourceAppBundleID: String? = nil,
        sourceAppName: String? = nil,
        mode: InputMode = .coding,
        rawTranscript: String,
        finalText: String,
        provider: String,
        model: String,
        audioDurationMs: Int,
        latencyMs: Int,
        audioFilePath: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.mode = mode
        self.rawTranscript = rawTranscript
        self.finalText = finalText
        self.provider = provider
        self.model = model
        self.audioDurationMs = audioDurationMs
        self.latencyMs = latencyMs
        self.audioFilePath = audioFilePath
    }
}

public struct ExpressionRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let utteranceID: String
    public let original: String
    public let improved: String
    public let normalizedKey: String
    public let type: CorrectionType
    public let note: String
    public let contextSentence: String
    public let occurrenceCount: Int
    public let status: ExpressionStatus
    public let createdAt: Date
    public let lastSeenAt: Date

    public init(
        id: String = UUID().uuidString,
        utteranceID: String,
        original: String,
        improved: String,
        normalizedKey: String,
        type: CorrectionType,
        note: String,
        contextSentence: String,
        occurrenceCount: Int = 1,
        status: ExpressionStatus = .new,
        createdAt: Date = Date(),
        lastSeenAt: Date = Date()
    ) {
        self.id = id
        self.utteranceID = utteranceID
        self.original = original
        self.improved = improved
        self.normalizedKey = normalizedKey
        self.type = type
        self.note = note
        self.contextSentence = contextSentence
        self.occurrenceCount = occurrenceCount
        self.status = status
        self.createdAt = createdAt
        self.lastSeenAt = lastSeenAt
    }
}

public struct GlossaryTerm: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let term: String
    public let hint: String
    public let createdAt: Date

    public init(
        id: String = UUID().uuidString,
        term: String,
        hint: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.term = term
        self.hint = hint
        self.createdAt = createdAt
    }
}

public struct TodayStats: Sendable, Equatable {
    public let utteranceCount: Int
    public let expressionCount: Int
    public let masteredCount: Int

    public init(utteranceCount: Int, expressionCount: Int, masteredCount: Int) {
        self.utteranceCount = utteranceCount
        self.expressionCount = expressionCount
        self.masteredCount = masteredCount
    }
}

public struct CustomKeyShortcut: Codable, Sendable, Equatable {
    public let keyCode: UInt16
    /// Raw CGEventFlags bits masked to command/option/control/shift.
    public let modifierMaskRawValue: UInt64
    public let displayName: String

    public init(keyCode: UInt16, modifierMaskRawValue: UInt64, displayName: String) {
        self.keyCode = keyCode
        self.modifierMaskRawValue = modifierMaskRawValue
        self.displayName = displayName
    }

    /// Default custom combo: Control + Option + Space
    public static let defaultCombo = CustomKeyShortcut(
        keyCode: 49,
        modifierMaskRawValue: 0x00040000 | 0x00080000, // Control | Option
        displayName: "⌃⌥Space"
    )

    /// Default Writing Polish (Diff) combo: Control + Option + E
    public static let defaultWritingDiff = CustomKeyShortcut(
        keyCode: 14,
        modifierMaskRawValue: 0x00040000 | 0x00080000,
        displayName: "⌃⌥E"
    )

    /// Default Inline Chinese Ask combo: Control + Option + A
    public static let defaultInlineAsk = CustomKeyShortcut(
        keyCode: 0,
        modifierMaskRawValue: 0x00040000 | 0x00080000,
        displayName: "⌃⌥A"
    )
}

public enum HotkeyTriggerKey: String, Codable, Sendable, CaseIterable, Identifiable {
    case rightOption
    case leftOption
    case rightCommand
    case fn
    case custom

    public var id: String { rawValue }

    public var keyCode: UInt16 {
        switch self {
        case .rightOption: return 61
        case .leftOption: return 58
        case .rightCommand: return 54
        case .fn: return 63
        case .custom: return 0
        }
    }

    public var displayName: String {
        switch self {
        case .rightOption: return "Right Option (⌥)"
        case .leftOption: return "Left Option (⌥)"
        case .rightCommand: return "Right Command (⌘)"
        case .fn: return "Fn / Globe (🌐)"
        case .custom: return "Custom Shortcut"
        }
    }
}

public enum ThinkingLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case off
    case low
    case medium

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Lowest Latency (Recommended)"
        case .low: return "Low"
        case .medium: return "Medium"
        }
    }

    /// Used by Gemini 2.5 series models that accept `thinkingBudget`.
    public var thinkingBudget: Int {
        switch self {
        case .off: return 0
        case .low: return 256
        case .medium: return 1024
        }
    }

    /// Used by Gemini 3.x / 4.x models that accept `thinkingLevel`.
    public var gemini3ThinkingLevel: String {
        switch self {
        case .off, .low: return "low"
        case .medium: return "medium"
        }
    }
}

public struct GeminiModelPreset: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String

    public init(id: String, title: String, subtitle: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
    }

    public static let recommended: [GeminiModelPreset] = [
        GeminiModelPreset(
            id: "gemini-3.8-flash",
            title: "Gemini 3.8 Flash",
            subtitle: "Default — best balance of code-switching accuracy and speed"
        ),
        GeminiModelPreset(
            id: "gemini-3.5-flash-lite",
            title: "Gemini 3.5 Flash-Lite",
            subtitle: "Fastest & lowest cost for high-frequency short commands"
        ),
        GeminiModelPreset(
            id: "gemini-3.1-pro-preview",
            title: "Gemini 3.1 Pro Preview",
            subtitle: "Higher nuance for long-form writing (higher latency)"
        ),
    ]
}

public struct AppModeRule: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var bundleIdentifier: String
    public var appName: String
    public var mode: InputMode

    public init(
        id: String = UUID().uuidString,
        bundleIdentifier: String,
        appName: String,
        mode: InputMode
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.mode = mode
    }
}

public struct GlossaConfiguration: Codable, Sendable, Equatable {
    public var baseURL: String
    public var modelID: String
    public var thinkingLevel: ThinkingLevel
    public var writingModelID: String
    public var writingThinkingLevel: ThinkingLevel
    public var triggerKey: HotkeyTriggerKey
    public var customShortcut: CustomKeyShortcut
    public var writingDiffShortcut: CustomKeyShortcut
    public var inlineAskShortcut: CustomKeyShortcut
    public var autoSwitchModeByApp: Bool
    public var customAppModeRules: [AppModeRule]
    public var duckMediaWhileRecording: Bool
    public var toastDurationSeconds: Double
    public var defaultMode: InputMode
    public var isPinnedPanelVisible: Bool

    public static let defaultBaseURL = "https://generativelanguage.googleapis.com"
    public static let defaultModelID = "gemini-3.8-flash"

    public init(
        baseURL: String = GlossaConfiguration.defaultBaseURL,
        modelID: String = GlossaConfiguration.defaultModelID,
        thinkingLevel: ThinkingLevel = .off,
        writingModelID: String = GlossaConfiguration.defaultModelID,
        writingThinkingLevel: ThinkingLevel = .low,
        triggerKey: HotkeyTriggerKey = .rightOption,
        customShortcut: CustomKeyShortcut = .defaultCombo,
        writingDiffShortcut: CustomKeyShortcut = .defaultWritingDiff,
        inlineAskShortcut: CustomKeyShortcut = .defaultInlineAsk,
        autoSwitchModeByApp: Bool = true,
        customAppModeRules: [AppModeRule] = [],
        duckMediaWhileRecording: Bool = true,
        toastDurationSeconds: Double = 5.0,
        defaultMode: InputMode = .coding,
        isPinnedPanelVisible: Bool = false
    ) {
        self.baseURL = baseURL
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
        self.writingModelID = writingModelID
        self.writingThinkingLevel = writingThinkingLevel
        self.triggerKey = triggerKey
        self.customShortcut = customShortcut
        self.writingDiffShortcut = writingDiffShortcut
        self.inlineAskShortcut = inlineAskShortcut
        self.autoSwitchModeByApp = autoSwitchModeByApp
        self.customAppModeRules = customAppModeRules
        self.duckMediaWhileRecording = duckMediaWhileRecording
        self.toastDurationSeconds = toastDurationSeconds
        self.defaultMode = defaultMode
        self.isPinnedPanelVisible = isPinnedPanelVisible
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedModelID = try container.decodeIfPresent(String.self, forKey: .modelID) ?? Self.defaultModelID
        self.baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL) ?? Self.defaultBaseURL
        self.modelID = decodedModelID
        self.thinkingLevel = try container.decodeIfPresent(ThinkingLevel.self, forKey: .thinkingLevel) ?? .off
        self.writingModelID = try container.decodeIfPresent(String.self, forKey: .writingModelID) ?? decodedModelID
        self.writingThinkingLevel = try container.decodeIfPresent(ThinkingLevel.self, forKey: .writingThinkingLevel) ?? .low
        self.triggerKey = try container.decodeIfPresent(HotkeyTriggerKey.self, forKey: .triggerKey) ?? .rightOption
        self.customShortcut = try container.decodeIfPresent(CustomKeyShortcut.self, forKey: .customShortcut) ?? .defaultCombo
        self.writingDiffShortcut = try container.decodeIfPresent(CustomKeyShortcut.self, forKey: .writingDiffShortcut) ?? .defaultWritingDiff
        self.inlineAskShortcut = try container.decodeIfPresent(CustomKeyShortcut.self, forKey: .inlineAskShortcut) ?? .defaultInlineAsk
        self.autoSwitchModeByApp = try container.decodeIfPresent(Bool.self, forKey: .autoSwitchModeByApp) ?? true
        self.customAppModeRules = try container.decodeIfPresent([AppModeRule].self, forKey: .customAppModeRules) ?? []
        self.duckMediaWhileRecording = try container.decodeIfPresent(Bool.self, forKey: .duckMediaWhileRecording) ?? true
        self.toastDurationSeconds = try container.decodeIfPresent(Double.self, forKey: .toastDurationSeconds) ?? 5.0
        self.defaultMode = try container.decodeIfPresent(InputMode.self, forKey: .defaultMode) ?? .coding
        self.isPinnedPanelVisible = try container.decodeIfPresent(Bool.self, forKey: .isPinnedPanelVisible) ?? false
    }

    public var activeTriggerDisplayName: String {
        if triggerKey == .custom {
            return customShortcut.displayName
        }
        return triggerKey.displayName
    }
}
