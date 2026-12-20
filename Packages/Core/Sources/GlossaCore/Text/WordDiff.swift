import Foundation

public enum WordDiffSegment: Sendable, Equatable {
    case unchanged(String)
    case removed(String)
    case added(String)
}

/// Computes minimal word-level diffs preserving exact whitespace tokens for clean inline display.
public enum WordDiff {
    public static func diff(original: String, revised: String) -> [WordDiffSegment] {
        if original == revised {
            return original.isEmpty ? [] : [.unchanged(original)]
        }

        let a = tokenize(original)
        let b = tokenize(revised)

        // Guard against quadratic blowup on very long pasted essays (> 400 tokens -> fallback diff)
        if a.count * b.count > 160_000 {
            var fallback: [WordDiffSegment] = []
            if !original.isEmpty { fallback.append(.removed(original)) }
            if !revised.isEmpty { fallback.append(.added(revised)) }
            return fallback
        }

        let m = a.count
        let n = b.count
        var lcs = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)

        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    lcs[i][j] = lcs[i + 1][j + 1] + 1
                } else {
                    lcs[i][j] = max(lcs[i + 1][j], lcs[i][j + 1])
                }
            }
        }

        var raw: [WordDiffSegment] = []
        var i = 0
        var j = 0
        while i < m && j < n {
            if a[i] == b[j] {
                raw.append(.unchanged(a[i]))
                i += 1
                j += 1
            } else if lcs[i + 1][j] >= lcs[i][j + 1] {
                raw.append(.removed(a[i]))
                i += 1
            } else {
                raw.append(.added(b[j]))
                j += 1
            }
        }
        while i < m {
            raw.append(.removed(a[i]))
            i += 1
        }
        while j < n {
            raw.append(.added(b[j]))
            j += 1
        }

        return mergeAdjacent(raw)
    }

    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var currentIsSpace: Bool? = nil

        for ch in text {
            let isSpace = ch.isWhitespace
            if let prev = currentIsSpace, prev != isSpace {
                tokens.append(current)
                current = String(ch)
                currentIsSpace = isSpace
            } else {
                current.append(ch)
                currentIsSpace = isSpace
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    private static func mergeAdjacent(_ segments: [WordDiffSegment]) -> [WordDiffSegment] {
        var merged: [WordDiffSegment] = []
        for seg in segments {
            guard let last = merged.last else {
                merged.append(seg)
                continue
            }
            switch (last, seg) {
            case (.unchanged(let lhs), .unchanged(let rhs)):
                merged[merged.count - 1] = .unchanged(lhs + rhs)
            case (.removed(let lhs), .removed(let rhs)):
                merged[merged.count - 1] = .removed(lhs + rhs)
            case (.added(let lhs), .added(let rhs)):
                merged[merged.count - 1] = .added(lhs + rhs)
            default:
                merged.append(seg)
            }
        }
        return merged
    }
}
