import AppKit
import GlossaCore
import SwiftUI

private enum MenuBarTab: String, CaseIterable, Identifiable {
    case expressions = "Today's Notes"
    case utterances = "History"

    var id: String { rawValue }
}

public struct MenuBarContentView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @Environment(\.openSettings) private var openSettings
    @State private var selectedTab: MenuBarTab = .expressions

    public var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()

            if !coordinator.permissionStatus.allGranted
                || !coordinator.hasAPIKey
                || coordinator.keychainErrorMessage != nil
                || coordinator.storageErrorMessage != nil {
                setupBanner
                Divider()
            }

            if let failed = coordinator.lastFailedRecording {
                failedRecordingBanner(failed)
                Divider()
            }

            statsStrip
            Divider()

            Picker("", selection: $selectedTab) {
                ForEach(MenuBarTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Group {
                switch selectedTab {
                case .expressions:
                    expressionsList
                case .utterances:
                    utterancesList
                }
            }
            .frame(height: 270)

            Divider()
            footerSection
        }
        .frame(width: 368)
        .onAppear {
            coordinator.refreshPermissionsAndHotkey()
            coordinator.refreshAllData()
        }
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: coordinator.menuBarSymbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Glossa")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(coordinator.configuration.defaultMode == .coding ? "Coding" : "Writing")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Text(coordinator.statusSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if coordinator.isRecording {
                Button("Cancel") {
                    coordinator.cancelActiveRecording()
                }
                .controlSize(.small)
                .tint(.red)
            }

            Button {
                NSApp.activate()
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
            }
            .buttonStyle(.borderless)
            .help("Open Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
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
                    Label("Accessibility permission required for global hotkey & paste", systemImage: "hand.raised.fill")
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
                    Label("Microphone permission required to record voice", systemImage: "mic.slash.fill")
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
                    Label("Configure your Gemini API key to start", systemImage: "key.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                    Spacer()
                    Button("Settings") {
                        NSApp.activate()
                        openSettings()
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.06))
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
                .help("Discard failed recording")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08))
    }

    private var statsStrip: some View {
        HStack(spacing: 0) {
            statCell(title: "Today Speaks", value: "\(coordinator.todayStats.utteranceCount)")
            Divider().frame(height: 24)
            statCell(title: "Expressions", value: "\(coordinator.todayStats.expressionCount)")
            Divider().frame(height: 24)
            statCell(title: "Mastered", value: "\(coordinator.todayStats.masteredCount)")
        }
        .padding(.vertical, 8)
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var expressionsList: some View {
        Group {
            if coordinator.todayExpressions.isEmpty {
                emptyState(
                    icon: "text.quote",
                    title: "No expression notes today",
                    subtitle: "Use \(coordinator.configuration.activeTriggerDisplayName) to speak English (Chinese gaps welcome)."
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(coordinator.todayExpressions) { item in
                            expressionRow(item)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
    }

    private func expressionRow(_ item: ExpressionRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.original)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .strikethrough()
                    .lineLimit(1)

                Image(systemName: "arrow.right")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)

                Text(item.improved)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(item.status == .mastered ? .secondary : .primary)
                    .lineLimit(2)

                Spacer()

                if item.occurrenceCount > 1 {
                    Text("×\(item.occurrenceCount)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.orange)
                }
            }

            HStack(spacing: 6) {
                Text(item.type.displayBadge)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                if !item.note.isEmpty {
                    Text(item.note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    coordinator.copyToClipboard(item.improved)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.borderless)
                .help("Copy expression")

                Button {
                    coordinator.toggleExpressionMastered(item)
                } label: {
                    Image(systemName: item.status == .mastered ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(item.status == .mastered ? .green : .secondary)
                }
                .buttonStyle(.borderless)
                .help(item.status == .mastered ? "Mark as new" : "Mark as mastered")
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }

    private var utterancesList: some View {
        Group {
            if coordinator.recentUtterances.isEmpty {
                emptyState(
                    icon: "waveform",
                    title: "No recordings yet",
                    subtitle: "Your refined prompts and original mixed speech will appear here."
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(coordinator.recentUtterances) { item in
                            utteranceRow(item)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
    }

    private func utteranceRow(_ item: UtteranceRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.sourceAppName ?? "Unknown App")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(item.createdAt, style: .time)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text("· \(item.latencyMs)ms")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    coordinator.copyToClipboard(item.finalText)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.borderless)
                .help("Copy refined text")
            }

            Text(item.finalText)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineLimit(3)

            if !item.rawTranscript.isEmpty && item.rawTranscript != item.finalText {
                Text(item.rawTranscript)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 6) {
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
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerSection: some View {
        HStack {
            Text(
                coordinator.configuration.triggerKey == .custom
                    ? "Toggle: \(coordinator.configuration.activeTriggerDisplayName)"
                    : "Hold / Double-tap \(coordinator.configuration.activeTriggerDisplayName)"
            )
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var statusColor: Color {
        if coordinator.isRecording { return .red }
        if coordinator.isProcessing { return .blue }
        if !coordinator.permissionStatus.allGranted { return .orange }
        return .primary
    }
}
