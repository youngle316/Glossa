import AppKit
import SwiftUI

public enum MainWindowSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case today
    case expressions
    case history
    case glossary
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "Today"
        case .expressions: return "Expressions"
        case .history: return "History"
        case .glossary: return "Glossary"
        case .settings: return "Settings"
        }
    }

    public var systemImage: String {
        switch self {
        case .today: return "sun.horizon.fill"
        case .expressions: return "bookmark.fill"
        case .history: return "clock.arrow.circlepath"
        case .glossary: return "character.book.closed.fill"
        case .settings: return "gearshape.fill"
        }
    }

    public var sidebarAccentColor: Color {
        switch self {
        case .today: return Color(red: 0.90, green: 0.56, blue: 0.14)
        case .expressions: return Color(red: 0.24, green: 0.48, blue: 0.88)
        case .history: return Color(red: 0.46, green: 0.44, blue: 0.82)
        case .glossary: return Color(red: 0.18, green: 0.63, blue: 0.45)
        case .settings: return .secondary
        }
    }

    public static let primarySections: [MainWindowSection] = [.today, .expressions, .history]
    public static let moreSections: [MainWindowSection] = [.glossary, .settings]
}

/// Manages Glossa's standard native macOS Main Window with sidebar navigation.
/// Switches activation policy to `.regular` while visible (appearing in Dock & Cmd+Tab)
/// and returns cleanly to `.accessory` when closed so Glossa remains resident in the menu bar.
@MainActor
public final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var coordinator: GlossaCoordinator?
    private var isFloatingOnTop = false

    public override init() {
        super.init()
    }

    public var isVisible: Bool {
        window?.isVisible ?? false
    }

    public func show(coordinator: GlossaCoordinator, section: MainWindowSection? = nil) {
        self.coordinator = coordinator
        if let section {
            coordinator.selectedMainSection = section
        }

        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1020, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            newWindow.title = "Glossa"
            newWindow.titlebarAppearsTransparent = false
            newWindow.toolbarStyle = .unified
            newWindow.minSize = NSSize(width: 780, height: 520)
            newWindow.isReleasedWhenClosed = false
            newWindow.delegate = self
            newWindow.setFrameAutosaveName("GlossaMainWindowFrame")
            if !newWindow.setFrameUsingName("GlossaMainWindowFrame") {
                newWindow.center()
            }

            let rootView = MainWindowView(
                coordinator: coordinator,
                onToggleFloatOnTop: { [weak self] enabled in
                    self?.setFloatingOnTop(enabled)
                }
            )
            newWindow.contentView = NSHostingView(rootView: rootView)
            window = newWindow
        }

        guard let window else { return }
        window.level = isFloatingOnTop ? .floating : .normal
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        coordinator.refreshPermissionsAndHotkey()
        coordinator.refreshAllData()
    }

    public func setFloatingOnTop(_ enabled: Bool) {
        isFloatingOnTop = enabled
        window?.level = enabled ? .floating : .normal
    }

    public func close() {
        window?.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: - NSWindowDelegate

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        return false
    }
}
