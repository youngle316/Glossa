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
    private var isHovered: Bool = false

    public init() {}

    public func show(
        expressions: [ExpressionRecord],
        totalSavedCount: Int,
        durationSeconds: Double = 5.0,
        onCopy: @escaping @MainActor (String) -> Void,
        onPinPanel: @escaping @MainActor () -> Void
    ) {
        guard !expressions.isEmpty else { return }

        dismissTask?.cancel()
        isHovered = false
        presentationToken &+= 1
        let activeToken = presentationToken

        model.expressions = expressions
        model.totalSavedCount = totalSavedCount

        let view = CorrectionToastView(
            model: model,
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering, token: activeToken)
            },
            onCopy: onCopy,
            onPinPanel: { [weak self] in
                self?.dismiss()
                onPinPanel()
            },
            onDismiss: { [weak self] in
                self?.dismiss()
            }
        )

        if panel == nil {
            let newPanel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 336, height: 120),
                ignoresMouseEvents: false
            )
            let host = NSHostingView(rootView: view)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            newPanel.contentView = host
            panel = newPanel
            hostingView = host
        } else {
            hostingView?.rootView = view
        }

        guard let panel, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let width: CGFloat = 336
        let height = max(84, fittingSize.height)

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

        scheduleAutoDismiss(after: max(2.0, durationSeconds), token: activeToken)
    }

    public func dismiss() {
        presentationToken &+= 1
        isHovered = false
        dismiss(expectedToken: presentationToken)
    }

    private func handleHoverChanged(_ hovering: Bool, token: UInt64) {
        guard presentationToken == token else { return }
        isHovered = hovering
        if hovering {
            dismissTask?.cancel()
            dismissTask = nil
        } else {
            // Give a gentle grace period after cursor moves away
            scheduleAutoDismiss(after: 2.0, token: token)
        }
    }

    private func scheduleAutoDismiss(after seconds: Double, token: UInt64) {
        dismissTask?.cancel()
        let delayNs = UInt64(max(1.0, seconds) * 1_000_000_000)
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self, !self.isHovered else { return }
            self.dismiss(expectedToken: token)
        }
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
