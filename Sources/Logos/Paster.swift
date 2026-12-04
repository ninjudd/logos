import AppKit
import ApplicationServices

/// Inserts text into the frontmost app by putting it on the clipboard and pressing ⌘V.
enum Paster {
    /// Tags our synthetic ⌘V so the hotkey monitor ignores it.
    static let marker: Int64 = 0x4C4F474F // "LOGO"

    static func paste(_ text: String, restoreClipboard: Bool) {
        let pasteboard = NSPasteboard.general
        let saved = restoreClipboard ? snapshot(pasteboard) : nil

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Tells clipboard managers not to record this entry.
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        let ours = pasteboard.changeCount

        guard AXIsProcessTrusted() else { return }
        pressCommandV()

        if let saved {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                // Leave the clipboard alone if something else changed it meanwhile.
                guard pasteboard.changeCount == ours else { return }
                pasteboard.clearContents()
                if !saved.isEmpty { pasteboard.writeObjects(saved) }
            }
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Marks a clipboard that another device holds through Universal Clipboard.
    static let remoteClipboard = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")

    /// Copies the clipboard so it can be put back, or returns nil when it holds a
    /// Universal Clipboard item. Reading that item's data fetches it from the
    /// other device, which holds up the paste behind a "Pasting from iPhone"
    /// alert; listing its types fetches nothing.
    static func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem]? {
        if pasteboard.types?.contains(remoteClipboard) == true { return nil }
        return (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let v: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: false)
        for event in [down, up] {
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: marker)
        }
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
