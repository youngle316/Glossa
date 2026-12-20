import AppKit
import GlossaCore
import SwiftUI

/// Always-on-top, non-activating, draggable & resizable native macOS floating review panel.
/// Uses native WindowServer chrome (`.titled` + `.fullSizeContentView` + `NSVisualEffectView(.popover)`)
/// so corners, shadows, and translucency match first-party macOS windows seamlessly.
@MainActor
public final class PinnedResultsPanelController {
    private var panel: NonActivatingPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var isCompact: Bool = false
    private var hasPositionedOnce: Bool = false
    private var expandedSize: NSSize = NSSize(width: 360, height: 420)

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
                contentRect: NSRect(origin: .zero, size: expandedSize),
                ignoresMouseEvents: false,
                useNativeChrome: true,
                resizable: true
            )
            newPanel.minSize = NSSize(width: 320, height: 240)
            newPanel.maxSize = NSSize(width: 480, height: 760)
            panel = newPanel
        }

        guard let panel else { return }
        let rootView = AnyView(
            PinnedResultsPanelView(
                coordinator: coordinator,
                isCompact: isCompact,
                onToggleCompact: { [weak self, weak coordinator] in
                    guard let self, let coordinator else { return }
                    if !self.isCompact, let currentFrame = self.panel?.frame {
                        self.expandedSize = currentFrame.size
                    }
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
            hostingView = panel.installNativeMaterialContent(rootView)
        }

        let targetSize: NSSize
        if isCompact {
            panel.minSize = NSSize(width: 300, height: 46)
            panel.maxSize = NSSize(width: 480, height: 46)
            targetSize = NSSize(width: max(336, expandedSize.width), height: 46)
        } else {
            panel.minSize = NSSize(width: 320, height: 240)
            panel.maxSize = NSSize(width: 480, height: 760)
            targetSize = expandedSize
        }

        if !hasPositionedOnce {
            if let screen = NonActivatingPanel.activeScreen() {
                let visible = screen.visibleFrame
                let x = visible.maxX - targetSize.width - 18
                let y = visible.maxY - targetSize.height - 12
                panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: targetSize), display: true)
            }
            hasPositionedOnce = true
        } else {
            let current = panel.frame
            let newOrigin = NSPoint(
                x: current.maxX - targetSize.width,
                y: current.maxY - targetSize.height
            )
            panel.setFrame(NSRect(origin: newOrigin, size: targetSize), display: true, animate: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }

    public func hide() {
        if !isCompact, let frame = panel?.frame {
            expandedSize = frame.size
        }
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
                expandedPanel
            }
        }
    }

    private var compactBar: some View {
        ZStack {
            WindowDragArea()

            HStack(spacing: 9) {
                GlossaBrandMark(size: 19)
                    .allowsHitTesting(false)

                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6, height: 6)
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
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 4)

                if coordinator.todayStats.expressionCount > 0 {
                    Text("\(coordinator.todayStats.expressionCount)")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var expandedPanel: some View {
        VStack(spacing: 0) {
            // Draggable native header bar
            ZStack {
                WindowDragArea()

                HStack(spacing: 9) {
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
                                ? "Coding Mode (click to switch to Writing)"
                                : "Writing Mode (click to switch to Coding)"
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
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .frame(height: 48)

            Divider()
                .opacity(0.45)

            // Latest transcription quiet spotlight strip
            if let latest = coordinator.recentUtterances.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text("Latest")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("· \(latest.latencyMs)ms")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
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
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(0.03))

                Divider()
                    .opacity(0.45)
            }

            GlossaPillTabBar(
                selection: $selectedTab,
                notesCount: coordinator.todayExpressions.count,
                historyCount: coordinator.recentUtterances.count,
                masteredCount: coordinator.todayStats.masteredCount
            )
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    switch selectedTab {
                    case .notes:
                        if coordinator.todayExpressions.isEmpty {
                            pinnedEmptyState(
                                icon: "bookmark",
                                message: "Use \(coordinator.configuration.activeTriggerDisplayName) to speak English — notes update live here."
                            )
                        } else {
                            ForEach(Array(coordinator.todayExpressions.enumerated()), id: \.element.id) { idx, item in
                                EditorialExpressionCard(
                                    item: item,
                                    onCopy: { coordinator.copyToClipboard($0) },
                                    onToggleMastered: { coordinator.toggleExpressionMastered($0) }
                                )
                                if idx < coordinator.todayExpressions.count - 1 {
                                    Divider()
                                        .opacity(0.4)
                                        .padding(.horizontal, 10)
                                }
                            }
                        }
                    case .history:
                        if coordinator.recentUtterances.isEmpty {
                            pinnedEmptyState(
                                icon: "clock",
                                message: "No voice history yet."
                            )
                        } else {
                            ForEach(Array(coordinator.recentUtterances.enumerated()), id: \.element.id) { idx, item in
                                EditorialUtteranceCard(
                                    item: item,
                                    onCopy: { coordinator.copyToClipboard($0) }
                                )
                                if idx < coordinator.recentUtterances.count - 1 {
                                    Divider()
                                        .opacity(0.4)
                                        .padding(.horizontal, 10)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
    }

    private var statusDotColor: Color {
        if coordinator.isRecording { return .red }
        if coordinator.isProcessing { return .blue }
        if !coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey { return .orange }
        return .green
    }
}
