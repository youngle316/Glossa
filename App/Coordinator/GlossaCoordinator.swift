import AppKit
import ApplicationServices
import Foundation
import GlossaCore

public enum ConnectionTestStatus: Equatable {
    case idle
    case testing
    case success(modelCount: Int)
    case failure(String)
}

private final class LockedRuntimeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var baseURL: String
    private var apiKey: String?

    init(baseURL: String, apiKey: String?) {
        self.baseURL = baseURL
        self.apiKey = apiKey
    }

    func updateBaseURL(_ newBaseURL: String) {
        lock.lock()
        baseURL = newBaseURL
        lock.unlock()
    }

    func updateAPIKey(_ newAPIKey: String?) {
        lock.lock()
        apiKey = newAPIKey
        lock.unlock()
    }

    func currentBaseURL() -> String {
        lock.lock()
        defer { lock.unlock() }
        return baseURL
    }

    func currentAPIKey() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return apiKey
    }
}

@MainActor
public final class GlossaCoordinator: ObservableObject {
    @Published public var configuration: GlossaConfiguration {
        didSet {
            persistConfiguration()
            runtimeBox.updateBaseURL(configuration.baseURL)
            if oldValue.triggerKey != configuration.triggerKey
                || oldValue.customShortcut != configuration.customShortcut {
                if isRecording {
                    cancelActiveRecording()
                }
                hotkeyManager.updateTrigger(
                    key: configuration.triggerKey,
                    customShortcut: configuration.customShortcut
                )
            }
            if oldValue.isPinnedPanelVisible != configuration.isPinnedPanelVisible {
                if configuration.isPinnedPanelVisible {
                    showPinnedPanel()
                } else {
                    pinnedPanel.hide()
                }
            }
        }
    }

    @Published public private(set) var hasAPIKey: Bool = false
    @Published public private(set) var keychainErrorMessage: String?
    @Published public private(set) var permissionStatus: PermissionStatus = PermissionStatus(
        microphoneGranted: false,
        accessibilityGranted: false
    )
    @Published public private(set) var isHotkeyActive: Bool = false
    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isProcessing: Bool = false

    @Published public private(set) var todayStats = TodayStats(
        utteranceCount: 0,
        expressionCount: 0,
        masteredCount: 0
    )
    @Published public private(set) var todayExpressions: [ExpressionRecord] = []
    @Published public private(set) var recentUtterances: [UtteranceRecord] = []
    @Published public private(set) var glossaryTerms: [GlossaryTerm] = []
    @Published public private(set) var lastFailedRecording: FailedRecording?
    @Published public private(set) var availableModels: [String] = []
    @Published public private(set) var connectionTestStatus: ConnectionTestStatus = .idle
    @Published public private(set) var storageErrorMessage: String?

    public let databasePath: String

    private let appSupportDirectory: URL
    private let recordingsDirectory: URL
    private let failedRecordingURL: URL
    private let configDefaultsKey = "glossa.configuration.v1"

    private let runtimeBox: LockedRuntimeBox
    private let keychainStore: KeychainStore
    private let permissionManager: PermissionManager
    private let frontmostAppReader: FrontmostAppReader
    private let pasteInjector: LosslessPasteInjector
    private let mediaDucking: MediaDuckingController
    private let hotkeyManager: HotkeyManager
    private let audioRecorder: AudioRecorder
    private let recordingHUD: RecordingHUDController
    private let correctionToast: CorrectionToastController
    private let pinnedPanel: PinnedResultsPanelController
    private var openSettingsHandler: (@MainActor () -> Void)?

    private var repository: SQLiteStorageRepository?
    private var voiceProvider: GeminiVoiceProvider
    private var pipeline: VoiceSessionPipeline?
    private var activeRecordingContext: AppContext?
    private var permissionPollTask: Task<Void, Never>?
    private var deferredFeedbackTask: Task<Void, Never>?

