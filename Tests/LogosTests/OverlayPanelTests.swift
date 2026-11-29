import AppKit
import Testing
@testable import Logos

/// A panel kept for the app's whole life can drop out of Spaces, such as a
/// full-screen app's, and then never appear there. These tests check that the
/// overlay shows in a new panel each time it comes back from hidden.
@MainActor
@Suite(.serialized) struct OverlayPanelTests {
    // Catches a controller that reuses the old window after a hide, which keeps
    // whatever Spaces the window server last gave it.
    @Test func showingAfterAHideUsesANewWindow() {
        let overlay = OverlayController()
        overlay.show(.recording)
        let first = overlay.window
        #expect(first.isVisible)
        overlay.hide()
        overlay.show(.recording)
        #expect(overlay.window !== first)
        #expect(overlay.window.isVisible)
        #expect(!first.isVisible)
        overlay.hide()
    }

    // Catches a controller that rebuilds its window on every update, which would
    // flicker the pill while you talk.
    @Test func updatesWhileShownKeepTheSameWindow() {
        let overlay = OverlayController()
        overlay.show(.recording)
        let shown = overlay.window
        overlay.show(.processing("Transcribing…"))
        #expect(overlay.window === shown)
        overlay.hide()
    }

    // Catches an X that can't be clicked, or a pill that blocks clicks when it has no X.
    @Test func recordingPillTakesClicksOnlyWithItsX() {
        let overlay = OverlayController()
        overlay.show(.recording)
        #expect(overlay.window.ignoresMouseEvents)
        overlay.cancelRecording = {}
        #expect(!overlay.window.ignoresMouseEvents)
        overlay.hide()
        overlay.show(.recording)
        // The new window after a hide takes clicks too.
        #expect(!overlay.window.ignoresMouseEvents)
        overlay.show(.processing("Transcribing…"))
        #expect(overlay.window.ignoresMouseEvents)
        overlay.cancelRecording = nil
        overlay.show(.recording)
        #expect(overlay.window.ignoresMouseEvents)
        overlay.hide()
    }

    // Catches a copy card that opens in the stale window.
    @Test func resultCardAfterAHideUsesANewWindow() {
        let overlay = OverlayController()
        overlay.show(.recording)
        let first = overlay.window
        overlay.hide()
        overlay.showResult("hello") {}
        #expect(overlay.window !== first)
        #expect(overlay.isShowingResult)
        overlay.hide()
    }
}
