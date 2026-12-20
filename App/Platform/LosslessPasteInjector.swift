import AppKit
import CoreGraphics
import Foundation

/// Injects text at the current cursor via NSPasteboard + simulated Cmd+V,
/// then restores the user's previous pasteboard contents unless changed concurrently.
public struct LosslessPasteInjector: Sendable {
    private struct PasteboardSnapshot: @unchecked Sendable {
        let items: [[NSPasteboard.PasteboardType: Data]]
    }

    private let restoreDelayNanoseconds: UInt64

    public init(restoreDelaySeconds: Double = 0.25) {
        self.restoreDelayNanoseconds = UInt64(max(0.05, restoreDelaySeconds) * 1_000_000_000)
    }

    @MainActor
    public func inject(_ text: String) {
        let pasteboard = NSPasteboard.general
        let snapshot = Self.captureSnapshot(from: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let injectedChangeCount = pasteboard.changeCount

        Self.postCommandV()

        let delay = restoreDelayNanoseconds
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: delay)
            // Never clobber if the user copied something else during the delay
            guard NSPasteboard.general.changeCount == injectedChangeCount else { return }
            Self.restoreSnapshot(snapshot, to: NSPasteboard.general)
        }
    }

    @MainActor
    private static func captureSnapshot(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let copiedItems: [[NSPasteboard.PasteboardType: Data]] = (pasteboard.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }
        return PasteboardSnapshot(items: copiedItems)
    }

    @MainActor
    private static func restoreSnapshot(_ snapshot: PasteboardSnapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }

        let objects: [NSPasteboardItem] = snapshot.items.compactMap { entry in
            guard !entry.isEmpty else { return nil }
            let item = NSPasteboardItem()
            for (type, data) in entry {
                item.setData(data, forType: type)
            }
            return item
        }
        if !objects.isEmpty {
            pasteboard.writeObjects(objects)
        }
    }

    private static func postCommandV() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let vKeyCode: CGKeyCode = 9

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true)
        keyDown?.flags = .maskCommand

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cgAnnotatedSessionEventTap)
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
