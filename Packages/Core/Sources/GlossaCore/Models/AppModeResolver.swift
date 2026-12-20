import Foundation

public enum AppModeResolver {
    private static let builtInCodingBundles: Set<String> = [
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.microsoft.vscode",
        "com.microsoft.vscodeinsiders",
        "com.apple.dt.xcode",
        "com.apple.terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.warp-stable",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "dev.zed.zed",
        "dev.zed.zed-preview",
        "com.sublimetext.4",
        "com.github.wez.wezterm",
    ]

    private static let builtInCodingBundlePrefixes: [String] = [
        "com.jetbrains.",
        "com.todesktop.",
    ]

    private static let builtInCodingAppNames: Set<String> = [
        "cursor", "code", "visual studio code", "xcode", "terminal",
        "iterm2", "ghostty", "warp", "kitty", "alacritty", "zed",
        "supaterm", "rex", "antigravity", "windsurf", "codex",
    ]

    private static let builtInWritingBundles: Set<String> = [
        "com.apple.safari",
        "com.google.chrome",
        "company.thebrowser.browser", // Arc
        "org.mozilla.firefox",
        "com.brave.browser",
        "com.microsoft.edgemac",
        "com.apple.notes",
        "com.apple.mail",
        "com.apple.iwork.pages",
        "notion.id",
        "md.obsidian",
        "net.shinyfrog.bear",
        "com.lukilabs.lukiapp", // Craft
        "com.ulyssesapp.mac",
        "com.tinyspeck.slackmacgap",
        "com.hnc.discord",
        "com.linear",
        "com.readdle.smartemail-macos",
    ]

    private static let builtInWritingAppNames: Set<String> = [
        "safari", "google chrome", "chrome", "arc", "firefox", "brave browser",
        "microsoft edge", "notes", "mail", "pages", "notion", "obsidian",
        "bear", "craft", "ulysses", "slack", "discord", "linear", "substack",
    ]

    public static func resolve(
        appContext: AppContext?,
        configuration: GlossaConfiguration
    ) -> InputMode {
        guard configuration.autoSwitchModeByApp, let appContext else {
            return configuration.defaultMode
        }

        let bundle = appContext.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let name = appContext.appName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""

        // 1. Custom user rules always win
        for rule in configuration.customAppModeRules {
            let ruleBundle = rule.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let ruleName = rule.appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !ruleBundle.isEmpty && ruleBundle == bundle {
                return rule.mode
            }
            if ruleBundle.isEmpty && !ruleName.isEmpty && ruleName == name {
                return rule.mode
            }
        }

        // 2. Built-in coding bundle IDs / prefixes / names
        if !bundle.isEmpty {
            if builtInCodingBundles.contains(bundle)
                || builtInCodingBundlePrefixes.contains(where: { bundle.hasPrefix($0) }) {
                return .coding
            }
            if builtInWritingBundles.contains(bundle) {
                return .writing
            }
        }

        if !name.isEmpty {
            if builtInCodingAppNames.contains(name) {
                return .coding
            }
            if builtInWritingAppNames.contains(name) {
                return .writing
            }
        }

        return configuration.defaultMode
    }
}
