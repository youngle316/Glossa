import AppKit
import ApplicationServices
import Foundation
import GlossaCore

public struct FrontmostAppReader: Sendable {
    public init() {}

    @MainActor
    public func captureContext(includeSelectedText: Bool = false) -> AppContext {
        let app = NSWorkspace.shared.frontmostApplication
        let selectedText = includeSelectedText ? readSelectedText() : nil
        return AppContext(
            bundleIdentifier: app?.bundleIdentifier,
            appName: app?.localizedName,
            selectedText: selectedText
        )
    }

    /// Reserved for Phase 2 (Writing Diff / Inline Ask). Returns nil cleanly if Accessibility is unavailable.
    public func readSelectedText() -> String? {
        guard AXIsProcessTrusted() else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard focusStatus == .success, let focusedElement = focusedRef else {
            return nil
        }

        // swiftlint:disable:next force_cast
        let axElement = focusedElement as! AXUIElement
        var selectedRef: CFTypeRef?
        let selectedStatus = AXUIElementCopyAttributeValue(
            axElement,
            kAXSelectedTextAttribute as CFString,
            &selectedRef
        )
        guard selectedStatus == .success, let text = selectedRef as? String else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
