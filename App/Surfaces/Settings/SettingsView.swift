import AppKit
import CoreGraphics
import GlossaCore
import SwiftUI

public struct SettingsView: View {
    @ObservedObject var coordinator: GlossaCoordinator

    public var body: some View {
        TabView {
            GeneralSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("General", systemImage: "slider.horizontal.3")
                }

            GeminiSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("Gemini API", systemImage: "sparkles")
                }

            GlossarySettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("Glossary", systemImage: "text.book.closed")
                }

            PermissionsSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("Permissions", systemImage: "lock.shield")
                }
        }
        .frame(width: 560, height: 450)
    }
}

private struct GeneralSettingsTab: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var isCapturingShortcut = false
    @State private var localKeyMonitor: Any?

    var body: some View {
        Form {
            Section("Global Voice Hotkey") {
                Picker("Trigger Key", selection: $coordinator.configuration.triggerKey) {
                    ForEach(HotkeyTriggerKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }

                if coordinator.configuration.triggerKey == .custom {
                    HStack {
                        Text("Custom Combination")
                        Spacer()
                        Text(coordinator.configuration.customShortcut.displayName)
                            .font(.system(.body, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))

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

                HStack {
                    Label(
                        coordinator.isHotkeyActive ? "Global Hotkey Listener Active" : "Listener Inactive (Check Accessibility)",
                        systemImage: coordinator.isHotkeyActive ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(coordinator.isHotkeyActive ? .green : .orange)
                    .font(.callout)
                    Spacer()
                    Button("Restart Listener") {
                        coordinator.restartHotkeyListener()
                    }
                }
            }

            Section("Behavior") {
                Picker("Default Input Mode", selection: $coordinator.configuration.defaultMode) {
                    Text("Vibe Coding (Technical Prompts)").tag(InputMode.coding)
                    Text("English Writing (Substack / Essays)").tag(InputMode.writing)
                }

                Toggle("Duck system output volume while recording", isOn: $coordinator.configuration.duckMediaWhileRecording)

                Toggle("Pin floating review panel on top of screen", isOn: $coordinator.configuration.isPinnedPanelVisible)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Corner note duration")
                        Slider(value: $coordinator.configuration.toastDurationSeconds, in: 2.0...12.0, step: 0.5)
                        Text("\(coordinator.configuration.toastDurationSeconds, specifier: "%.1f")s")
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                    Text("Hover over the corner card anytime to pause auto-dismiss, or click its pin icon to keep the floating panel open.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear {
            stopCapturingShortcut()
        }
    }

    private func startCapturingShortcut() {
        stopCapturingShortcut()
        isCapturingShortcut = true
        coordinator.setHotkeySuppressedForShortcutCapture(true)

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels recording shortcut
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

private struct GeminiSettingsTab: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var apiKeyDraft: String = ""
    @State private var saveFeedback: String?
    @State private var saveFeedbackIsError: Bool = false

    var body: some View {
        Form {
            Section("Authentication (Stored in macOS Keychain)") {
                HStack {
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
            }

            Section("Endpoint & Model") {
                HStack {
                    TextField("Base URL", text: $coordinator.configuration.baseURL)
                        .textFieldStyle(.roundedBorder)
                    Button("Reset") {
                        coordinator.configuration.baseURL = GlossaConfiguration.defaultBaseURL
                    }
                }

                TextField("Model ID", text: $coordinator.configuration.modelID)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 6) {
                    Text("Presets:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                        Spacer()
                        Menu("Choose (\(coordinator.availableModels.count))") {
                            ForEach(coordinator.availableModels, id: \.self) { model in
                                Button(model) {
                                    coordinator.configuration.modelID = model
                                }
                            }
                        }
                    }
                }

                Picker("Thinking Level", selection: $coordinator.configuration.thinkingLevel) {
                    ForEach(ThinkingLevel.allCases) { level in
                        Text(level.displayName).tag(level)
                    }
                }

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
        }
        .formStyle(.grouped)
        .onAppear {
            apiKeyDraft = coordinator.readAPIKeyForSettings()
        }
    }
}

private struct GlossarySettingsTab: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var newTerm: String = ""
    @State private var newHint: String = ""

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField("Term (e.g. Sanity, pnpm, Drizzle)", text: $newTerm)
                    .textFieldStyle(.roundedBorder)
                TextField("Optional hint", text: $newHint)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    coordinator.addGlossaryTerm(term: newTerm, hint: newHint)
                    newTerm = ""
                    newHint = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            List {
                ForEach(coordinator.glossaryTerms) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.term)
                                .font(.system(size: 13, weight: .medium))
                            if !item.hint.isEmpty {
                                Text(item.hint)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(role: .destructive) {
                            coordinator.deleteGlossaryTerm(item)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

private struct PermissionsSettingsTab: View {
    @ObservedObject var coordinator: GlossaCoordinator

    var body: some View {
        Form {
            Section("macOS Permissions") {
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
                    Button("System Settings") {
                        coordinator.openMicrophoneSettings()
                    }
                }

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
                    Button("System Settings") {
                        coordinator.openAccessibilitySettings()
                    }
                }

                Button("Refresh Permission Status") {
                    coordinator.refreshPermissionsAndHotkey()
                }
            }

            Section("Local Data") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SQLite Database")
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
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            coordinator.refreshPermissionsAndHotkey()
        }
    }
}
