import AppKit
import GlossaCore
import SwiftUI

public struct MenuBarContentView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @Environment(\.openSettings) private var openSettings
    @State private var selectedTab: GlossaFeedTab = .notes

    public var body: some View {
        VStack(spacing: 0) {
            headerSection

            if !coordinator.permissionStatus.allGranted
                || !coordinator.hasAPIKey
                || coordinator.keychainErrorMessage != nil
                || coordinator.storageErrorMessage != nil {
                setupBanner
            }

            if let failed = coordinator.lastFailedRecording {
                failedRecordingBanner(failed)
            }

            GlossaPillTabBar(
                selection: $selectedTab,
                notesCount: coordinator.todayExpressions.count,
                historyCount: coordinator.recentUtterances.count,
                masteredCount: coordinator.todayStats.masteredCount
            )
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 8)

            Group {
                switch selectedTab {
                case .notes:
                    expressionsList
                case .history:
                    utterancesList
                }
            }
            .frame(height: 310)

            Divider()
                .opacity(0.55)
            footerSection
        }
        .frame(width: 376)
        .onAppear {
            coordinator.registerOpenSettingsHandler {
                openSettings()
            }
            coordinator.refreshPermissionsAndHotkey()
            coordinator.refreshAllData()
        }
    }

    private var headerSection: some View {
        HStack(spacing: 9) {
            GlossaBrandMark(size: 24)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Glossa")
                        .font(.system(size: 13.5, weight: .semibold))
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6.5, height: 6.5)
                }
                Text("\(coordinator.statusSummary) · \(coordinator.configuration.defaultMode == .coding ? "Coding" : "Writing")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 2) {
                if coordinator.isRecording {
                    GlossaIconButton(
                        systemName: "stop.circle.fill",
                        helpText: "Cancel active recording",
                        tint: .red
                    ) {
                        coordinator.cancelActiveRecording()
                    }
                }

                GlossaIconButton(
                    systemName: coordinator.isPinnedPanelVisible ? "pin.fill" : "pin",
                    helpText: coordinator.isPinnedPanelVisible
                        ? "Unpin floating top panel"
                        : "Pin floating panel to top of screen",
                    isActive: coordinator.isPinnedPanelVisible
                ) {
                    coordinator.togglePinnedPanel()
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

                GlossaIconButton(
                    systemName: "gearshape",
                    helpText: "Settings"
                ) {
                    NSApp.activate()
                    openSettings()
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
    }

    private var setupBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let storageError = coordinator.storageErrorMessage {
                Label(storageError, systemImage: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
            if let keychainError = coordinator.keychainErrorMessage {
                Label(keychainError, systemImage: "key.slash.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
            if !coordinator.permissionStatus.accessibilityGranted {
                HStack {
                    Label("Accessibility needed for global hotkey & paste", systemImage: "hand.raised.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Grant") {
                        coordinator.promptAccessibilityPermission()
                        coordinator.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
            }
            if !coordinator.permissionStatus.microphoneGranted {
                HStack {
                    Label("Microphone needed to record voice", systemImage: "mic.slash.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Allow") {
                        coordinator.requestMicrophonePermission()
                    }
                    .controlSize(.small)
                }
            }
            if !coordinator.hasAPIKey && coordinator.keychainErrorMessage == nil {
                HStack {
                    Label("Add your Gemini API key in Settings", systemImage: "key.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                    Spacer()
                    Button("Open") {
                        NSApp.activate()
                        openSettings()
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func failedRecordingBanner(_ failed: FailedRecording) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 14))
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text("Last recording failed (\(String(format: "%.1fs", Double(failed.audioDurationMs) / 1000.0)))")
                    .font(.system(size: 11.5, weight: .medium))
                Text(failed.lastErrorMessage)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    coordinator.retryLastFailedRecording()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .controlSize(.small)
                .disabled(coordinator.isProcessing)
                .help("Retry failed recording")

                Button {
                    coordinator.dismissFailedRecording()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.borderless)
                .help("Discard failed recording")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var expressionsList: some View {
        Group {
            if coordinator.todayExpressions.isEmpty {
                emptyState(
                    icon: "bookmark",
                    title: "No marginal notes yet today",
                    subtitle: "Use \(coordinator.configuration.activeTriggerDisplayName) to dictate in English (Chinese gaps welcome)."
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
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
                    .padding(.horizontal, 6)
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var utterancesList: some View {
        Group {
            if coordinator.recentUtterances.isEmpty {
                emptyState(
                    icon: "clock",
                    title: "No voice history yet",
                    subtitle: "Refined prompts and original speech appear here automatically."
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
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
                    .padding(.horizontal, 6)
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "keyboard")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Text(coordinator.configuration.activeTriggerDisplayName)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            }

            Spacer()

            GlossaIconButton(
                systemName: "power",
                helpText: "Quit Glossa"
            ) {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
    }

    private var statusDotColor: Color {
        if coordinator.isRecording { return .red }
        if coordinator.isProcessing { return .blue }
        if !coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey { return .orange }
        return .green
    }
}
