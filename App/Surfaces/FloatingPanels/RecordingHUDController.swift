import AppKit
import GlossaCore
import SwiftUI

@MainActor
public final class RecordingHUDController {
    private let model = RecordingHUDModel()
    private var panel: NonActivatingPanel?
    private var hostingView: NSHostingView<RecordingHUDView>?
    private var autoHideTask: Task<Void, Never>?

    private static let compactPanelSize = NSSize(width: 150, height: 66)

    public init() {}

    public func showRecording(mode: RecordingTriggerMode) {
        autoHideTask?.cancel()
        model.resetLevels()
        model.phase = .recording(mode)
        presentCompactCapsule()
    }

    public func updateLevel(_ level: Float) {
        model.pushLevel(level)
    }

    public func showProcessing() {
        autoHideTask?.cancel()
        // Update phase in place so the existing capsule morphs seamlessly without resetting SwiftUI state
        withAnimation(.easeInOut(duration: 0.22)) {
            model.phase = .processing
        }
        if panel?.isVisible != true {
            presentCompactCapsule()
        }
    }

    public func showError(_ message: String, durationSeconds: Double = 3.5) {
        autoHideTask?.cancel()
        model.phase = .error(message)
        presentErrorPanel()

        let delayNs = UInt64(max(1.0, durationSeconds) * 1_000_000_000)
        autoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    public func hide() {
        autoHideTask?.cancel()
        autoHideTask = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let newPanel = NonActivatingPanel(
            contentRect: NSRect(origin: .zero, size: Self.compactPanelSize),
            ignoresMouseEvents: true,
            useNativeChrome: false
        )
        let host = NSHostingView(rootView: RecordingHUDView(model: model))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        newPanel.contentView = host
        panel = newPanel
        hostingView = host
    }

    private func presentCompactCapsule() {
        ensurePanel()
        guard let panel else { return }

        let size = Self.compactPanelSize
        if let screen = NonActivatingPanel.activeScreen() {
            let visible = screen.visibleFrame
            let x = visible.midX - (size.width / 2)
            let y = visible.minY + 56
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }

    private func presentErrorPanel() {
        ensurePanel()
        guard let panel, let hostingView else { return }

        hostingView.rootView = RecordingHUDView(model: model)
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let width = max(220, min(420, fittingSize.width))
        let height = max(66, fittingSize.height)

        if let screen = NonActivatingPanel.activeScreen() {
            let visible = screen.visibleFrame
            let x = visible.midX - (width / 2)
            let y = visible.minY + 56
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }
}
