import AppKit
import SwiftUI

final class GlossaAppDelegate: NSObject, NSApplicationDelegate {
    var onBecomeActive: (@MainActor () -> Void)?

    func applicationDidBecomeActive(_ notification: Notification) {
        if let onBecomeActive {
            Task { @MainActor in
                onBecomeActive()
            }
        }
    }
}

@main
struct GlossaApp: App {
    @NSApplicationDelegateAdaptor(GlossaAppDelegate.self) private var appDelegate
    @StateObject private var coordinator = GlossaCoordinator()

    var body: some Scene {
        MenuBarExtra("Glossa", systemImage: coordinator.menuBarSymbolName) {
            MenuBarContentView(coordinator: coordinator)
                .onAppear {
                    appDelegate.onBecomeActive = { [weak coordinator] in
                        coordinator?.refreshPermissionsAndHotkey()
                    }
                }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(coordinator: coordinator)
        }
    }
}
