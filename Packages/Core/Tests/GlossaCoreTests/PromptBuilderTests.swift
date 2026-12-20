import XCTest
@testable import GlossaCore

final class PromptBuilderTests: XCTestCase {
    func testCodingModeLoadsBundledTemplateAndInjectsGlossaryAndAppContext() throws {
        let builder = PromptBuilder()
        let glossary = [
            GlossaryTerm(term: "Next.js", hint: "React framework"),
            GlossaryTerm(term: "pnpm", hint: ""),
        ]
        let context = AppContext(bundleIdentifier: "com.todesktop.230313mzl4w4u92", appName: "Cursor")

        let prompt = try builder.buildSystemInstruction(
            mode: .coding,
            glossary: glossary,
            appContext: context
        )

        XCTAssertTrue(prompt.contains("vibe-coding"))
        XCTAssertTrue(prompt.contains("raw_transcript"))
        XCTAssertTrue(prompt.contains("Active App: Cursor (com.todesktop.230313mzl4w4u92)"))
        XCTAssertTrue(prompt.contains("- Next.js: React framework"))
        XCTAssertTrue(prompt.contains("- pnpm"))
        XCTAssertFalse(prompt.contains("- pnpm:"))
    }

    func testWritingModeOmitsEmptyGlossaryAndContextSections() throws {
        let builder = PromptBuilder()
        let prompt = try builder.buildSystemInstruction(
            mode: .writing,
            glossary: [],
            appContext: nil
        )

        XCTAssertTrue(prompt.contains("Substack"))
        XCTAssertFalse(prompt.contains("## Personal Technical Glossary"))
        XCTAssertFalse(prompt.contains("## Active Context"))
    }
}
