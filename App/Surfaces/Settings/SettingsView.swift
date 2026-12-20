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
        .frame(width: 540, height: 430)
    }
}

private struct GeneralSettingsTab: View {
    @ObservedObject var coordinator: GlossaCoordinator

    var body: some View {
        Form {
            Section("Global Voice Hotkey") {
                Picker("Trigger Key", selection: $coordinator.configuration.triggerKey) {
                    ForEach(HotkeyTriggerKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }
                Text("Hold ≥ 0.5s to talk & release to inject; double-tap quickly to lock hands-free recording; press Esc to cancel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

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

                HStack {
                    Text("Corner note duration")
                    Slider(value: $coordinator.configuration.toastDurationSeconds, in: 2.0...8.0, step: 0.5)
                    Text("\(coordinator.configuration.toastDurationSeconds, specifier: "%.1f")s")
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct GeminiSettingsTab: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var apiKeyDraft: String = ""
    @State private var saveFeedback: String?

    var body: some View {
        Form {
            Section("Authentication (Stored in macOS Keychain)") {
                HStack {
                    SecureField("AIza...", text: $apiKeyDraft)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        if let error = coordinator.saveAPIKey(apiKeyDraft) {
                            saveFeedback = error
                        } else {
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
                        .foregroundStyle(.secondary)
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
                    Picker("Fetched Models", selection: $coordinator.configuration.modelID) {
                        ForEach(coordinator.availableModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                }

                Picker("Thinking Budget", selection: $coordinator.configuration.thinkingLevel) {
                    ForEach(ThinkingLevel.allCases) { level in
                        Text(level.displayName).tag(level)
                    }
                }

                HStack {
                    Button("Test Connection & Fetch Models") {
                        if !apiKeyDraft.isEmpty {
                            _ = coordinator.saveAPIKey(apiKeyDraft)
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
