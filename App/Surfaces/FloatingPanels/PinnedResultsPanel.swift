import AppKit
import GlossaCore
import SwiftUI

/// Always-on-top, non-activating, draggable floating review panel pinned near the top of the screen.
/// Updates live on every dictation so the user can check transcriptions & corrections without losing focus.
@MainActor
public final class PinnedResultsPanelController {
    private var panel: NonActivatingPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var isCompact: Bool = false
    private var hasPositionedOnce: Bool = false

    public init() {}

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    public var isExpandedVisible: Bool {
        isVisible && !isCompact
    }

    public func show(coordinator: GlossaCoordinator, openSettingsAction: @escaping @MainActor () -> Void) {
        if panel == nil {
            let newPanel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 400),
                ignoresMouseEvents: false
            )
            newPanel.isMovable = true
            panel = newPanel
        }

        guard let panel else { return }
        let rootView = AnyView(
            PinnedResultsPanelView(
                coordinator: coordinator,
                isCompact: isCompact,
                onToggleCompact: { [weak self, weak coordinator] in
                    guard let self, let coordinator else { return }
                    self.isCompact.toggle()
                    self.show(coordinator: coordinator, openSettingsAction: openSettingsAction)
                },
                onUnpin: { [weak coordinator] in
                    coordinator?.setPinnedPanelVisible(false)
                },
                onOpenSettings: openSettingsAction
            )
        )

        if let hostingView {
            hostingView.rootView = rootView
        } else {
            let host = NSHostingView(rootView: rootView)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = host
            hostingView = host
        }

        let targetWidth: CGFloat = isCompact ? 348 : 364
        let targetHeight: CGFloat = isCompact ? 50 : 404

        if !hasPositionedOnce {
            if let screen = NonActivatingPanel.activeScreen() {
                let visible = screen.visibleFrame
                let x = visible.maxX - targetWidth - 18
                let y = visible.maxY - targetHeight - 12
                panel.setFrame(NSRect(x: x, y: y, width: targetWidth, height: targetHeight), display: true)
            }
            hasPositionedOnce = true
        } else {
            // Preserve the top-right anchor when toggling between compact & expanded
            let current = panel.frame
            let newY = current.maxY - targetHeight
            let newX = current.maxX - targetWidth
            panel.setFrame(NSRect(x: newX, y: newY, width: targetWidth, height: targetHeight), display: true, animate: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }

    public func hide() {
        panel?.orderOut(nil)
    }
}

public struct PinnedResultsPanelView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    let isCompact: Bool
    let onToggleCompact: () -> Void
    let onUnpin: () -> Void
    let onOpenSettings: () -> Void

    @State private var selectedTab: GlossaFeedTab = .notes
    @State private var didCopyLatest = false

    public var body: some View {
        Group {
            if isCompact {
                compactBar
            } else {
                expandedCard
            }
        }
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 18, y: 6)
    }

    private var compactBar: some View {
        ZStack {
            WindowDragArea()

            HStack(spacing: 9) {
                GlossaBrandMark(size: 20)
                    .allowsHitTesting(false)

                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6.5, height: 6.5)
                    .allowsHitTesting(false)

                if let latest = coordinator.recentUtterances.first {
                    Text(latest.finalText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .allowsHitTesting(false)
                } else {
                    Text(statusLine)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 4)

                if coordinator.todayStats.expressionCount > 0 {
                    Text("\(coordinator.todayStats.expressionCount)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .allowsHitTesting(false)
                }

                GlossaIconButton(systemName: "chevron.down", helpText: "Expand floating panel") {
                    onToggleCompact()
                }

                GlossaIconButton(systemName: "pin.slash", helpText: "Unpin & close") {
                    onUnpin()
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(width: 348, height: 50)
    }

    private var expandedCard: some View {
        VStack(spacing: 0) {
            // Draggable header bar (drag anywhere on empty header / title to move)
            ZStack {
                WindowDragArea()

                HStack(spacing: 8) {
                    GlossaBrandMark(size: 22)
                        .allowsHitTesting(false)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text("Glossa")
                                .font(.system(size: 13, weight: .semibold))
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(statusLine)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .allowsHitTesting(false)

                    Spacer()

                    HStack(spacing: 2) {
                        if coordinator.isRecording {
                            GlossaIconButton(systemName: "stop.circle.fill", helpText: "Cancel recording", tint: .red) {
                                coordinator.cancelActiveRecording()
                            }
                        }

                        GlossaIconButton(
                            systemName: coordinator.configuration.defaultMode == .coding
                                ? "chevron.left.forwardslash.chevron.right"
                                : "pencil.and.outline",
                            helpText: coordinator.configuration.defaultMode == .coding
                                ? "Coding Mode (click to switch to Writing Mode)"
                                : "Writing Mode (click to switch to Coding Mode)"
                        ) {
                            coordinator.toggleInputMode()
                        }

                        GlossaIconButton(systemName: "chevron.up", helpText: "Collapse to compact top bar") {
                            onToggleCompact()
                        }

                        GlossaIconButton(systemName: "gearshape", helpText: "Settings") {
                            onOpenSettings()
                        }

                        GlossaIconButton(systemName: "pin.fill", helpText: "Unpin floating panel", isActive: true) {
                            onUnpin()
                        }
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
            }
            .frame(height: 48)

            // Latest transcription spotlight
            if let latest = coordinator.recentUtterances.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("Latest")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("· \(latest.latencyMs)ms")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary.opacity(0.75))
                        Spacer()
                        Button {
                            coordinator.copyToClipboard(latest.finalText)
                            didCopyLatest = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 1_100_000_000)
                                didCopyLatest = false
                            }
                        } label: {
                            Image(systemName: didCopyLatest ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5))
                                .foregroundStyle(didCopyLatest ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy latest output")
                    }

                    Text(latest.finalText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.78))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(GlossaTheme.hairline, lineWidth: 0.6)
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            GlossaPillTabBar(
                selection: $selectedTab,
                notesCount: coordinator.todayExpressions.count,
                historyCount: coordinator.recentUtterances.count,
                masteredCount: coordinator.todayStats.masteredCount
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    switch selectedTab {
                    case .notes:
                        if coordinator.todayExpressions.isEmpty {
                            pinnedEmptyState(
                                icon: "bookmark",
                                message: "Speak with \(coordinator.configuration.activeTriggerDisplayName) — expressions appear here live."
                            )
                        } else {
                            ForEach(coordinator.todayExpressions) { item in
                                EditorialExpressionCard(
                                    item: item,
                                    onCopy: { coordinator.copyToClipboard($0) },
                                    onToggleMastered: { coordinator.toggleExpressionMastered($0) }
                                )
                            }
                        }
                    case .history:
                        if coordinator.recentUtterances.isEmpty {
                            pinnedEmptyState(
                                icon: "clock",
                                message: "No voice history yet."
                            )
                        } else {
                            ForEach(coordinator.recentUtterances) { item in
                                EditorialUtteranceCard(
                                    item: item,
                                    onCopy: { coordinator.copyToClipboard($0) }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(width: 364, height: 404)
    }

    private var statusLine: String {
        let modeName = coordinator.configuration.defaultMode == .coding ? "Coding" : "Writing"
        return "\(coordinator.statusSummary) · \(modeName)"
    }

    private func pinnedEmptyState(icon: String, message: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var statusDotColor: Color {
        if coordinator.isRecording { return .red }
        if coordinator.isProcessing { return .blue }
        if !coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey { return .orange }
        return .green
    }
}
