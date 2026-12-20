import AppKit
import SwiftUI

/// Borderless, floating NSPanel that never activates the app or steals keyboard focus.
public final class NonActivatingPanel: NSPanel {
    public init(contentRect: NSRect, ignoresMouseEvents: Bool = true) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        self.ignoresMouseEvents = ignoresMouseEvents
        animationBehavior = .utilityWindow
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public static func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        if let screenWithMouse = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            return screenWithMouse
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}