    public init() {
        let baseSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let glossaDir = baseSupport.appendingPathComponent("Glossa", isDirectory: true)
        self.appSupportDirectory = glossaDir
        self.recordingsDirectory = glossaDir.appendingPathComponent("recordings", isDirectory: true)
        self.failedRecordingURL = glossaDir.appendingPathComponent("failed-recording.json")
        self.databasePath = glossaDir.appendingPathComponent("glossa.sqlite").path

        let loadedConfig = Self.loadConfiguration(key: configDefaultsKey)
        self.configuration = loadedConfig

        let keychain = KeychainStore()
        self.keychainStore = keychain

        var initialKey: String? = nil
        var initialKeychainError: String? = nil
        switch keychain.loadAPIKeyResult() {
        case .success(let value):
            initialKey = value
        case .failure(let error):
            initialKeychainError = error.localizedDescription
        }

        let box = LockedRuntimeBox(baseURL: loadedConfig.baseURL, apiKey: initialKey)
        self.runtimeBox = box
        self.keychainErrorMessage = initialKeychainError
        self.hasAPIKey = !(initialKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        self.permissionManager = PermissionManager()
        self.frontmostAppReader = FrontmostAppReader()
        self.pasteInjector = LosslessPasteInjector()
        self.mediaDucking = MediaDuckingController()
        self.hotkeyManager = HotkeyManager(
            triggerKey: loadedConfig.triggerKey,
            customShortcut: loadedConfig.customShortcut
        )
        self.audioRecorder = AudioRecorder(recordingsDirectory: recordingsDirectory)
        self.recordingHUD = RecordingHUDController()
        self.correctionToast = CorrectionToastController()
        self.pinnedPanel = PinnedResultsPanelController()

        let provider = GeminiVoiceProvider(
            apiKeyProvider: { box.currentAPIKey() },
            baseURLProvider: { box.currentBaseURL() }
        )
        self.voiceProvider = provider

        do {
            try FileManager.default.createDirectory(at: glossaDir, withIntermediateDirectories: true)
            let dbManager = try DatabaseManager.atPath(databasePath)
            let repo = SQLiteStorageRepository(databaseManager: dbManager)
            try repo.seedDefaultGlossaryIfNeeded()
            self.repository = repo
            self.pipeline = VoiceSessionPipeline(provider: provider, repository: repo)
        } catch {
            self.storageErrorMessage = "本地数据库初始化失败：\(error.localizedDescription)"
        }

        self.lastFailedRecording = loadFailedRecording()

        refreshPermissionsAndHotkey()
        refreshAllData()
        startPermissionWatcherIfNeeded()
        if configuration.isPinnedPanelVisible {
            showPinnedPanel()
        }
    }

    public func registerOpenSettingsHandler(_ handler: @escaping @MainActor () -> Void) {
        self.openSettingsHandler = handler
    }

    public func openSettingsWindow() {
        NSApp.activate()
        openSettingsHandler?()
    }

    public var isPinnedPanelVisible: Bool {
        configuration.isPinnedPanelVisible
    }

    public func togglePinnedPanel() {
        setPinnedPanelVisible(!configuration.isPinnedPanelVisible)
    }

    public func setPinnedPanelVisible(_ visible: Bool) {
        if configuration.isPinnedPanelVisible != visible {
            configuration.isPinnedPanelVisible = visible
        }
        if visible {
            showPinnedPanel()
        } else {
            pinnedPanel.hide()
        }
    }

    public func toggleInputMode() {
        configuration.defaultMode = configuration.defaultMode == .coding ? .writing : .coding
    }

    private func showPinnedPanel() {
        pinnedPanel.show(coordinator: self) { [weak self] in
            self?.openSettingsWindow()
        }
    }

    public func cleanupOnTerminate() {
        permissionPollTask?.cancel()
        permissionPollTask = nil
        deferredFeedbackTask?.cancel()
        deferredFeedbackTask = nil
        if isRecording || audioRecorder.isRecording {
            audioRecorder.cancelRecording()
            isRecording = false
        }
        mediaDucking.restoreIfNeeded()
        hotkeyManager.stop()
        recordingHUD.hide()
        correctionToast.dismiss()
        pinnedPanel.hide()
    }

    // MARK: - Menu Bar Icon

    public var menuBarIconImage: NSImage {
        let state: GlossaMenuBarIconRenderer.State
        if isRecording {
            state = .recording
        } else if isProcessing {
            state = .processing
        } else if !permissionStatus.allGranted {
            state = .warning
        } else {
            state = .ready
        }
        return GlossaMenuBarIconRenderer.image(for: state)
    }

    public var menuBarSymbolName: String {
        if isRecording { return "mic.fill" }
        if isProcessing { return "sparkles" }
        if !permissionStatus.allGranted { return "exclamationmark.triangle" }
        return "waveform.and.mic"
    }

    public var statusSummary: String {
        if isRecording { return "Listening..." }
        if isProcessing { return "Refining with Gemini..." }
        if !permissionStatus.accessibilityGranted { return "Accessibility Required" }
        if !permissionStatus.microphoneGranted { return "Microphone Required" }
        if keychainErrorMessage != nil { return "Keychain Access Issue" }
        if !hasAPIKey { return "API Key Needed" }
        return isHotkeyActive ? "Ready" : "Hotkey Inactive"
    }

    // MARK: - Permissions & Hotkey

    public func refreshPermissionsAndHotkey() {
        permissionStatus = permissionManager.currentStatus()
        if permissionStatus.accessibilityGranted {
            if !hotkeyManager.isRunning {
                startHotkeyListener()
            }
            permissionPollTask?.cancel()
            permissionPollTask = nil
        } else {
            hotkeyManager.stop()
            isHotkeyActive = false
            startPermissionWatcherIfNeeded()
        }
    }

    public func requestMicrophonePermission() {
        Task { @MainActor in
            _ = await permissionManager.requestMicrophoneAccess()
            refreshPermissionsAndHotkey()
        }
    }

    public func promptAccessibilityPermission() {
        permissionManager.promptAccessibilityPermission()
        startPermissionWatcherIfNeeded()
    }

    public func openMicrophoneSettings() {
        permissionManager.openMicrophoneSettings()
    }

    public func openAccessibilitySettings() {
        permissionManager.openAccessibilitySettings()
        startPermissionWatcherIfNeeded()
    }

    public func restartHotkeyListener() {
        hotkeyManager.stop()
        refreshPermissionsAndHotkey()
    }

    public func setHotkeySuppressedForShortcutCapture(_ suppressed: Bool) {
        hotkeyManager.setSuppressed(suppressed)
    }

    private func startHotkeyListener() {
        let started = hotkeyManager.start(
            onAction: { [weak self] action in
                self?.handleHotkeyAction(action)
            },
            onTapStateChanged: { [weak self] enabled in
                self?.isHotkeyActive = enabled
            }
        )
        isHotkeyActive = started
    }

    private func startPermissionWatcherIfNeeded() {
        guard permissionPollTask == nil, !permissionStatus.accessibilityGranted else { return }
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self else { return }
                let latest = self.permissionManager.currentStatus()
                if latest != self.permissionStatus {
                    self.permissionStatus = latest
                }
                if latest.accessibilityGranted {
                    self.startHotkeyListener()
                    self.permissionPollTask = nil
                    return
                }
            }
        }
    }

    // MARK: - Hotkey & Recording Lifecycle

    private func handleHotkeyAction(_ action: HotkeyAction) {
        switch action {
        case .none:
            break

        case .startRecording(let triggerMode):
            guard !isProcessing else {
                hotkeyManager.resetState()
                return
            }
            beginRecording(triggerMode: triggerMode)

        case .discardTooShort, .cancelRecording:
            cancelActiveRecording()

        case .finishRecording:
            finishActiveRecording()
        }
    }

    private func beginRecording(triggerMode: RecordingTriggerMode) {
        permissionStatus = permissionManager.currentStatus()
        guard permissionStatus.microphoneGranted else {
            hotkeyManager.resetState()
            recordingHUD.showError("请先在系统设置中授予麦克风权限")
            return
        }

        // Capture frontmost app before presenting any overlay
        activeRecordingContext = frontmostAppReader.captureContext(includeSelectedText: false)

        do {
            try audioRecorder.startRecording(
                onLevel: { [weak self] level in
                    self?.recordingHUD.updateLevel(level)
                },
                onInterruption: { [weak self] reason in
                    self?.handleAudioInterruption(reason)
                },
                onMaxDurationReached: { [weak self] in
                    self?.handleMaxDurationReached()
                }
            )
            isRecording = true
            scheduleOrPresentRecordingFeedback(triggerMode: triggerMode)
        } catch {
            mediaDucking.restoreIfNeeded()
            hotkeyManager.resetState()
            isRecording = false
            recordingHUD.showError("无法开始录音：\(error.localizedDescription)")
        }
    }

    /// Defers HUD & media ducking by 180ms for hold-to-talk so editor chords (Option+Backspace)
    /// and the first tap of double-tap-to-lock never flicker the UI or duck system volume.
    private func scheduleOrPresentRecordingFeedback(triggerMode: RecordingTriggerMode) {
        deferredFeedbackTask?.cancel()
        if triggerMode == .locked {
            if configuration.duckMediaWhileRecording {
                mediaDucking.duckIfPossible()
            }
            recordingHUD.showRecording(mode: .locked)
        } else {
            deferredFeedbackTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled, let self, self.isRecording else { return }
                if self.configuration.duckMediaWhileRecording {
                    self.mediaDucking.duckIfPossible()
                }
                self.recordingHUD.showRecording(mode: .hold)
            }
        }
    }

    public func cancelActiveRecording() {
        deferredFeedbackTask?.cancel()
        deferredFeedbackTask = nil
        guard isRecording || audioRecorder.isRecording else { return }
        audioRecorder.cancelRecording()
        mediaDucking.restoreIfNeeded()
        hotkeyManager.resetState()
        isRecording = false
        activeRecordingContext = nil
        recordingHUD.hide()
    }

    private func handleAudioInterruption(_ reason: String) {
        deferredFeedbackTask?.cancel()
        deferredFeedbackTask = nil
        mediaDucking.restoreIfNeeded()
        hotkeyManager.resetState()
        isRecording = false
        activeRecordingContext = nil
        recordingHUD.showError(reason, durationSeconds: 3.5)
    }

    private func handleMaxDurationReached() {
        guard isRecording else { return }
        hotkeyManager.resetState()
        finishActiveRecording()
    }

    private func finishActiveRecording() {
        deferredFeedbackTask?.cancel()
        deferredFeedbackTask = nil
        guard isRecording else { return }
        isRecording = false
        defer { mediaDucking.restoreIfNeeded() }

        let recorded: RecordedAudio
        do {
            recorded = try audioRecorder.stopRecording()
        } catch {
            recordingHUD.showError(error.localizedDescription)
            return
        }

        let context = activeRecordingContext
        activeRecordingContext = nil

        let input = VoiceSessionInput(
            audioFileURL: recorded.fileURL,
            audioDurationMs: recorded.durationMs,
            mode: configuration.defaultMode,
            appContext: context,
            modelID: configuration.modelID,
            thinkingLevel: configuration.thinkingLevel
        )

        runPipeline(input: input, isRetry: false, injectOnSuccess: true)
    }

    public func retryLastFailedRecording() {
        guard !isProcessing, let failed = lastFailedRecording else { return }
        let fileURL = URL(fileURLWithPath: failed.audioFilePath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            clearFailedRecording(deleteFile: false)
            recordingHUD.showError("上次失败的音频文件已不存在")
            return
        }

        let input = VoiceSessionInput(
            audioFileURL: fileURL,
            audioDurationMs: failed.audioDurationMs,
            mode: failed.mode,
            appContext: failed.appContext,
            modelID: configuration.modelID,
            thinkingLevel: configuration.thinkingLevel
        )

        // When retrying from the menu bar, copy to clipboard instead of pasting into menu bar popover
        runPipeline(input: input, isRetry: true, injectOnSuccess: false)
    }

    public func dismissFailedRecording() {
        clearFailedRecording(deleteFile: true)
    }

    private func runPipeline(input: VoiceSessionInput, isRetry: Bool, injectOnSuccess: Bool) {
        guard let pipeline else {
            recordingHUD.showError(storageErrorMessage ?? "Pipeline 未就绪")
            return
        }

        isProcessing = true
        hotkeyManager.setSuppressed(true)
        recordingHUD.showProcessing()

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isProcessing = false
                self.hotkeyManager.setSuppressed(false)
            }

            do {
                let output = try await pipeline.process(input)
                self.recordingHUD.hide()

                // Remove temporary WAV on successful transcription
                try? FileManager.default.removeItem(at: input.audioFileURL)
                if isRetry {
                    self.clearFailedRecording(deleteFile: false)
                }

                guard !output.isEmptySpeech else {
                    return
                }

                if injectOnSuccess {
                    if AXIsProcessTrusted() {
                        self.pasteInjector.inject(output.finalText)
                    } else {
                        self.copyToClipboard(output.finalText)
                        self.refreshPermissionsAndHotkey()
                        self.recordingHUD.showError("已复制到剪贴板（缺少辅助功能权限，未能自动粘贴）", durationSeconds: 3.5)
                    }
                } else {
                    self.copyToClipboard(output.finalText)
                }

                self.refreshAllData()

                if !output.toastExpressions.isEmpty && !self.pinnedPanel.isExpandedVisible {
                    self.correctionToast.show(
                        expressions: output.toastExpressions,
                        totalSavedCount: output.expressions.count,
                        durationSeconds: self.configuration.toastDurationSeconds,
                        onCopy: { [weak self] text in
                            self?.copyToClipboard(text)
                        },
                        onPinPanel: { [weak self] in
                            self?.setPinnedPanelVisible(true)
                        }
                    )
                }
            } catch {
                let message = error.localizedDescription
                let failed = FailedRecording(
                    audioFilePath: input.audioFileURL.path,
                    audioDurationMs: input.audioDurationMs,
                    mode: input.mode,
                    appContext: input.appContext,
                    lastErrorMessage: message
                )
                self.saveFailedRecording(failed)
                self.recordingHUD.showError(message, durationSeconds: 4.0)
            }
        }
    }

    // MARK: - Data & Settings Actions

    public func refreshAllData() {
        guard let repository else { return }
        do {
            todayStats = try repository.todayStats(referenceDate: Date(), calendar: .current)
            todayExpressions = try repository.fetchTodayExpressions(referenceDate: Date(), calendar: .current)
            recentUtterances = try repository.fetchRecentUtterances(limit: 25)
            glossaryTerms = try repository.fetchGlossary()
            storageErrorMessage = nil
        } catch {
            storageErrorMessage = error.localizedDescription
        }
    }

    public func toggleExpressionMastered(_ expression: ExpressionRecord) {
        guard let repository else { return }
        let nextStatus: ExpressionStatus = expression.status == .mastered ? .new : .mastered
        do {
            try repository.setExpressionStatus(id: expression.id, status: nextStatus)
            refreshAllData()
        } catch {
            storageErrorMessage = error.localizedDescription
        }
    }

    public func addGlossaryTerm(term: String, hint: String) {
        guard let repository else { return }
        do {
            try repository.upsertGlossaryTerm(term: term, hint: hint)
            refreshAllData()
        } catch {
            storageErrorMessage = error.localizedDescription
        }
    }

    public func deleteGlossaryTerm(_ term: GlossaryTerm) {
        guard let repository else { return }
        do {
            try repository.deleteGlossaryTerm(id: term.id)
            refreshAllData()
        } catch {
            storageErrorMessage = error.localizedDescription
        }
    }

    public func readAPIKeyForSettings() -> String {
        runtimeBox.currentAPIKey() ?? ""
    }

    public func saveAPIKey(_ key: String) -> String? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try keychainStore.saveAPIKey(trimmed)
            runtimeBox.updateAPIKey(trimmed.isEmpty ? nil : trimmed)
            hasAPIKey = !trimmed.isEmpty
            keychainErrorMessage = nil
            return nil
        } catch {
            keychainErrorMessage = error.localizedDescription
            return error.localizedDescription
        }
    }

    public func testConnectionAndFetchModels() {
        connectionTestStatus = .testing
        let provider = voiceProvider
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let models = try await provider.fetchAvailableModels()
                self.availableModels = models
                self.connectionTestStatus = .success(modelCount: models.count)
            } catch {
                self.connectionTestStatus = .failure(error.localizedDescription)
            }
        }
    }

    public func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    public func revealDatabaseInFinder() {
        let url = URL(fileURLWithPath: databasePath)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Persistence Helpers

    private func persistConfiguration() {
        if let data = try? JSONEncoder().encode(configuration) {
            UserDefaults.standard.set(data, forKey: configDefaultsKey)
        }
    }

    private static func loadConfiguration(key: String) -> GlossaConfiguration {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(GlossaConfiguration.self, from: data) else {
            return GlossaConfiguration()
        }
        return decoded
    }

    private func saveFailedRecording(_ failed: FailedRecording) {
        // Delete superseded failed audio file if it's a different file
        if let previous = lastFailedRecording, previous.audioFilePath != failed.audioFilePath {
            try? FileManager.default.removeItem(atPath: previous.audioFilePath)
        }
        lastFailedRecording = failed
        if let data = try? JSONEncoder().encode(failed) {
            try? data.write(to: failedRecordingURL, options: .atomic)
        }
    }

    private func clearFailedRecording(deleteFile: Bool) {
        if deleteFile, let path = lastFailedRecording?.audioFilePath {
            try? FileManager.default.removeItem(atPath: path)
        }
        lastFailedRecording = nil
        try? FileManager.default.removeItem(at: failedRecordingURL)
    }

    private func loadFailedRecording() -> FailedRecording? {
        guard let data = try? Data(contentsOf: failedRecordingURL),
              let decoded = try? JSONDecoder().decode(FailedRecording.self, from: data),
              FileManager.default.fileExists(atPath: decoded.audioFilePath) else {
            return nil
        }
        return decoded
    }
}
