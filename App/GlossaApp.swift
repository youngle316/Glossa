import AppKit
import SwiftUI

@MainActor
final class GlossaAppDelegate: NSObject, NSApplicationDelegate {
    static weak var coordinator: GlossaCoordinator?

    func applicationDidBecomeActive(_ notification: Notification) {
        Self.coordinator?.refreshPermissionsAndHotkey()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.coordinator?.openMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.coordinator?.cleanupOnTerminate()
    }
}

@main
struct GlossaApp: App {
    @NSApplicationDelegateAdaptor(GlossaAppDelegate.self) private var appDelegate
    @StateObject private var coordinator: GlossaCoordinator

    init() {
        let shared = GlossaCoordinator()
        _coordinator = StateObject(wrappedValue: shared)
        GlossaAppDelegate.coordinator = shared
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(coordinator: coordinator)
        } label: {
            Image(nsImage: coordinator.menuBarIconImage)
                .accessibilityLabel("Glossa")
        }
        .menuBarExtraStyle(.window)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    coordinator.openMainWindow(section: .settings)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
