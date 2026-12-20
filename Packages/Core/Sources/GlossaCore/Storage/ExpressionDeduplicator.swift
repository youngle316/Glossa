import Foundation

public enum ExpressionDeduplicator {
    private static let outerTrimSet: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.formUnion(.punctuationCharacters)
        return set
    }()

    public static func normalizeFragment(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: outerTrimSet).lowercased()
        let components = trimmed.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        return components.joined(separator: " ")
    }

    public static func normalizedKey(original: String, improved: String) -> String {
        "\(normalizeFragment(original))=>\(normalizeFragment(improved))"
    }
}
