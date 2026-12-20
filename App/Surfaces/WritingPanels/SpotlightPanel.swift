import AppKit
import SwiftUI

/// Spotlight-style key-capable floating NSPanel with native macOS continuous corners,
/// native `.popover` visual effect material, and click-outside dismissal.
public final class SpotlightPanel: NSPanel {
    public var onResignKeyDismiss: (@MainActor () -> Void)?
    private var resignDismissTask: Task<Void, Never>?

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public func cancelPendingDismiss() {
        resignDismissTask?.cancel()
        resignDismissTask = nil
    }

    public func activateAndShow() {
        cancelPendingDismiss()
        NSApp.activate()
        orderFrontRegardless()
        makeKeyAndOrderFront(nil)
    }

    public override func becomeKey() {
        super.becomeKey()
        cancelPendingDismiss()
    }

    public override func resignKey() {
        super.resignKey()
        cancelPendingDismiss()
        resignDismissTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, !self.isKeyWindow, self.isVisible else { return }
            self.onResignKeyDismiss?()
        }
    }

    public func installNativePopoverContent<Content: View>(_ rootView: Content) -> NSHostingView<Content> {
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

    public func positionUpperCenter(width: CGFloat, height: CGFloat) {
        guard let screen = NonActivatingPanel.activeScreen() else { return }
        let visible = screen.visibleFrame
        let x = visible.midX - (width / 2)
        let y = max(visible.minY + 40, visible.maxY - height - 120)
        setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    /// Resizes an already-visible panel while keeping its top edge anchored and staying on the same screen.
    public func resizeAnchoringTop(width: CGFloat, height: CGFloat) {
        let current = frame
        let visible = (screen ?? NonActivatingPanel.activeScreen())?.visibleFrame
        let topY = current.maxY
        var newY = topY - height
        var newX = current.midX - (width / 2)
        if let visible {
            newY = max(visible.minY + 24, min(newY, visible.maxY - height - 24))
            newX = max(visible.minX + 16, min(newX, visible.maxX - width - 16))
        }
        setFrame(NSRect(x: newX, y: newY, width: width, height: height), display: true)
    }
}
