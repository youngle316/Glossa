import XCTest
@testable import GlossaCore

final class HotkeyStateMachineTests: XCTestCase {
    func testHoldLongerThanThresholdStartsAndFinishesRecording() {
        var sm = HotkeyStateMachine(minHoldDuration: 0.5, doubleTapWindow: 0.35)

        let t1 = sm.handle(.triggerDown(timestamp: 10.0))
        XCTAssertEqual(t1, HotkeyTransition(action: .startRecording(.hold), consumeEvent: false))
        XCTAssertTrue(sm.isRecording)

        let t2 = sm.handle(.triggerUp(timestamp: 10.55))
        XCTAssertEqual(t2, HotkeyTransition(action: .finishRecording, consumeEvent: false))
        XCTAssertFalse(sm.isRecording)
    }

    func testShortTapIsDiscardedAndSecondTapWithinWindowEntersLockedMode() {
        var sm = HotkeyStateMachine(minHoldDuration: 0.5, doubleTapWindow: 0.35)

        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 1.0)).action, .startRecording(.hold))
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 1.12)).action, .discardTooShort)
        XCTAssertFalse(sm.isRecording)

        // Second tap within 0.35s locks recording
        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 1.30)).action, .startRecording(.locked))
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 1.40)).action, .none)
        XCTAssertTrue(sm.isRecording)

        // Pressing trigger key again stops locked recording immediately, release is ignored
        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 8.0)).action, .finishRecording)
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 8.1)).action, .none)
        XCTAssertFalse(sm.isRecording)
    }

    func testSecondTapAfterWindowStartsFreshHoldInsteadOfLocking() {
        var sm = HotkeyStateMachine(minHoldDuration: 0.5, doubleTapWindow: 0.35)

        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 1.0)).action, .startRecording(.hold))
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 1.10)).action, .discardTooShort)

        // 0.50s gap > 0.35s doubleTapWindow -> starts a normal hold
        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 1.60)).action, .startRecording(.hold))
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 2.30)).action, .finishRecording)
    }

    func testEscapeCancelsBothHoldAndLockedAndNeverConsumesWhenIdle() {
        var sm = HotkeyStateMachine()

        // Idle: never consume Escape
        XCTAssertEqual(sm.handle(.escapePressed), HotkeyTransition(action: .none, consumeEvent: false))

        // Hold + Escape: cancel & consume, subsequent release does nothing
        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 1.0)).action, .startRecording(.hold))
        XCTAssertEqual(sm.handle(.escapePressed), HotkeyTransition(action: .cancelRecording, consumeEvent: true))
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 2.0)).action, .none)

        // Locked + Escape: cancel & consume
        _ = sm.handle(.triggerDown(timestamp: 5.0))
        _ = sm.handle(.triggerUp(timestamp: 5.1))
        _ = sm.handle(.triggerDown(timestamp: 5.2))
        _ = sm.handle(.triggerUp(timestamp: 5.3))
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.handle(.escapePressed), HotkeyTransition(action: .cancelRecording, consumeEvent: true))
        XCTAssertFalse(sm.isRecording)
    }

    func testOtherKeyPressedWhileHoldingModifierCancelsChordAccident() {
        var sm = HotkeyStateMachine()

        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 1.0)).action, .startRecording(.hold))
        // User pressed Option+Backspace in editor -> cancel dictation, do not swallow key
        XCTAssertEqual(sm.handle(.otherKeyPressed), HotkeyTransition(action: .cancelRecording, consumeEvent: false))
        XCTAssertFalse(sm.isRecording)
        // Releasing Option does not finish or restart
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 1.8)).action, .none)
    }

    func testEscapeInLockedInitialPressAndAwaitingDoubleTap() {
        var sm = HotkeyStateMachine(minHoldDuration: 0.5, doubleTapWindow: 0.35)

        // Awaiting double tap -> Escape does NOT consume and resets state cleanly
        _ = sm.handle(.triggerDown(timestamp: 1.0))
        _ = sm.handle(.triggerUp(timestamp: 1.1))
        XCTAssertEqual(sm.handle(.escapePressed), HotkeyTransition(action: .none, consumeEvent: false))

        // Locked initial press (before second tap release) -> Escape cancels & consumes, release ignored
        _ = sm.handle(.triggerDown(timestamp: 2.0))
        _ = sm.handle(.triggerUp(timestamp: 2.1))
        XCTAssertEqual(sm.handle(.triggerDown(timestamp: 2.25)).action, .startRecording(.locked))
        XCTAssertEqual(sm.handle(.escapePressed), HotkeyTransition(action: .cancelRecording, consumeEvent: true))
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.handle(.triggerUp(timestamp: 2.35)).action, .none)
    }

    func testCustomToggleShortcutStartsStopsAndEscapeCancels() {
        var sm = HotkeyStateMachine()

        XCTAssertEqual(sm.handle(.toggleShortcutPressed), HotkeyTransition(action: .startRecording(.locked), consumeEvent: true))
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.handle(.toggleShortcutPressed), HotkeyTransition(action: .finishRecording, consumeEvent: true))
        XCTAssertFalse(sm.isRecording)

        XCTAssertEqual(sm.handle(.toggleShortcutPressed).action, .startRecording(.locked))
        XCTAssertEqual(sm.handle(.escapePressed), HotkeyTransition(action: .cancelRecording, consumeEvent: true))
        XCTAssertFalse(sm.isRecording)
    }
}
