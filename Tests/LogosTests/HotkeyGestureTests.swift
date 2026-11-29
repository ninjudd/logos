import Testing
@testable import Logos

@Suite struct HotkeyGestureTests {
    // Catches a hold being mistaken for a tap, which would keep recording after you let go.
    @Test func aHoldFinishesWhenLetGo() {
        var gesture = HotkeyGesture()
        #expect(gesture.release(heldFor: 2, minHold: 0.3, tapToToggle: true, isRecording: true) == .finish)
        #expect(!gesture.isHandsFree)
    }

    // Catches a tap that drops the recording instead of starting a hands-free one.
    @Test func aTapKeepsRecordingUntilTheNextTap() {
        var gesture = HotkeyGesture()
        #expect(gesture.release(heldFor: 0.1, minHold: 0.3, tapToToggle: true, isRecording: true) == .keepRecording)
        #expect(gesture.isHandsFree)
        // The stopping tap counts however short it is.
        #expect(gesture.release(heldFor: 0.05, minHold: 0.3, tapToToggle: true, isRecording: true) == .finish)
        #expect(!gesture.isHandsFree)
    }

    // Catches the setting being ignored, so a tap records when you turned tapping off.
    @Test func aTapIsDiscardedWhenTappingIsOff() {
        var gesture = HotkeyGesture()
        #expect(gesture.release(heldFor: 0.1, minHold: 0.3, tapToToggle: false, isRecording: true) == .discard)
        #expect(!gesture.isHandsFree)
    }

    // Catches a hands-free recording left waiting on a microphone that failed to start.
    @Test func aTapWithNoMicrophoneIsDiscarded() {
        var gesture = HotkeyGesture()
        #expect(gesture.release(heldFor: 0.1, minHold: 0.3, tapToToggle: true, isRecording: false) == .discard)
        #expect(!gesture.isHandsFree)
    }

    // Catches ⌥-shortcuts typed during a hands-free recording throwing it away.
    @Test func interruptionsCancelOnlyAHold() {
        var gesture = HotkeyGesture()
        #expect(gesture.cancelsOnInterruption)
        _ = gesture.release(heldFor: 0.1, minHold: 0.3, tapToToggle: true, isRecording: true)
        #expect(!gesture.cancelsOnInterruption)
    }

    // Catches a cancelled hands-free recording treating the next tap as its stop.
    @Test func endingAHandsFreeRecordingResetsIt() {
        var gesture = HotkeyGesture()
        _ = gesture.release(heldFor: 0.1, minHold: 0.3, tapToToggle: true, isRecording: true)
        gesture.end()
        #expect(!gesture.isHandsFree)
        #expect(gesture.release(heldFor: 0.1, minHold: 0.3, tapToToggle: true, isRecording: true) == .keepRecording)
    }
}
