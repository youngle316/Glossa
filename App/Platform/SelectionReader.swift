import AppKit
import ApplicationServices
import Foundation
import GlossaCore

public struct SelectionCapture: @unchecked Sendable {
    public let selectedText: String?
    public let appContext: AppContext
    public let targetApplication: NSRunningApplication?

    public init(
        selectedText: String?,
        appContext: AppContext,
        targetApplication: NSRunningApplication?
    ) {
        self.selectedText = selectedText
        self.appContext = appContext
        self.targetApplication = targetApplication
    }
}

/// Reads currently selected text from the frontmost app.
/// Uses AXUIElement first (zero clipboard impact), and falls back to a lossless simulated Cmd+C
/// (snapshot -> copy -> poll -> immediate restore) for browsers & rich-text editors like Substack/Chrome/Notion.
public struct SelectionReader: Sendable {
    private let frontmostReader: FrontmostAppReader

    public init(frontmostReader: FrontmostAppReader = FrontmostAppReader()) {
        self.frontmostReader = frontmostReader
    }

    @MainActor
    public func captureSelection(allowClipboardFallback: Bool = true) async -> SelectionCapture {
        let targetApp = NSWorkspace.shared.frontmostApplication
        let baseContext = AppContext(
            bundleIdentifier: targetApp?.bundleIdentifier,
            appName: targetApp?.localizedName,
            selectedText: nil
        )

        // 1. Fast path: AXUIElement direct selection read
        if let axText = frontmostReader.readSelectedText(), !axText.isEmpty {
            let enriched = AppContext(
                bundleIdentifier: baseContext.bundleIdentifier,
                appName: baseContext.appName,
                selectedText: axText
            )
            return SelectionCapture(
                selectedText: axText,
                appContext: enriched,
                targetApplication: targetApp
            )
        }

        // 2. Lossless Cmd+C fallback for Chrome / Safari / Substack / Electron editors
        guard allowClipboardFallback,
              AXIsProcessTrusted(),
              targetApp?.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return SelectionCapture(
                selectedText: nil,
                appContext: baseContext,
                targetApplication: targetApp
            )
        }

        // Wait briefly for physical trigger modifiers (⌃/⌥/⇧/⌘) to release so WindowServer/Chromium
        // doesn't merge them into our synthetic Cmd+C (e.g. turning it into ⌃⌥⌘C).
        let blockingModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        for _ in 0..<11 {
            if Task.isCancelled {
                return SelectionCapture(selectedText: nil, appContext: baseContext, targetApplication: targetApp)
            }
            let currentFlags = CGEventSource.flagsState(.hidSystemState)
            if currentFlags.intersection(blockingModifiers).isEmpty {
                break
            }
            do {
                try await Task.sleep(nanoseconds: 20_000_000)
            } catch {
                return SelectionCapture(selectedText: nil, appContext: baseContext, targetApplication: targetApp)
            }
        }

        guard !Task.isCancelled else {
            return SelectionCapture(selectedText: nil, appContext: baseContext, targetApplication: targetApp)
        }

        let pasteboard = NSPasteboard.general
        let snapshot = LosslessPasteInjector.captureSnapshot(from: pasteboard)
        let beforeCount = pasteboard.changeCount

        LosslessPasteInjector.postCommandKey(virtualKey: 8) // Cmd+C

        var copiedText: String? = nil
        var observedChangeCount: Int? = nil
        for _ in 0..<14 {
            do {
                try await Task.sleep(nanoseconds: 20_000_000)
            } catch {
                if pasteboard.changeCount != beforeCount {
                    LosslessPasteInjector.restoreSnapshot(snapshot, to: pasteboard)
                }
                return SelectionCapture(selectedText: nil, appContext: baseContext, targetApplication: targetApp)
            }
            if pasteboard.changeCount != beforeCount {
                observedChangeCount = pasteboard.changeCount
                let raw = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let raw, !raw.isEmpty {
                    copiedText = raw
                }
                break
            }
        }

        // Restore original clipboard immediately if our simulated Cmd+C modified it (and no concurrent copy overwrote it)
        if let observedChangeCount, pasteboard.changeCount == observedChangeCount {
            LosslessPasteInjector.restoreSnapshot(snapshot, to: pasteboard)
        }

        let enriched = AppContext(
            bundleIdentifier: baseContext.bundleIdentifier,
            appName: baseContext.appName,
            selectedText: copiedText
        )
        return SelectionCapture(
            selectedText: copiedText,
            appContext: enriched,
            targetApplication: targetApp
        )
    }
}
