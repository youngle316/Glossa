import Foundation

public enum RecordingTriggerMode: String, Sendable, Equatable {
    case hold
    case locked
}

public enum HotkeyEvent: Sendable, Equatable {
    case triggerDown(timestamp: TimeInterval)
    case triggerUp(timestamp: TimeInterval)
    case toggleShortcutPressed
    case escapePressed
    case otherKeyPressed
}

public enum HotkeyAction: Sendable, Equatable {
    case none
    case startRecording(RecordingTriggerMode)
    case finishRecording
    case discardTooShort
    case cancelRecording
}

public struct HotkeyTransition: Sendable, Equatable {
    public let action: HotkeyAction
    public let consumeEvent: Bool

    public init(action: HotkeyAction, consumeEvent: Bool = false) {
        self.action = action
        self.consumeEvent = consumeEvent
    }
}

public struct HotkeyStateMachine: Sendable {
    private enum State: Equatable {
        case idle
        case holding(startedAt: TimeInterval)
        case awaitingDoubleTap(firstReleaseAt: TimeInterval)
        case lockedInitialPress
        case locked
        case suppressedUntilRelease
    }

    public let minHoldDuration: TimeInterval
    public let doubleTapWindow: TimeInterval

    private var state: State = .idle

    public init(minHoldDuration: TimeInterval = 0.5, doubleTapWindow: TimeInterval = 0.35) {
        self.minHoldDuration = minHoldDuration
        self.doubleTapWindow = doubleTapWindow
    }

    public var isRecording: Bool {
        switch state {
        case .holding, .lockedInitialPress, .locked:
            return true
        case .idle, .awaitingDoubleTap, .suppressedUntilRelease:
            return false
        }
    }

    public var isLockedRecording: Bool {
        switch state {
        case .lockedInitialPress, .locked:
            return true
        case .idle, .holding, .awaitingDoubleTap, .suppressedUntilRelease:
            return false
        }
    }

    public mutating func handle(_ event: HotkeyEvent) -> HotkeyTransition {
        switch (state, event) {
        case (.idle, .triggerDown(let timestamp)):
            state = .holding(startedAt: timestamp)
            return HotkeyTransition(action: .startRecording(.hold), consumeEvent: false)

        case (.holding(let startedAt), .triggerUp(let timestamp)):
            let elapsed = timestamp - startedAt
            if elapsed >= minHoldDuration {
                state = .idle
                return HotkeyTransition(action: .finishRecording, consumeEvent: false)
            } else {
                state = .awaitingDoubleTap(firstReleaseAt: timestamp)
                return HotkeyTransition(action: .discardTooShort, consumeEvent: false)
            }

        case (.holding, .otherKeyPressed):
            state = .suppressedUntilRelease
            return HotkeyTransition(action: .cancelRecording, consumeEvent: false)

        case (.holding, .escapePressed):
            state = .suppressedUntilRelease
            return HotkeyTransition(action: .cancelRecording, consumeEvent: true)

        case (.awaitingDoubleTap(let firstReleaseAt), .triggerDown(let timestamp)):
            if timestamp - firstReleaseAt <= doubleTapWindow {
                state = .lockedInitialPress
                return HotkeyTransition(action: .startRecording(.locked), consumeEvent: false)
            } else {
                state = .holding(startedAt: timestamp)
                return HotkeyTransition(action: .startRecording(.hold), consumeEvent: false)
            }

        case (.awaitingDoubleTap, .otherKeyPressed), (.awaitingDoubleTap, .escapePressed):
            state = .idle
            return HotkeyTransition(action: .none, consumeEvent: false)

        case (.idle, .toggleShortcutPressed), (.awaitingDoubleTap, .toggleShortcutPressed):
            state = .locked
            return HotkeyTransition(action: .startRecording(.locked), consumeEvent: true)

        case (.locked, .toggleShortcutPressed), (.lockedInitialPress, .toggleShortcutPressed):
            state = .idle
            return HotkeyTransition(action: .finishRecording, consumeEvent: true)

        case (.lockedInitialPress, .triggerUp):
            state = .locked
            return HotkeyTransition(action: .none, consumeEvent: false)

        case (.lockedInitialPress, .escapePressed):
            state = .suppressedUntilRelease
            return HotkeyTransition(action: .cancelRecording, consumeEvent: true)

        case (.locked, .triggerDown):
            state = .suppressedUntilRelease
            return HotkeyTransition(action: .finishRecording, consumeEvent: false)

        case (.locked, .escapePressed):
            state = .idle
            return HotkeyTransition(action: .cancelRecording, consumeEvent: true)

        case (.suppressedUntilRelease, .triggerUp):
            state = .idle
            return HotkeyTransition(action: .none, consumeEvent: false)

        default:
            return HotkeyTransition(action: .none, consumeEvent: false)
        }
    }

    public mutating func reset() {
        state = .idle
    }
}
