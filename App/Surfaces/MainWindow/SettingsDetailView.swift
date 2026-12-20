import AppKit
import CoreGraphics
import GlossaCore
import SwiftUI

/// Full-size Settings view embedded directly in the Main Window's detail pane.
public struct SettingsDetailView: View {
    @ObservedObject var coordinator: GlossaCoordinator

    @State private var apiKeyDraft: String = ""
    @State private var saveFeedback: String?
    @State private var saveFeedbackIsError: Bool = false
    @State private var isCapturingShortcut = false
    @State private var localKeyMonitor: Any?

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PREFERENCES")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Text("Settings")
                        .font(.system(size: 26, weight: .bold))
                }

                // 1. Global Voice Hotkey
                settingsCard(title: "Global Voice Hotkey", subtitle: "Trigger dictation from any editor or terminal.") {
                    HStack {
                        Text("Trigger Key")
                        Spacer()
                        Picker("", selection: $coordinator.configuration.triggerKey) {
                            ForEach(HotkeyTriggerKey.allCases) { key in
                                Text(key.displayName).tag(key)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 210)
                    }

                    if coordinator.configuration.triggerKey == .custom {
                        Divider().opacity(0.45)
                        HStack {
                            Text("Custom Combination")
                            Spacer()
                            Text(coordinator.configuration.customShortcut.displayName)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))

                            Button(isCapturingShortcut ? "Press Shortcut..." : "Record") {
                                if isCapturingShortcut {
                                    stopCapturingShortcut()
                                } else {
                                    startCapturingShortcut()
                                }
                            }
                        }
                        Text("Custom shortcuts toggle recording on/off with one press (include at least one modifier like ⌃, ⌥, or ⌘; Esc cancels).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Hold ≥ 0.5s to talk & release to inject; double-tap quickly to lock hands-free recording; press Esc to cancel.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Divider().opacity(0.45)

                    HStack {
                        Label(
                            coordinator.isHotkeyActive ? "Global Hotkey Listener Active" : "Listener Inactive (Check Accessibility)",
                            systemImage: coordinator.isHotkeyActive ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(coordinator.isHotkeyActive ? .green : .orange)
                        .font(.system(size: 12.5))
                        Spacer()
                        Button("Restart Listener") {
                            coordinator.restartHotkeyListener()
                        }
                        .controlSize(.small)
                    }
                }

                // 2. Gemini API
                settingsCard(title: "Gemini API", subtitle: "Audio goes straight to Gemini native multimodal generateContent. API Key is stored in macOS Keychain.") {
                    HStack(spacing: 8) {
                        Text("API Key")
                            .frame(width: 96, alignment: .leading)
                        SecureField("AIza...", text: $apiKeyDraft)
                            .textFieldStyle(.roundedBorder)
                        Button("Save") {
                            if let error = coordinator.saveAPIKey(apiKeyDraft) {
                                saveFeedback = error
                                saveFeedbackIsError = true
                            } else {
                                saveFeedbackIsError = false
                                saveFeedback = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? "API Key cleared."
                                    : "Saved securely to Keychain."
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if let saveFeedback {
                        Text(saveFeedback)
                            .font(.caption)
                            .foregroundStyle(saveFeedbackIsError ? .red : .secondary)
                    }

                    Divider().opacity(0.45)

                    HStack(spacing: 8) {
                        Text("Base URL")
                            .frame(width: 96, alignment: .leading)
                        TextField("https://generativelanguage.googleapis.com", text: $coordinator.configuration.baseURL)
                            .textFieldStyle(.roundedBorder)
                        Button("Reset") {
                            coordinator.configuration.baseURL = GlossaConfiguration.defaultBaseURL
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Model ID")
                            .frame(width: 96, alignment: .leading)
                        TextField("gemini-3.8-flash", text: $coordinator.configuration.modelID)
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack(spacing: 6) {
                        Text("Presets")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 96, alignment: .leading)
                        ForEach(GeminiModelPreset.recommended) { preset in
                            Button(preset.id) {
                                coordinator.configuration.modelID = preset.id
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                        }
                    }

                    if !coordinator.availableModels.isEmpty {
                        HStack {
                            Text("Fetched Models")
                                .frame(width: 96, alignment: .leading)
                            Menu("Choose (\(coordinator.availableModels.count))") {
                                ForEach(coordinator.availableModels, id: \.self) { model in
                                    Button(model) {
                                        coordinator.configuration.modelID = model
                                    }
                                }
                            }
                            Spacer()
                        }
                    }

                    HStack {
                        Text("Thinking Level")
                            .frame(width: 96, alignment: .leading)
                        Picker("", selection: $coordinator.configuration.thinkingLevel) {
                            ForEach(ThinkingLevel.allCases) { level in
                                Text(level.displayName).tag(level)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 240)
                        Spacer()
                    }

                    Divider().opacity(0.45)

                    HStack {
                        Button("Test Connection & Fetch Models") {
                            if !apiKeyDraft.isEmpty {
                                if let saveError = coordinator.saveAPIKey(apiKeyDraft) {
                                    saveFeedback = saveError
                                    saveFeedbackIsError = true
                                    return
                                }
                                saveFeedback = "Saved securely to Keychain."
                                saveFeedbackIsError = false
                            }
                            coordinator.testConnectionAndFetchModels()
                        }
                        .disabled(coordinator.connectionTestStatus == .testing)

                        Spacer()

                        switch coordinator.connectionTestStatus {
                        case .idle:
                            EmptyView()
                        case .testing:
                            ProgressView().controlSize(.small)
                        case .success(let count):
                            Label("Connected (\(count) models)", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.caption)
                        case .failure(let message):
                            Label(message, systemImage: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                                .font(.caption)
                                .lineLimit(2)
                        }
                    }
                }

                // 3. Behavior
                settingsCard(title: "Behavior", subtitle: "Tune voice refinement and corner note timing.") {
                    HStack {
                        Text("Default Input Mode")
                        Spacer()
                        Picker("", selection: $coordinator.configuration.defaultMode) {
                            Text("Vibe Coding (Technical Prompts)").tag(InputMode.coding)
                            Text("English Writing (Substack / Essays)").tag(InputMode.writing)
                        }
                        .labelsHidden()
                        .frame(width: 240)
                    }

                    Divider().opacity(0.45)

                    Toggle("Duck system output volume while recording", isOn: $coordinator.configuration.duckMediaWhileRecording)

                    Divider().opacity(0.45)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Corner note duration")
                            Slider(value: $coordinator.configuration.toastDurationSeconds, in: 2.0...12.0, step: 0.5)
                            Text("\(coordinator.configuration.toastDurationSeconds, specifier: "%.1f")s")
                                .font(.system(.body, design: .monospaced))
                                .frame(width: 44, alignment: .trailing)
                        }
                        Text("Hover over the top-right corner card anytime to pause auto-dismiss, or click ↗ to open Glossa.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // 4. Permissions & Local Data
                settingsCard(title: "Permissions & Local Data", subtitle: "All recordings and notes stay locally on your Mac.") {
                    HStack {
                        Label(
                            "Microphone",
                            systemImage: coordinator.permissionStatus.microphoneGranted ? "checkmark.circle.fill" : "xmark.circle.fill"
                        )
                        .foregroundStyle(coordinator.permissionStatus.microphoneGranted ? .green : .orange)
                        Spacer()
                        Button("Request") {
                            coordinator.requestMicrophonePermission()
                        }
                        .controlSize(.small)
                        Button("System Settings") {
                            coordinator.openMicrophoneSettings()
                        }
                        .controlSize(.small)
                    }

                    Divider().opacity(0.45)

                    HStack {
                        Label(
                            "Accessibility (Global Hotkey & Paste)",
                            systemImage: coordinator.permissionStatus.accessibilityGranted ? "checkmark.circle.fill" : "xmark.circle.fill"
                        )
                        .foregroundStyle(coordinator.permissionStatus.accessibilityGranted ? .green : .orange)
                        Spacer()
                        Button("Prompt") {
                            coordinator.promptAccessibilityPermission()
                        }
                        .controlSize(.small)
                        Button("System Settings") {
                            coordinator.openAccessibilitySettings()
                        }
                        .controlSize(.small)
                    }

                    Divider().opacity(0.45)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SQLite Database")
                                .font(.system(size: 13))
                            Text(coordinator.databasePath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("Reveal in Finder") {
                            coordinator.revealDatabaseInFinder()
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollIndicators(.automatic)
        .onAppear {
            apiKeyDraft = coordinator.readAPIKeyForSettings()
            coordinator.refreshPermissionsAndHotkey()
        }
        .onDisappear {
            stopCapturingShortcut()
        }
    }

    private func settingsCard<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 11) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: Color.black.opacity(0.03), radius: 3, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
        }
    }

    // MARK: - Shortcut Capture

    private func startCapturingShortcut() {
        stopCapturingShortcut()
        isCapturingShortcut = true
        coordinator.setHotkeySuppressedForShortcutCapture(true)

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopCapturingShortcut()
                return nil
            }
            let cgFlags = Self.cgModifierFlags(from: event.modifierFlags)
            guard !cgFlags.isEmpty else {
                NSSound.beep()
                return nil
            }
            let label = Self.formatShortcut(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers, flags: cgFlags)
            coordinator.configuration.customShortcut = CustomKeyShortcut(
                keyCode: event.keyCode,
                modifierMaskRawValue: cgFlags.rawValue,
                displayName: label
            )
            stopCapturingShortcut()
            return nil
        }
    }

    private func stopCapturingShortcut() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if isCapturingShortcut {
            isCapturingShortcut = false
            coordinator.setHotkeySuppressedForShortcutCapture(false)
        }
    }

    private static func cgModifierFlags(from nsFlags: NSEvent.ModifierFlags) -> CGEventFlags {
        var result: CGEventFlags = []
        if nsFlags.contains(.control) { result.insert(.maskControl) }
        if nsFlags.contains(.option) { result.insert(.maskAlternate) }
        if nsFlags.contains(.shift) { result.insert(.maskShift) }
        if nsFlags.contains(.command) { result.insert(.maskCommand) }
        return result
    }

    private static func formatShortcut(keyCode: UInt16, characters: String?, flags: CGEventFlags) -> String {
        var out = ""
        if flags.contains(.maskControl) { out += "⌃" }
        if flags.contains(.maskAlternate) { out += "⌥" }
        if flags.contains(.maskShift) { out += "⇧" }
        if flags.contains(.maskCommand) { out += "⌘" }

        switch keyCode {
        case 49: out += "Space"
        case 36: out += "Return"
        case 48: out += "Tab"
        default:
            let char = (characters ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            out += char.isEmpty ? "Key\(keyCode)" : char
        }
        return out
    }
}
