import Foundation
import Testing
@testable import Logos

/// Cancelling a dictation while it is transcribed or cleaned up.
@Suite struct CancelTests {
    /// Holds the task running the pipeline, so the stub can cancel it mid-request.
    private final class Running: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Pipeline.Outcome, Error>?
        func set(_ task: Task<Pipeline.Outcome, Error>) { lock.withLock { self.task = task } }
        func cancel() { lock.withLock { task }?.cancel() }
    }

    private func config(_ api: StubTranscriptionAPI) -> Config {
        var config = Config()
        config.providers["stub"] = Config.Provider(api: "openai", baseURL: api.baseURL)
        config.transcription.model = "stub/gpt-4o-transcribe"
        config.cleanup.model = "stub/cleanup"
        config.saveHistory = true
        return config
    }

    /// Runs the pipeline in a task of its own and returns that task's result.
    private func run(_ api: StubTranscriptionAPI, _ running: Running) async throws -> Result<Pipeline.Outcome, Error> {
        let url = try TestAudio.speech("hello there")
        defer { try? FileManager.default.removeItem(at: url) }
        let config = config(api)
        let task = Task {
            try await Pipeline.run(audio: url, config: config, prompt: "Fix it.", vocabulary: [], app: "Test")
        }
        running.set(task)
        return await task.result
    }

    // Catches a dictation cancelled while it is polished being recorded as a
    // cleanup failure and handed back to paste its raw text.
    @Test func cancellingDuringCleanupThrowsWithWhatWasTranscribed() async throws {
        let running = Running()
        let api = StubTranscriptionAPI { format in
            if format.isEmpty {
                // The cleanup request: cancel the dictation while it is in flight.
                running.cancel()
                return (500, #"{"error":{"message":"gone"}}"#)
            }
            return (200, #"{"text":"Hello there."}"#)
        }
        let result = try await run(api, running)
        guard case .failure(let error as Pipeline.Cancelled) = result else {
            Issue.record("Expected Pipeline.Cancelled, got \(result)")
            return
        }
        let history = try #require(error.history)
        #expect(history.cancelled)
        #expect(history.raw == "Hello there.")
        #expect(history.text == "")
        #expect(history.warning == "")
        #expect(history.json["cancelled"] as? Bool == true)
    }

    // Catches a dictation cancelled before it is transcribed going to the speech model anyway.
    @Test func cancellingBeforeTranscriptionSendsNothing() async throws {
        let api = StubTranscriptionAPI { _ in (200, #"{"text":"Hello there."}"#) }
        let url = try TestAudio.speech("hello there")
        defer { try? FileManager.default.removeItem(at: url) }
        let config = config(api)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Pipeline.run(audio: url, config: config, prompt: "", vocabulary: [], app: "Test")
        }
        await #expect(throws: Pipeline.Cancelled.self) { try await task.value }
        #expect(api.requests.isEmpty)
    }

    // Catches a finished dictation's history line losing what it used to record,
    // or being marked cancelled.
    @Test func finishedDictationCarriesItsHistory() async throws {
        let api = StubTranscriptionAPI { format in
            format.isEmpty
                ? (200, #"{"choices":[{"message":{"content":"Hello there!"}}]}"#)
                : (200, #"{"text":"Hello there."}"#)
        }
        let outcome = try await run(api, Running()).get()
        #expect(outcome.text == "Hello there!")
        let json = try #require(outcome.history).json
        #expect(json["raw"] as? String == "Hello there.")
        #expect(json["text"] as? String == "Hello there!")
        #expect(json["transcriptionModel"] as? String == "stub/gpt-4o-transcribe")
        #expect(json["cleanupModel"] as? String == "stub/cleanup")
        #expect(json["warning"] as? String == "")
        #expect(json["cancelled"] == nil)
    }

    // Catches a dictation cancelled while it waits for an earlier one to paste
    // being recorded without its text, or as pasted.
    @Test func cancellingAFinishedEntryKeepsItsText() {
        var entry = History.Entry(app: "Test", config: Config())
        entry.transcribed("hello there", dropped: nil)
        entry.finished("Hello there.", warning: nil)
        entry.cancel()
        #expect(entry.json["text"] as? String == "Hello there.")
        #expect(entry.json["cancelled"] as? Bool == true)
    }

    // Catches turning history off still handing back a line to write.
    @Test func noHistoryWhenItIsOff() async throws {
        let api = StubTranscriptionAPI { _ in (200, #"{"text":"Hello there."}"#) }
        var config = config(api)
        config.cleanup.enabled = false
        config.saveHistory = false
        let url = try TestAudio.speech("hello there")
        defer { try? FileManager.default.removeItem(at: url) }
        let outcome = try await Pipeline.run(audio: url, config: config, prompt: "", vocabulary: [], app: "Test")
        #expect(outcome.history == nil)
    }
}
