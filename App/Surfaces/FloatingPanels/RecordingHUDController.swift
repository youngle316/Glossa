import AppKit
import GlossaCore
import SwiftUI

@MainActor
public final class RecordingHUDController {
    private let model = RecordingHUDModel()
    private var panel: NonActivatingPanel?
    private var hostingView: NSHostingView<RecordingHUDView>?
    private var autoHideTask: Task<Void, Never>?

    public init() {}

    public func showRecording(mode: RecordingTriggerMode) {
        autoHideTask?.cancel()
        model.resetLevels()
        model.phase = .recording(mode)
        presentPanel()
    }

    public func updateLevel(_ level: Float) {
        model.pushLevel(level)
    }

    public func showProcessing() {
        autoHideTask?.cancel()
        model.phase = .processing
        presentPanel()
    }

    public func showError(_ message: String, durationSeconds: Double = 3.5) {
        autoHideTask?.cancel()
        model.phase = .error(message)
        presentPanel()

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

    private func presentPanel() {
        if panel == nil {
            let newPanel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 44),
                ignoresMouseEvents: true
            )
            let host = NSHostingView(rootView: RecordingHUDView(model: model))
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            newPanel.contentView = host
            panel = newPanel
            hostingView = host
        }

        guard let panel, let hostingView else { return }
        // Force synchronous SwiftUI view update before measuring fittingSize
        hostingView.rootView = RecordingHUDView(model: model)
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let width = max(180, min(400, fittingSize.width))
        let height = max(40, fittingSize.height)

        if let screen = NonActivatingPanel.activeScreen() {
            let visible = screen.visibleFrame
            let x = visible.midX - (width / 2)
            let y = visible.minY + 68
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }
}
