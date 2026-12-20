import Foundation

public struct WritingDiffResult: Codable, Sendable, Equatable {
    public let minimalText: String
    public let naturalText: String
    public let summaryNote: String
    public let corrections: [CorrectionItem]

    enum CodingKeys: String, CodingKey {
        case minimalText = "minimal_text"
        case naturalText = "natural_text"
        case summaryNote = "summary_note"
        case corrections
    }

    public init(
        minimalText: String,
        naturalText: String,
        summaryNote: String,
        corrections: [CorrectionItem]
    ) {
        self.minimalText = minimalText
        self.naturalText = naturalText
        self.summaryNote = summaryNote
        self.corrections = corrections
    }
}

public struct InlineAskSuggestion: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(register)|\(expression)" }
    public let expression: String
    public let register: String
    public let note: String
    public let example: String

    public init(
        expression: String,
        register: String,
        note: String,
        example: String = ""
    ) {
        self.expression = expression
        self.register = register
        self.note = note
        self.example = example
    }
}

public struct InlineAskResult: Codable, Sendable, Equatable {
    public let query: String
    public let suggestions: [InlineAskSuggestion]

    public init(query: String, suggestions: [InlineAskSuggestion]) {
        self.query = query
        self.suggestions = suggestions
    }
}
