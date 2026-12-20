import AppKit
import SwiftUI

/// Floating NSPanel that never activates the app or steals keyboard focus.
/// When `useNativeChrome` is true, uses `.titled` + `.fullSizeContentView` with a transparent hidden
/// titlebar so macOS WindowServer provides authentic continuous corners, native drop shadows, and
/// genuine `.popover` visual effect material without any square border artifacts.
public final class NonActivatingPanel: NSPanel {
    public init(
        contentRect: NSRect,
        ignoresMouseEvents: Bool = true,
        useNativeChrome: Bool = false,
        resizable: Bool = false
    ) {
        var mask: NSWindow.StyleMask = [.nonactivatingPanel]
        if useNativeChrome {
            mask.insert(.titled)
            mask.insert(.fullSizeContentView)
            if resizable {
                mask.insert(.resizable)
            }
        } else {
            mask.insert(.borderless)
        }

        super.init(
            contentRect: contentRect,
            styleMask: mask,
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        self.ignoresMouseEvents = ignoresMouseEvents
        animationBehavior = .utilityWindow

        if useNativeChrome {
            titleVisibility = .hidden
            titlebarAppearsTransparent = true
            titlebarSeparatorStyle = .none
            isOpaque = false
            backgroundColor = .clear
            hasShadow = true
            isMovableByWindowBackground = false
            standardWindowButton(.closeButton)?.isHidden = true
            standardWindowButton(.miniaturizeButton)?.isHidden = true
            standardWindowButton(.zoomButton)?.isHidden = true
        } else {
            backgroundColor = .clear
            isOpaque = false
            hasShadow = false
        }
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

    /// Installs a SwiftUI view inside a native macOS `NSVisualEffectView` (.popover material)
    /// so light/dark translucency matches first-party macOS popovers and inspector panels.
    public func installNativeMaterialContent<Content: View>(_ rootView: Content) -> NSHostingView<Content> {
        let effectView = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        effectView.material = .popover
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.autoresizingMask = [.width, .height]

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.safeAreaRegions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        effectView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: effectView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
        ])

        contentView = effectView
        return hostingView
    }
}

/// Native AppKit drag surface that enables first-click dragging on a `.nonactivatingPanel`
/// without stealing focus from the user's active editor or terminal.
public struct WindowDragArea: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSView {
        DraggableHeaderNSView()
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableHeaderNSView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
