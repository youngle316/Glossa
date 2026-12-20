import AppKit
import GlossaCore
import SwiftUI

@MainActor
public final class CorrectionToastController {
    private let model = CorrectionToastModel()
    private var panel: NonActivatingPanel?
    private var hostingView: NSHostingView<CorrectionToastView>?
    private var dismissTask: Task<Void, Never>?
    private var presentationToken: UInt64 = 0

    public init() {}

    public func show(
        expressions: [ExpressionRecord],
        totalSavedCount: Int,
        durationSeconds: Double = 4.0
    ) {
        guard !expressions.isEmpty else { return }

        dismissTask?.cancel()
        presentationToken &+= 1
        let activeToken = presentationToken

        model.expressions = expressions
        model.totalSavedCount = totalSavedCount

        if panel == nil {
            let newPanel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 324, height: 110),
                ignoresMouseEvents: true
            )
            let host = NSHostingView(rootView: CorrectionToastView(model: model))
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            newPanel.contentView = host
            panel = newPanel
            hostingView = host
        }

        guard let panel, let hostingView else { return }
        // Force synchronous SwiftUI refresh so fittingSize reflects the newly assigned expressions
        hostingView.rootView = CorrectionToastView(model: model)
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let width: CGFloat = 324
        let height = max(72, fittingSize.height)

        if let screen = NonActivatingPanel.activeScreen() {
            let visible = screen.visibleFrame
            let x = visible.maxX - width - 16
            let y = visible.maxY - height - 16
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }

        panel.alphaValue = 0.0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1.0
        }

        let delayNs = UInt64(max(1.5, durationSeconds) * 1_000_000_000)
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            self?.dismiss(expectedToken: activeToken)
        }
    }

    public func dismiss() {
        presentationToken &+= 1
        dismiss(expectedToken: presentationToken)
    }

    private func dismiss(expectedToken: UInt64) {
        dismissTask?.cancel()
        dismissTask = nil
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.presentationToken == expectedToken else { return }
                panel.orderOut(nil)
            }
        })
    }
}
