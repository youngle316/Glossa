import Foundation

public enum PromptBuilderError: Error, LocalizedError, Sendable {
    case missingTemplate(String)

    public var errorDescription: String? {
        switch self {
        case .missingTemplate(let name):
            return "Missing bundled prompt template: \(name).md"
        }
    }
}

public struct PromptBuilder: Sendable {
    public init() {}

    public func buildSystemInstruction(
        mode: InputMode,
        glossary: [GlossaryTerm],
        appContext: AppContext?
    ) throws -> String {
        let templateName: String
        switch mode {
        case .coding:
            templateName = "CodingMode"
        case .writing:
            templateName = "WritingMode"
        }

        let basePrompt = try loadTemplate(named: templateName)
        return assemble(basePrompt: basePrompt, glossary: glossary, appContext: appContext)
    }

    public func buildWritingDiffInstruction(
        glossary: [GlossaryTerm],
        appContext: AppContext?
    ) throws -> String {
        let basePrompt = try loadTemplate(named: "WritingDiff")
        return assemble(
            basePrompt: basePrompt,
            glossary: glossary,
            appContext: appContext,
            includeSelectedText: false,
            glossaryCue: "Preserve exact spelling and casing for these terms:"
        )
    }

    public func buildInlineAskInstruction(
        glossary: [GlossaryTerm],
        appContext: AppContext?
    ) throws -> String {
        let basePrompt = try loadTemplate(named: "InlineAsk")
        return assemble(
            basePrompt: basePrompt,
            glossary: glossary,
            appContext: appContext,
            includeSelectedText: false,
            glossaryCue: "Preserve exact spelling and casing for these terms:"
        )
    }

    private func assemble(
        basePrompt: String,
        glossary: [GlossaryTerm],
        appContext: AppContext?,
        includeSelectedText: Bool = true,
        glossaryCue: String = "Preserve exact spelling and casing for these terms when spoken:"
    ) -> String {
        var sections: [String] = [basePrompt.trimmingCharacters(in: .whitespacesAndNewlines)]

        if let contextSection = formatContextSection(appContext, includeSelectedText: includeSelectedText) {
            sections.append(contextSection)
        }

        if let glossarySection = formatGlossarySection(glossary, cue: glossaryCue) {
            sections.append(glossarySection)
        }

        return sections.joined(separator: "\n\n")
    }

    private func loadTemplate(named name: String) throws -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "md") else {
            throw PromptBuilderError.missingTemplate(name)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func formatContextSection(_ appContext: AppContext?, includeSelectedText: Bool) -> String? {
        guard let appContext else { return nil }

        var lines: [String] = []
        let appName = appContext.appName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bundleID = appContext.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !appName.isEmpty && !bundleID.isEmpty {
            lines.append("Active App: \(appName) (\(bundleID))")
        } else if !appName.isEmpty {
            lines.append("Active App: \(appName)")
        } else if !bundleID.isEmpty {
            lines.append("Active App: \(bundleID)")
        }

        if includeSelectedText,
           let selected = appContext.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty {
            lines.append("Selected Text Context:\n\(selected)")
        }

        guard !lines.isEmpty else { return nil }
        return "## Active Context\n" + lines.joined(separator: "\n")
    }

    private func formatGlossarySection(_ glossary: [GlossaryTerm], cue: String) -> String? {
        let cleaned = glossary.compactMap { item -> String? in
            let term = item.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { return nil }
            let hint = item.hint.trimmingCharacters(in: .whitespacesAndNewlines)
            return hint.isEmpty ? "- \(term)" : "- \(term): \(hint)"
        }

        guard !cleaned.isEmpty else { return nil }
        return "## Personal Technical Glossary\n\(cue)\n"
            + cleaned.joined(separator: "\n")
    }
}
