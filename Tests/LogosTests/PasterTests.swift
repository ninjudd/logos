import AppKit
import Testing
@testable import Logos

@Suite struct PasterTests {
    private func pasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("logos-tests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        return pasteboard
    }

    // Catches a dictation that waits on "Pasting from iPhone" while Logos
    // fetches a Universal Clipboard item only to put it back.
    @Test func remoteClipboardIsNotCopied() {
        let pasteboard = pasteboard()
        defer { pasteboard.releaseGlobally() }
        let item = NSPasteboardItem()
        item.setString("from the phone", forType: .string)
        item.setData(Data(), forType: .init("com.apple.is-remote-clipboard"))
        pasteboard.writeObjects([item])

        #expect(Paster.snapshot(pasteboard) == nil)
    }

    // Catches the check above also dropping a local clipboard that Logos
    // should put back.
    @Test func localClipboardIsCopied() throws {
        let pasteboard = pasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("copied here", forType: .string)

        let saved = try #require(Paster.snapshot(pasteboard))
        #expect(saved.count == 1)
        #expect(saved.first?.string(forType: .string) == "copied here")
    }
}
