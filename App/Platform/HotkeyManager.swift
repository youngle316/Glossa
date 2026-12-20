import AppKit
import CoreGraphics
import Foundation
import GlossaCore

public enum WritingShortcutKind: Sendable, Equatable {
    case writingDiff
    case inlineAsk
}

/// Global modifier-key and custom-shortcut monitor using CGEventTap.
/// Handles voice trigger (hold-to-talk / double-tap-to-lock / custom combo) plus Phase 2
/// writing shortcuts (Writing Diff & Inline Chinese Ask) inside a single session event tap.
public final class HotkeyManager: @unchecked Sendable {
    public typealias ActionHandler = @MainActor @Sendable (HotkeyAction) -> Void
    public typealias WritingShortcutHandler = @MainActor @Sendable (WritingShortcutKind) -> Void
    public typealias TapStateHandler = @MainActor @Sendable (Bool) -> Void

    private static let deviceLeftAltMask: UInt64 = 0x00000020
    private static let deviceRightAltMask: UInt64 = 0x00000040
    private static let deviceRightCmdMask: UInt64 = 0x00000010
    private static let deviceAnyAltMask: UInt64 = deviceLeftAltMask | deviceRightAltMask
    private static let deviceAnyCmdMask: UInt64 = 0x00000008 | deviceRightCmdMask

    private static let relevantCustomModifierMask: CGEventFlags = [
        .maskCommand, .maskAlternate, .maskControl, .maskShift,
    ]

    private let lock = NSLock()
    private var stateMachine = HotkeyStateMachine()
    private var triggerKey: HotkeyTriggerKey
    private var customShortcut: CustomKeyShortcut
    private var writingDiffShortcut: CustomKeyShortcut
    private var inlineAskShortcut: CustomKeyShortcut
    private var isTriggerDown = false
    private var suppressionReasons: Set<String> = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var actionHandler: ActionHandler?
    private var writingShortcutHandler: WritingShortcutHandler?
    private var tapStateHandler: TapStateHandler?

