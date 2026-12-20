import AppKit
import GlossaCore
import SwiftUI

/// Lightweight, Nowdex-inspired menu bar glance popover:
/// - Header: `Glossa ↗` (opens full native Main Window) + 3 circular quick-action icons
/// - Main card: latest dictation & its 1–3 corrections (or setup/retry banner when needed)
/// - Bottom summary rows: `Today` and `Last 7 days` (tap to jump straight into the Main Window)
public struct MenuBarContentView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var copiedID: String?

    private var shortTodayLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: Date())
    }

    public var body: some View {
        VStack(spacing: 10) {
            headerBar

            if !coordinator.permissionStatus.allGranted
                || !coordinator.hasAPIKey
                || coordinator.keychainErrorMessage != nil
                || coordinator.storageErrorMessage != nil {
                setupCard
            }

            if let failed = coordinator.lastFailedRecording {
                failedRecordingCard(failed)
            }

            latestSpotlightCard

            // Writing quick-actions (Phase 2 Spotlight tools)
            HStack(spacing: 8) {
                writingQuickButton(
                    icon: "wand.and.stars",
                    title: "Polish",
                    shortcut: coordinator.configuration.writingDiffShortcut.displayName
                ) {
                    coordinator.triggerWritingDiff()
                }

                writingQuickButton(
                    icon: "character.bubble",
                    title: "Ask English",
                    shortcut: coordinator.configuration.inlineAskShortcut.displayName
                ) {
                    coordinator.triggerInlineAsk()
                }
            }

            // Summary rows matching Nowdex's Today / Last 7 days cards
            VStack(spacing: 8) {
                summaryRowCard(
                    title: "Today",
                    subtitle: shortTodayLabel,
                    trailingPrimary: "\(coordinator.todayStats.utteranceCount) entries",
                    trailingSecondary: "\(coordinator.todayStats.expressionCount) notes"
                ) {
                    coordinator.openMainWindow(section: .today)
                }

                summaryRowCard(
                    title: "Last 7 days",
                    subtitle: nil,
                    trailingPrimary: "\(coordinator.sevenDayStats.expressionCount) notes",
                    trailingSecondary: "\(coordinator.sevenDayStats.masteredCount) mastered"
                ) {
                    coordinator.openMainWindow(section: .expressions)
                }
            }
        }
        .padding(14)
        .frame(width: 344)
        .onAppear {
            coordinator.refreshPermissionsAndHotkey()
            coordinator.refreshAllData()
        }
    }

    // MARK: - Top Bar

    private var headerBar: some View {
        HStack(spacing: 8) {
            Button {
                coordinator.openMainWindow()
            } label: {
                HStack(spacing: 6) {
                    Text("Glossa")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Glossa main window")

            Spacer()

            HStack(spacing: 6) {
                if coordinator.isRecording {
                    circularActionButton(
                        systemName: "stop.fill",
                        tint: .red,
                        helpText: "Cancel active recording"
                    ) {
                        coordinator.cancelActiveRecording()
                    }
                }

                circularActionButton(
                    systemName: coordinator.configuration.defaultMode == .coding
                        ? "chevron.left.forwardslash.chevron.right"
                        : "pencil.and.outline",
                    helpText: coordinator.configuration.defaultMode == .coding
                        ? "Coding Mode (click to switch to Writing)"
                        : "Writing Mode (click to switch to Coding)"
                ) {
                    coordinator.toggleInputMode()
                }

                circularActionButton(
                    systemName: "gearshape",
                    helpText: "Open Settings"
                ) {
                    coordinator.openMainWindow(section: .settings)
                }

                circularActionButton(
                    systemName: "power",
                    helpText: "Quit Glossa"
                ) {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private func circularActionButton(
        systemName: String,
        tint: Color = .primary,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.88))
                        .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    // MARK: - Main Spotlight Card (Latest Dictation + Its Notes)

    private var latestSpotlightCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                GlossaBrandMark(size: 20)
                Text(coordinator.statusSummary)
                    .font(.system(size: 13.5, weight: .semibold))
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6.5, height: 6.5)
                Spacer()
                Text(coordinator.configuration.activeTriggerDisplayName)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }

            if let latest = coordinator.recentUtterances.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if let appName = latest.sourceAppName, !appName.isEmpty {
                            Text(appName)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        Text(GlossaTimeFormatter.compactRelative(from: latest.createdAt))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Button {
                            copyWithFeedback(id: latest.id, text: latest.finalText)
                        } label: {
                            Image(systemName: copiedID == latest.id ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5))
                                .foregroundStyle(copiedID == latest.id ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy latest output")
                    }

                    Text(latest.finalText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !coordinator.latestUtteranceExpressions.isEmpty {
                    Divider()
                        .opacity(0.45)

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(coordinator.latestUtteranceExpressions.prefix(3)) { item in
                            latestCorrectionRow(item)
                        }
                    }
                }
            } else {
                Text("Use \(coordinator.configuration.activeTriggerDisplayName) anywhere to speak English (Chinese gaps welcome). Your latest result & notes will appear right here.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.86))
                .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
    }

    private func latestCorrectionRow(_ item: ExpressionRecord) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 5) {
                Text(item.original)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .strikethrough(true, color: .secondary.opacity(0.5))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    copyWithFeedback(id: item.id, text: item.improved)
                } label: {
                    Image(systemName: copiedID == item.id ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10))
                        .foregroundStyle(copiedID == item.id ? .green : .secondary)
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.toggleExpressionMastered(item)
                } label: {
                    Image(systemName: item.status == .mastered ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(item.status == .mastered ? .green : .secondary)
                }
                .buttonStyle(.plain)
            }

            Text(item.improved)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(item.status == .mastered ? .secondary : .primary)
                .lineLimit(2)

            if !item.note.isEmpty {
                HStack(alignment: .center, spacing: 6) {
                    GlossaCategoryBadge(type: item.type, dimmed: item.status == .mastered)
                    Text(item.note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Writing Quick Buttons

    private func writingQuickButton(
        icon: String,
        title: String,
        shortcut: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 2)
                Text(shortcut)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.84))
                    .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Summary Rows

    private func summaryRowCard(
        title: String,
        subtitle: String?,
        trailingPrimary: String,
        trailingSecondary: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(trailingPrimary)
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Text("· \(trailingSecondary)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.84))
                    .shadow(color: Color.black.opacity(0.04), radius: 2.5, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Setup & Failed Cards

    private var setupCard: some View {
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
                    Label("Accessibility needed", systemImage: "hand.raised.fill")
                        .font(.system(size: 11.5))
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
                    Label("Microphone needed", systemImage: "mic.slash.fill")
                        .font(.system(size: 11.5))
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
                    Label("Add Gemini API key", systemImage: "key.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.blue)
                    Spacer()
                    Button("Settings") {
                        coordinator.openMainWindow(section: .settings)
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
    }

    private func failedRecordingCard(_ failed: FailedRecording) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Last recording failed")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(failed.lastErrorMessage)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Retry") {
                coordinator.retryLastFailedRecording()
            }
            .controlSize(.small)
            .disabled(coordinator.isProcessing)

            Button {
                coordinator.dismissFailedRecording()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
            }
            .buttonStyle(.borderless)
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
    }

    private func copyWithFeedback(id: String, text: String) {
        coordinator.copyToClipboard(text)
        copiedID = id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            if copiedID == id { copiedID = nil }
        }
    }

    private var statusDotColor: Color {
        if coordinator.isRecording { return .red }
        if coordinator.isProcessing { return .blue }
        if !coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey { return .orange }
        return .green
    }
}
