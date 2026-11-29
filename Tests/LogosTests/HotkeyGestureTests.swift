import Foundation
import Testing
@testable import Logos

@Suite struct HotkeyGestureTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func release(_ gesture: inout HotkeyGesture, at seconds: TimeInterval, doubleTap: Bool = true,
                         isRecording: Bool = true) -> HotkeyGesture.Release {
        gesture.release(at: at(seconds), minHold: 0.3, doubleTap: doubleTap, isRecording: isRecording)
    }

    /// Taps, then presses again 0.2 seconds after letting go, leaving the second press down.
    private func doubleTap(_ gesture: inout HotkeyGesture) {
        _ = gesture.press(at: at(0))
        _ = release(&gesture, at: 0.1)
        _ = gesture.press(at: at(0.3))
    }

    // Catches a hold being mistaken for a tap, which would keep recording after you let go.
    @Test func aHoldFinishesWhenLetGo() {
        var gesture = HotkeyGesture()
        #expect(gesture.press(at: at(0)) == .start)
        #expect(release(&gesture, at: 2) == .finish)
        #expect(gesture.state == .idle)
    }

    // Catches a lone tap recording anything.
    @Test func aLoneTapIsThrownAwayWhenNoSecondTapComes() {
        var gesture = HotkeyGesture()
        _ = gesture.press(at: at(0))
        #expect(release(&gesture, at: 0.1) == .keepRecording)
        #expect(gesture.isAwaitingSecondTap)
        #expect(!gesture.isHandsFree)
        let timedOut = gesture.secondTapTimedOut()
        #expect(timedOut)
        #expect(gesture.state == .idle)
    }

    // Catches a double tap that drops the recording instead of starting a hands-free one.
    @Test func aDoubleTapRecordsUntilTheNextTap() {
        var gesture = HotkeyGesture()
        _ = gesture.press(at: at(0))
        _ = release(&gesture, at: 0.1)
        #expect(gesture.press(at: at(0.3)) == .goHandsFree)
        #expect(gesture.isHandsFree)
        #expect(release(&gesture, at: 0.4) == .keepRecording)
        #expect(gesture.state == .handsFree)
        // A timer from the first tap that fires late must not throw it away.
        let lateTimer = gesture.secondTapTimedOut()
        #expect(!lateTimer)
        #expect(gesture.press(at: at(5)) == .none)
        #expect(release(&gesture, at: 5.1) == .finish)
        #expect(gesture.state == .idle)
    }

    // Catches the pill's stop button doing nothing, or stopping a recording that isn't hands-free.
    @Test func theStopButtonStopsOnlyAHandsFreeRecording() {
        var hold = HotkeyGesture()
        _ = hold.press(at: at(0))
        let duringHold = hold.stop()
        #expect(!duringHold)
        var gesture = HotkeyGesture()
        doubleTap(&gesture)
        _ = release(&gesture, at: 0.4)
        let handsFree = gesture.stop()
        #expect(handsFree)
        #expect(gesture.state == .idle)
        // The next press starts a new recording rather than stopping the old one.
        #expect(gesture.press(at: at(2)) == .start)
    }

    // Catches a tap then a hold, which is a hold, being left running after you let go.
    @Test func aTapThenAHoldFinishesWhenLetGo() {
        var gesture = HotkeyGesture()
        doubleTap(&gesture)
        #expect(release(&gesture, at: 2) == .finish)
        #expect(gesture.state == .idle)
    }

    // Catches the setting being ignored, so a double tap records when you turned it off.
    @Test func aTapIsDiscardedWhenDoubleTapsAreOff() {
        var gesture = HotkeyGesture()
        _ = gesture.press(at: at(0))
        #expect(release(&gesture, at: 0.1, doubleTap: false) == .discard)
        #expect(gesture.press(at: at(0.3)) == .start)
    }

    // Catches a tap waiting for a second one on a microphone that failed to start.
    @Test func aTapWithNoMicrophoneIsDiscarded() {
        var gesture = HotkeyGesture()
        _ = gesture.press(at: at(0))
        #expect(release(&gesture, at: 0.1, isRecording: false) == .discard)
        #expect(gesture.state == .idle)
    }

    // Catches ⌥-shortcuts typed during a hands-free recording throwing it away.
    @Test func interruptionsCancelOnlyAHoldOrATap() {
        var gesture = HotkeyGesture()
        _ = gesture.press(at: at(0))
        #expect(gesture.cancelsOnInterruption)
        doubleTap(&gesture)
        #expect(gesture.cancelsOnInterruption)
        _ = release(&gesture, at: 0.4)
        #expect(!gesture.cancelsOnInterruption)
    }

    // Catches a cancelled hands-free recording treating the next tap as its stop.
    @Test func endingAHandsFreeRecordingResetsIt() {
        var gesture = HotkeyGesture()
        doubleTap(&gesture)
        _ = release(&gesture, at: 0.4)
        gesture.end()
        #expect(gesture.state == .idle)
        #expect(gesture.press(at: at(1)) == .start)
        // The hotkey let go after a cancel ends nothing.
        gesture.end()
        #expect(release(&gesture, at: 1.1) == .none)
    }
}