    public init(
        triggerKey: HotkeyTriggerKey = .rightOption,
        customShortcut: CustomKeyShortcut = .defaultCombo,
        writingDiffShortcut: CustomKeyShortcut = .defaultWritingDiff,
        inlineAskShortcut: CustomKeyShortcut = .defaultInlineAsk
    ) {
        self.triggerKey = triggerKey
        self.customShortcut = customShortcut
        self.writingDiffShortcut = writingDiffShortcut
        self.inlineAskShortcut = inlineAskShortcut
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        let tap = eventTap
        lock.unlock()
        guard let tap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    public func updateTrigger(
        key: HotkeyTriggerKey,
        customShortcut: CustomKeyShortcut,
        writingDiffShortcut: CustomKeyShortcut? = nil,
        inlineAskShortcut: CustomKeyShortcut? = nil
    ) {
        lock.lock()
        self.triggerKey = key
        self.customShortcut = customShortcut
        if let writingDiffShortcut {
            self.writingDiffShortcut = writingDiffShortcut
        }
        if let inlineAskShortcut {
            self.inlineAskShortcut = inlineAskShortcut
        }
        self.isTriggerDown = false
        self.stateMachine.reset()
        lock.unlock()
    }

    public func setSuppressed(_ suppressed: Bool, reason: String = "default") {
        lock.lock()
        if suppressed {
            suppressionReasons.insert(reason)
            self.isTriggerDown = false
            self.stateMachine.reset()
        } else {
            suppressionReasons.remove(reason)
        }
        lock.unlock()
    }

    public func resetState() {
        lock.lock()
        isTriggerDown = false
        stateMachine.reset()
        lock.unlock()
    }

    @discardableResult
    public func start(
        onAction: @escaping ActionHandler,
        onWritingShortcut: WritingShortcutHandler? = nil,
        onTapStateChanged: TapStateHandler? = nil
    ) -> Bool {
        stop()

        lock.lock()
        actionHandler = onAction
        writingShortcutHandler = onWritingShortcut
        tapStateHandler = onTapStateChanged
        isTriggerDown = false
        suppressionReasons.removeAll()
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

        let enabled = CGEvent.tapIsEnabled(tap: tap)
        lock.lock()
        eventTap = tap
        runLoopSource = source
        lock.unlock()
        return enabled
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
        if event.getIntegerValueField(.eventSourceUserData) == LosslessPasteInjector.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            let wasRecording = stateMachine.isRecording
            isTriggerDown = false
            stateMachine.reset()
            let handler = actionHandler
            let stateHandler = tapStateHandler
            lock.unlock()

            var reenabled = false
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
                reenabled = CGEvent.tapIsEnabled(tap: tap)
            }
            if wasRecording, let handler {
                Task { @MainActor in
                    handler(.cancelRecording)
                }
            }
            if let stateHandler {
                let finalEnabled = reenabled
                Task { @MainActor in
                    stateHandler(finalEnabled)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let now = ProcessInfo.processInfo.systemUptime

        var transition = HotkeyTransition(action: .none, consumeEvent: false)
        var handler: ActionHandler?
        var writingHandler: WritingShortcutHandler?

        lock.lock()
        guard suppressionReasons.isEmpty else {
            lock.unlock()
            return Unmanaged.passUnretained(event)
        }

        let activeKey = triggerKey
        let shortcut = customShortcut
        let diffShortcut = writingDiffShortcut
        let askShortcut = inlineAskShortcut
        handler = actionHandler
        writingHandler = writingShortcutHandler

        // Check Phase 2 writing shortcuts on keyDown when not in locked hands-free dictation
        if type == .keyDown && !stateMachine.isLockedRecording {
            let flags = event.flags.intersection(Self.relevantCustomModifierMask).rawValue
            let matchesCustomVoice = activeKey == .custom
                && keyCode == shortcut.keyCode
                && flags == shortcut.modifierMaskRawValue

            if !matchesCustomVoice {
                let matchedKind: WritingShortcutKind?
                if keyCode == diffShortcut.keyCode && flags == diffShortcut.modifierMaskRawValue {
                    matchedKind = .writingDiff
                } else if keyCode == askShortcut.keyCode && flags == askShortcut.modifierMaskRawValue {
                    matchedKind = .inlineAsk
                } else {
                    matchedKind = nil
                }

                if let matchedKind {
                    let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    let cancelAction: HotkeyAction?
                    if stateMachine.isRecording {
                        cancelAction = stateMachine.handle(.otherKeyPressed).action
                    } else {
                        cancelAction = nil
                    }
                    lock.unlock()

                    if let cancelAction, cancelAction != .none, let handler {
                        Task { @MainActor in
                            handler(cancelAction)
                        }
                    }
                    if !isAutorepeat, let writingHandler {
                        Task { @MainActor in
                            writingHandler(matchedKind)
                        }
                    }
                    return nil
                }
            }
        }

        if activeKey == .custom {
            if type == .keyDown {
                let flags = event.flags.intersection(Self.relevantCustomModifierMask).rawValue
                if keyCode == shortcut.keyCode && flags == shortcut.modifierMaskRawValue {
                    if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                        lock.unlock()
                        return nil
                    }
                    transition = stateMachine.handle(.toggleShortcutPressed)
                } else if keyCode == 53 {
                    transition = stateMachine.handle(.escapePressed)
                }
            }
        } else {
            if type == .flagsChanged {
                if keyCode == activeKey.keyCode {
                    let flagActive = Self.isModifierFlagSet(flags: event.flags, for: activeKey)
                    if flagActive && !isTriggerDown {
                        if !Self.hasUnrelatedModifiers(flags: event.flags, for: activeKey) {
                            isTriggerDown = true
                            transition = stateMachine.handle(.triggerDown(timestamp: now))
                        }
                    } else if !flagActive && isTriggerDown {
                        isTriggerDown = false
                        transition = stateMachine.handle(.triggerUp(timestamp: now))
                    }
                } else if isTriggerDown {
                    transition = stateMachine.handle(.otherKeyPressed)
                }
            } else if type == .keyDown {
                if keyCode == 53 {
                    transition = stateMachine.handle(.escapePressed)
                } else {
                    transition = stateMachine.handle(.otherKeyPressed)
                }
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

    private static func hasUnrelatedModifiers(flags: CGEventFlags, for key: HotkeyTriggerKey) -> Bool {
        switch key {
        case .rightOption, .leftOption:
            return !flags.intersection([.maskControl, .maskCommand, .maskShift]).isEmpty
        case .rightCommand:
            return !flags.intersection([.maskControl, .maskAlternate, .maskShift]).isEmpty
        case .fn:
            return !flags.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift]).isEmpty
        case .custom:
            return false
        }
    }

    private static func isModifierFlagSet(flags: CGEventFlags, for key: HotkeyTriggerKey) -> Bool {
        let raw = flags.rawValue
        switch key {
        case .rightOption:
            if (raw & deviceAnyAltMask) != 0 {
                return (raw & deviceRightAltMask) != 0
            }
            return flags.contains(.maskAlternate)
        case .leftOption:
            if (raw & deviceAnyAltMask) != 0 {
                return (raw & deviceLeftAltMask) != 0
            }
            return flags.contains(.maskAlternate)
        case .rightCommand:
            if (raw & deviceAnyCmdMask) != 0 {
                return (raw & deviceRightCmdMask) != 0
            }
            return flags.contains(.maskCommand)
        case .fn:
            return flags.contains(.maskSecondaryFn)
        case .custom:
            return false
        }
    }
}
