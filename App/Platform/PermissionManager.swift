import AppKit
import ApplicationServices
import AVFoundation
import Foundation

public struct PermissionStatus: Sendable, Equatable {
    public let microphoneGranted: Bool
    public let accessibilityGranted: Bool

    public var allGranted: Bool {
        microphoneGranted && accessibilityGranted
    }
}

public struct PermissionManager: Sendable {
    public init() {}

    public func currentStatus() -> PermissionStatus {
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let axTrusted = AXIsProcessTrusted()
        return PermissionStatus(
            microphoneGranted: micStatus == .authorized,
            accessibilityGranted: axTrusted
        )
    }

    public func requestMicrophoneAccess() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            await MainActor.run {
                openMicrophoneSettings()
            }
            return false
        @unknown default:
            return false
        }
    }

    public func promptAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @MainActor
    public func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
