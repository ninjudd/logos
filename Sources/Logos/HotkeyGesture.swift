import Foundation

/// Tells a hold of the hotkey from a double tap. A hold records until you let
/// go. With `doubleTapHandsFree` on, a double tap starts a hands-free recording
/// instead, which runs until you tap the hotkey once more or cancel it.
///
/// The microphone starts on the first press, as for a hold, and keeps running
/// for `doubleTapWindow` after a tap in case a second tap follows, so the start
/// of what you say isn't lost.
struct HotkeyGesture {
    /// How long after letting go of a tap the second tap may come.
    static let doubleTapWindow: TimeInterval = 0.5

    enum State: Equatable {
        case idle
        /// The hotkey is down for what may be a hold or the first tap.
        case held(since: Date)
        /// A tap was let go, and a second tap within `doubleTapWindow` makes it a double tap.
        case awaitingSecondTap
        /// The second press of a double tap is down. Held long, it's a hold after all.
        case secondTap(since: Date)
        /// A double tap started the recording, and it runs until the next tap.
        case handsFree
    }

    private(set) var state = State.idle

    /// Whether a double tap started the current recording, so the X and Esc cancel it.
    var isHandsFree: Bool {
        switch state {
        case .secondTap, .handsFree: return true
        case .idle, .held, .awaitingSecondTap: return false
        }
    }

    /// Whether a tap was let go and the recording waits for a second one.
    var isAwaitingSecondTap: Bool { state == .awaitingSecondTap }

    enum Press: Equatable {
        /// Start a recording.
        case start
        /// The second tap came in time: keep the recording and go hands-free.
        case goHandsFree
        /// A hands-free recording runs. The tap that stops it does so when let go.
        case none
    }

    mutating func press(at time: Date) -> Press {
        switch state {
        case .idle, .held, .secondTap:
            state = .held(since: time)
            return .start
        case .awaitingSecondTap:
            state = .secondTap(since: time)
            return .goHandsFree
        case .handsFree:
            return .none
        }
    }

    enum Release: Equatable {
        /// Stop the recording and transcribe it.
        case finish
        /// Throw the recording away.
        case discard
        /// Keep recording without the key held, for a second tap or until the next tap.
        case keepRecording
        /// Nothing was recording, such as after a cancel.
        case none
    }

    /// Decides what letting go of the hotkey does. `isRecording` says whether
    /// the microphone is running or starting, so a failed start isn't kept.
    mutating func release(at time: Date, minHold: TimeInterval, doubleTap: Bool, isRecording: Bool) -> Release {
        switch state {
        case .held(let since):
            if time.timeIntervalSince(since) >= minHold {
                state = .idle
                return .finish
            }
            guard doubleTap, isRecording else {
                state = .idle
                return .discard
            }
            state = .awaitingSecondTap
            return .keepRecording
        case .secondTap(let since):
            // Held long, the second press was a hold, and letting go ends it.
            if time.timeIntervalSince(since) >= minHold {
                state = .idle
                return .finish
            }
            state = .handsFree
            return .keepRecording
        case .handsFree:
            state = .idle
            return .finish
        case .idle, .awaitingSecondTap:
            return .none
        }
    }

    /// The pill's stop button was clicked. Returns true when a hands-free
    /// recording was running, which should now be transcribed.
    mutating func stop() -> Bool {
        guard isHandsFree else { return false }
        state = .idle
        return true
    }

    /// No second tap came in time. Returns true when the recording, kept for
    /// one, should be thrown away.
    mutating func secondTapTimedOut() -> Bool {
        guard state == .awaitingSecondTap else { return false }
        state = .idle
        return true
    }

    /// Whether the hotkey monitor's cancel, sent when another key or a click
    /// comes while the hotkey is held, should throw the recording away. A
    /// hands-free recording ignores it, since the hotkey's own shortcuts, such
    /// as ⌥←, shouldn't end it. The X and Esc still cancel it.
    var cancelsOnInterruption: Bool { state != .handsFree }

    /// The recording ended some other way, such as being cancelled or failing.
    mutating func end() {
        state = .idle
    }
}
