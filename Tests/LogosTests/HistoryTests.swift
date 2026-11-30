import Foundation
import Testing
@testable import Logos

/// Reading history.jsonl back for the History tab.
@Suite struct HistoryTests {
    private func lines(_ lines: String...) -> Data { Data(lines.joined(separator: "\n").utf8) }

    // Catches the tab listing the oldest dictation first.
    @Test func newestFirst() {
        let data = lines(#"{"text":"one"}"#, #"{"text":"two"}"#, #"{"text":"three"}"#)
        let (records, total) = History.recent(in: data)
        #expect(records.map(\.text) == ["three", "two", "one"])
        #expect(records.map(\.id) == [2, 1, 0])
        #expect(total == 3)
    }

    // Catches a long history listing its oldest dictations, or losing count of the rest.
    @Test func keepsOnlyTheNewest() {
        let data = lines(#"{"text":"one"}"#, #"{"text":"two"}"#, #"{"text":"three"}"#)
        let (records, total) = History.recent(in: data, limit: 2)
        #expect(records.map(\.text) == ["three", "two"])
        #expect(total == 3)
    }

    // Catches one bad line, such as half a line left by a crash, hiding the whole history.
    @Test func skipsLinesThatArentJSONObjects() {
        let data = lines(#"{"text":"one"}"#, #"{"text":"tw"#, "[1, 2]", "", #"{"text":"three"}"#, "")
        #expect(History.recent(in: data).records.map(\.text) == ["three", "one"])
    }

    // Catches a skipped line counting as a dictation, so one dictation reads "the newest 1 of 2".
    @Test func skippedLinesDontCount() {
        let data = lines(#"{"text":"one"}"#, #"{"text":"tw"#)
        let (records, total) = History.recent(in: data)
        #expect(records.map(\.text) == ["one"])
        #expect(total == 1)
    }

    // Catches a line from an older Logos, without fields added since, being skipped.
    @Test func missingFieldsReadAsEmpty() throws {
        let record = try #require(History.recent(in: lines(#"{"raw":"hello"}"#)).records.first)
        #expect(record.raw == "hello")
        #expect(record.text == "")
        #expect(record.time == nil)
        #expect(record.seconds == nil)
        #expect(!record.cancelled)
        #expect(record.copyText == "hello")
    }

    // Catches a cancelled dictation looking as if it was pasted.
    @Test func readsTheCancelledFlag() throws {
        let data = lines(#"{"raw":"hello","text":"","cancelled":true}"#, #"{"text":"hi","cancelled":false}"#)
        let records = History.recent(in: data).records
        #expect(records.map(\.cancelled) == [false, true])
    }

    // Catches the fields Logos writes being read from the wrong keys.
    @Test func readsAFullLine() throws {
        let line = #"{"app":"Notes","cleanupModel":"anthropic/claude-haiku-5-5","cleanupSeconds":0.5,"dropped":"Thank you.","droppedReason":"echo","peakDB":-20.5,"raw":"hello there","text":"Hello there.","time":"2026-11-29T18:30:00Z","transcribeSeconds":0.25,"transcriptionModel":"groq/whisper-large-v3-turbo","warning":"No speech detected"}"#
        let record = try #require(History.recent(in: lines(line)).records.first)
        #expect(record.app == "Notes")
        #expect(record.text == "Hello there.")
        #expect(record.raw == "hello there")
        #expect(record.dropped == "Thank you.")
        #expect(record.warning == "No speech detected")
        #expect(record.transcriptionModel == "groq/whisper-large-v3-turbo")
        #expect(record.cleanupModel == "anthropic/claude-haiku-5-5")
        #expect(record.seconds == 0.75)
        #expect(record.time == ISO8601DateFormatter().date(from: "2026-11-29T18:30:00Z"))
    }

    // Catches a missing file, before the first dictation, showing anything but an empty list.
    @Test func missingFileIsEmpty() {
        let url = FileManager.default.temporaryDirectory.appending(path: "logos-missing-\(UUID().uuidString).jsonl")
        let (records, total) = History.recent(at: url)
        #expect(records.isEmpty)
        #expect(total == 0)
    }
}
