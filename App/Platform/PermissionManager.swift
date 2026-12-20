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
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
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
