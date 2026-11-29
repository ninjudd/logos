import AppKit
import SwiftUI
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
        overlay.handsFreeButtons = HandsFreeButtons(stop: {}, cancel: {})
        #expect(!overlay.window.ignoresMouseEvents)
        overlay.hide()
        overlay.show(.recording)
        // The new window after a hide takes clicks too.
        #expect(!overlay.window.ignoresMouseEvents)
        overlay.show(.processing("Transcribing…"))
        #expect(overlay.window.ignoresMouseEvents)
        overlay.handsFreeButtons = nil
        overlay.show(.recording)
        #expect(overlay.window.ignoresMouseEvents)
        overlay.hide()
    }

    // Catches the clear part of the window around the X pill taking clicks meant
    // for the app behind it, which a window that takes clicks does across its frame.
    @Test func pillWithItsXTakesClicksOnlyOnThePill() {
        let overlay = OverlayController()
        overlay.show(.recording)
        let wide = overlay.window.frame
        overlay.handsFreeButtons = HandsFreeButtons(stop: {}, cancel: {})
        let pill = overlay.window.frame
        let fitting = NSHostingView(rootView: OverlayView(model: overlay.model)).fittingSize
        #expect(pill.width >= fitting.width && pill.width < fitting.width + 2)
        #expect(pill.height >= fitting.height && pill.height < fitting.height + 2)
        #expect(pill.width < wide.width / 2 && pill.height < wide.height)
        // The pill stays where it was, however often it shrinks and grows back.
        #expect(pill.midX == wide.midX && pill.midY == wide.midY)
        overlay.show(.processing("Transcribing…"))
        #expect(overlay.window.frame == wide)
        overlay.show(.recording)
        #expect(overlay.window.frame == pill)
        overlay.hide()
        overlay.show(.recording)
        #expect(overlay.window.frame.size == pill.size)
        overlay.handsFreeButtons = nil
        #expect(overlay.window.frame.size == wide.size)
        overlay.hide()
    }

    // Catches a message that hides a hands-free pill for good when it times out.
    @Test(.timeLimit(.minutes(1))) func aTimedOutMessageHandsBackTheScreen() async {
        let overlay = OverlayController()
        var dismissed = 0
        await withCheckedContinuation { continuation in
            overlay.onDismiss = {
                dismissed += 1
                continuation.resume()
            }
            overlay.flash("Cleanup failed", seconds: 0.05)
        }
        #expect(dismissed == 1)
        #expect(!overlay.window.isVisible)
    }

    // Catches a replaced message bringing back the pill over whatever replaced it.
    @Test(.timeLimit(.minutes(1))) func aReplacedMessageDoesNotHandBack() async {
        let overlay = OverlayController()
        var dismissed = 0
        overlay.onDismiss = { dismissed += 1 }
        overlay.flash("Cleanup failed", seconds: 0.05)
        overlay.show(.recording)
        // The main queue runs its timers in deadline order, so this one runs
        // after the replaced message's, however late both fire.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { continuation.resume() }
        }
        #expect(dismissed == 0)
        #expect(overlay.window.isVisible)
        overlay.hide()
    }

    // Catches closing the card leaving a hands-free recording with no pill.
    @Test func closingTheCardHandsBackTheScreen() {
        let overlay = OverlayController()
        var dismissed = 0
        overlay.onDismiss = { dismissed += 1 }
        overlay.showResult("hello") {}
        overlay.model.close()
        #expect(dismissed == 1)
        #expect(!overlay.isShowingResult)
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
