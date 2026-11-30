import Foundation

/// Audio file in, text to paste out: transcribe, then clean up.
enum Pipeline {
    struct Outcome {
        var raw: String
        var text: String
        /// Set when cleanup was skipped or failed and the raw transcript is used instead.
        var warning: String?
        /// What the speech model returned that NoSpeech kept out of `raw`.
        var dropped: NoSpeech.Dropped?
        /// The dictation's line for `history.jsonl`, or nil when `saveHistory` is off.
        /// The caller writes it, because only the caller knows whether the
        /// dictation is cancelled while it waits for an earlier one to paste.
        var history: History.Entry?
    }

    /// Thrown when the task running the pipeline is cancelled, with the
    /// history line for what the dictation had produced by then.
    struct Cancelled: Error {
        var history: History.Entry?
    }

    static func run(audio: URL, config: Config, prompt: String, vocabulary: [Vocabulary.Entry], app: String,
                    context: AppContext = AppContext(),
                    stage: @escaping (String) -> Void = { _ in }) async throws -> Outcome {
        var entry = History.Entry(app: app, config: config)
        // A file Logos can't measure goes to the speech model, which may read it.
        let level = try? Loudness.peakDB(of: audio)
        entry.peakDB = level
        let silent = level.map { Loudness.isSilent($0, threshold: config.silenceThresholdDB) } ?? false
        do {
            // A request can start before URLSession notices the cancel, which
            // would send the audio anyway.
            try Task.checkCancellation()
            var transcript = NoSpeech.Transcript(text: "")
            if !silent {
                stage("Transcribing…")
                transcript = try await Transcriber.transcribe(audio, config: config, vocabulary: vocabulary, peakDB: level)
            }
            let raw = transcript.text
            entry.transcribed(raw, dropped: transcript.dropped)
            var context = context
            context.hints += People.hints(for: raw, config: config, people: ContactsIndex.shared.people,
                                          cardEmails: ContactsIndex.shared.ownEmails)

            var outcome = Outcome(raw: raw, text: raw, dropped: transcript.dropped)
            if raw.isEmpty {
                outcome.warning = "No speech detected"
            } else if config.cleanup.enabled {
                stage("Polishing…")
                do {
                    outcome.text = try await Cleaner.clean(raw, prompt: prompt, app: app, vocabulary: vocabulary,
                                                           context: context, config: config)
                } catch where !Task.isCancelled {
                    outcome.warning = "Cleanup failed, pasted raw text: \(error.localizedDescription)"
                }
            }
            try Task.checkCancellation()
            entry.finished(outcome.text, warning: outcome.warning)
            outcome.history = config.saveHistory ? entry : nil
            return outcome
        } catch where Task.isCancelled {
            entry.cancel()
            throw Cancelled(history: config.saveHistory ? entry : nil)
        }
    }
}

enum History {
    /// One dictation's line in `history.jsonl`.
    struct Entry {
        var app: String
        var transcriptionModel: String
        var cleanupModel: String
        var peakDB: Double?
        var raw = ""
        /// The text to paste, which stays empty when the dictation is cancelled before cleanup ends.
        var text = ""
        var warning = ""
        var dropped: NoSpeech.Dropped?
        /// The dictation was cancelled, so Logos pasted nothing.
        var cancelled = false
        private let started = Date()
        private var transcribedAt: Date?
        private var endedAt: Date?

        init(app: String, config: Config) {
            self.app = app
            transcriptionModel = config.transcription.model
            cleanupModel = config.cleanup.enabled ? config.cleanup.model : ""
        }

        mutating func transcribed(_ raw: String, dropped: NoSpeech.Dropped?) {
            self.raw = raw
            self.dropped = dropped
            transcribedAt = Date()
        }

        mutating func finished(_ text: String, warning: String?) {
            self.text = text
            self.warning = warning ?? ""
            endedAt = Date()
        }

        mutating func cancel() {
            cancelled = true
            if endedAt == nil { endedAt = Date() }
        }

        var json: [String: Any] {
            let ended = endedAt ?? Date()
            let transcribed = transcribedAt ?? ended
            var json: [String: Any] = [
                "time": ISO8601DateFormatter().string(from: started),
                "app": app,
                "raw": raw,
                "text": text,
                "transcriptionModel": transcriptionModel,
                "cleanupModel": cleanupModel,
                "transcribeSeconds": Self.hundredths(transcribed.timeIntervalSince(started)),
                "cleanupSeconds": Self.hundredths(ended.timeIntervalSince(transcribed)),
                "warning": warning,
                "peakDB": peakDB.map { ($0 * 10).rounded() / 10 as Any } ?? NSNull(),
            ]
            if let dropped {
                json["dropped"] = dropped.text
                json["droppedReason"] = dropped.reason.rawValue
            }
            if cancelled { json["cancelled"] = true }
            return json
        }

        private static func hundredths(_ seconds: TimeInterval) -> Double { (seconds * 100).rounded() / 100 }
    }

    static func append(_ entry: Entry) {
        guard var line = try? JSONSerialization.data(withJSONObject: entry.json,
                                                     options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: Paths.history) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: Paths.history)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.history.path)
        }
    }
}
