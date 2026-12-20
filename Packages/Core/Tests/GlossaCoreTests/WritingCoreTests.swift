import XCTest
@testable import GlossaCore

final class WritingCoreTests: XCTestCase {
    func testAppModeResolverAppliesBuiltInRulesCustomOverridesAndToggle() {
        var config = GlossaConfiguration(autoSwitchModeByApp: true, defaultMode: .coding)

        // Built-in writing apps
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome"),
                configuration: config
            ),
            .writing
        )
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.apple.Notes", appName: "Notes"),
                configuration: config
            ),
            .writing
        )

        // Built-in coding apps
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.todesktop.230313mzl4w4u92", appName: "Cursor"),
                configuration: config
            ),
            .coding
        )
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.mitchellh.ghostty", appName: "Ghostty"),
                configuration: config
            ),
            .coding
        )

        // Custom rule overrides built-in Chrome rule -> coding
        config.customAppModeRules = [
            AppModeRule(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome", mode: .coding),
        ]
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.google.Chrome", appName: "Google Chrome"),
                configuration: config
            ),
            .coding
        )

        // Non-Cursor ToDesktop apps must NOT be misclassified as coding
        config.defaultMode = .writing
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.todesktop.readwise-reader", appName: "Reader"),
                configuration: config
            ),
            .writing
        )

        // Unknown app falls back to defaultMode
        config.defaultMode = .writing
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.unknown.app", appName: "CustomApp"),
                configuration: config
            ),
            .writing
        )

        // Auto switch disabled always uses defaultMode
        config.autoSwitchModeByApp = false
        XCTAssertEqual(
            AppModeResolver.resolve(
                appContext: AppContext(bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode"),
                configuration: config
            ),
            .writing
        )
    }

    func testWordDiffComputesMinimalWordLevelEdits() {
        let segments = WordDiff.diff(
            original: "change the pinned panel background color",
            revised: "change the pinned panel's background color"
        )
        XCTAssertEqual(segments, [
            .unchanged("change the pinned "),
            .removed("panel"),
            .added("panel's"),
            .unchanged(" background color"),
        ])

        let identical = WordDiff.diff(original: "Hello world.", revised: "Hello world.")
        XCTAssertEqual(identical, [.unchanged("Hello world.")])
    }

    func testPromptBuilderLoadsWritingDiffAndInlineAskTemplates() throws {
        let builder = PromptBuilder()
        let glossary = [GlossaryTerm(term: "Substack", hint: "Newsletter platform")]
        let ctx = AppContext(bundleIdentifier: "com.google.Chrome", appName: "Chrome", selectedText: "I want to reclaim my focus.")

        let diffPrompt = try builder.buildWritingDiffInstruction(glossary: glossary, appContext: ctx)
        XCTAssertTrue(diffPrompt.contains("minimal_text"))
        XCTAssertTrue(diffPrompt.contains("natural_text"))
        XCTAssertTrue(diffPrompt.contains("- Substack: Newsletter platform"))
        XCTAssertTrue(diffPrompt.contains("Chrome"))
        XCTAssertFalse(diffPrompt.contains("I want to reclaim my focus."), "selectedText should live in userPrompt only, not duplicated in systemInstruction")

        let askPrompt = try builder.buildInlineAskInstruction(glossary: glossary, appContext: ctx)
        XCTAssertTrue(askPrompt.contains("suggestions"))
        XCTAssertTrue(askPrompt.contains("Chrome"))
        XCTAssertFalse(askPrompt.contains("I want to reclaim my focus."), "selectedText should live in userPrompt only, not duplicated in systemInstruction")
    }

    func testConfigurationDecodesLegacyV1PayloadWithPhase2Defaults() throws {
        let v1JSON = """
        {
          "baseURL": "https://example.com",
          "modelID": "gemini-3.5-flash-lite",
          "thinkingLevel": "low",
          "triggerKey": "rightOption",
          "duckMediaWhileRecording": false,
          "toastDurationSeconds": 6.0,
          "defaultMode": "coding"
        }
        """
        let decoded = try JSONDecoder().decode(GlossaConfiguration.self, from: Data(v1JSON.utf8))
        XCTAssertEqual(decoded.writingModelID, "gemini-3.5-flash-lite")
        XCTAssertEqual(decoded.writingDiffShortcut, .defaultWritingDiff)
        XCTAssertEqual(decoded.inlineAskShortcut, .defaultInlineAsk)
        XCTAssertTrue(decoded.autoSwitchModeByApp)
    }
}
