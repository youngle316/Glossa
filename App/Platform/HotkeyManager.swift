import AppKit
import CoreGraphics
import Foundation
import GlossaCore

/// Global modifier-key hotkey monitor using CGEventTap.
/// Supports hold-to-talk (>= 0.5s), double-tap-to-lock (<= 0.35s), chord suppression, and Esc cancellation.
public final class HotkeyManager: @unchecked Sendable {
    public typealias ActionHandler = @MainActor @Sendable (HotkeyAction) -> Void

    private let lock = NSLock()
    private var stateMachine = HotkeyStateMachine()
    private var triggerKey: HotkeyTriggerKey
    private var isTriggerDown = false
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var actionHandler: ActionHandler?

    public init(triggerKey: HotkeyTriggerKey = .rightOption) {
        self.triggerKey = triggerKey
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return eventTap != nil
    }

    public func updateTriggerKey(_ newKey: HotkeyTriggerKey) {
        lock.lock()
        triggerKey = newKey
        isTriggerDown = false
        stateMachine.reset()
        lock.unlock()
    }

    public func resetState() {
        lock.lock()
        isTriggerDown = false
        stateMachine.reset()
        lock.unlock()
    }

    @discardableResult
    public func start(onAction: @escaping ActionHandler) -> Bool {
        stop()

        lock.lock()
        actionHandler = onAction
        isTriggerDown = false
        stateMachine.reset()
        lock.unlock()

        let mask = (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.keyDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()
                return manager.handleEvent(type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        lock.lock()
        eventTap = tap
        runLoopSource = source
        lock.unlock()
        return true
    }

    public func stop() {
        lock.lock()
        let tap = eventTap
        let source = runLoopSource
        eventTap = nil
        runLoopSource = nil
        isTriggerDown = false
        stateMachine.reset()
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let now = ProcessInfo.processInfo.systemUptime

        var transition = HotkeyTransition(action: .none, consumeEvent: false)
        var handler: ActionHandler?

        lock.lock()
        let activeKey = triggerKey
        handler = actionHandler

        if type == .flagsChanged {
            if keyCode == activeKey.keyCode {
                let flagActive = Self.isModifierFlagSet(flags: event.flags, for: activeKey)
                if flagActive && !isTriggerDown {
                    isTriggerDown = true
                    transition = stateMachine.handle(.triggerDown(timestamp: now))
                } else if !flagActive && isTriggerDown {
                    isTriggerDown = false
                    transition = stateMachine.handle(.triggerUp(timestamp: now))
                }
            } else if isTriggerDown {
                // Another modifier pressed alongside the trigger key -> treat as chord, cancel hold
                transition = stateMachine.handle(.otherKeyPressed)
            }
        } else if type == .keyDown {
            if keyCode == 53 { // Escape
                transition = stateMachine.handle(.escapePressed)
            } else {
                transition = stateMachine.handle(.otherKeyPressed)
            }
        }
        lock.unlock()

        if transition.action != .none, let handler {
            let action = transition.action
            Task { @MainActor in
                handler(action)
            }
        }

        return transition.consumeEvent ? nil : Unmanaged.passUnretained(event)
    }

    private static func isModifierFlagSet(flags: CGEventFlags, for key: HotkeyTriggerKey) -> Bool {
        switch key {
        case .rightOption, .leftOption:
            return flags.contains(.maskAlternate)
        case .rightCommand:
            return flags.contains(.maskCommand)
        case .fn:
            return flags.contains(.maskSecondaryFn)
        }
    }
}
