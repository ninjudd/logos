import Foundation

/// Tells a hold of the hotkey from a tap. A hold records until you let go. With
/// `tapToToggle` on, a tap starts a hands-free recording instead, which runs
/// until you tap the hotkey again or cancel it.
struct HotkeyGesture {
    /// A tap started the current recording, and it runs until the next tap.
    private(set) var isHandsFree = false

    enum Release: Equatable {
        /// Stop the recording and transcribe it.
        case finish
        /// Throw the recording away: the press was a tap, and taps don't toggle.
        case discard
        /// Keep recording without the key held, until the next tap.
        case keepRecording
    }

    /// Decides what letting go of the hotkey does. `heldFor` is how long the
    /// press that started the recording lasted, and `isRecording` says whether
    /// the microphone is running or starting, so a failed start isn't kept.
    mutating func release(heldFor: TimeInterval, minHold: TimeInterval, tapToToggle: Bool,
                          isRecording: Bool) -> Release {
        if isHandsFree {
            isHandsFree = false
            return .finish
        }
        guard heldFor < minHold else { return .finish }
        guard tapToToggle, isRecording else { return .discard }
        isHandsFree = true
        return .keepRecording
    }

    /// Whether the hotkey monitor's cancel, sent when another key or a click
    /// comes while the hotkey is held, should throw the recording away. A
    /// hands-free recording ignores it, since the hotkey's own shortcuts, such
    /// as ⌥←, shouldn't end it. The X and Esc still cancel it.
    var cancelsOnInterruption: Bool { !isHandsFree }

    /// The recording ended some other way, such as being cancelled or failing.
    mutating func end() {
        isHandsFree = false
    }
}
