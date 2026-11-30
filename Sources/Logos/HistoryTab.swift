import AppKit
import SwiftUI

extension History {
    /// One dictation read back from `history.jsonl`.
    struct Record: Identifiable, Equatable {
        /// The line's place in the file, counting from the first line.
        let id: Int
        var time: Date?
        var app: String
        /// What Logos pasted, or for a cancelled dictation what it would have
        /// pasted. That stays empty when the dictation is cancelled before
        /// cleanup ends.
        var text: String
        /// The transcript before cleanup.
        var raw: String
        var warning: String
        /// A transcript Logos dropped as no speech.
        var dropped: String
        var cancelled: Bool
        var transcriptionModel: String
        var cleanupModel: String
        /// Transcription and cleanup together.
        var seconds: Double?

        /// Reads one line, or returns nil when it isn't a JSON object. Lines
        /// from older versions of Logos lack some fields, which read as empty.
        init?(line: Data, id: Int) {
            guard let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return nil }
            func string(_ key: String) -> String { json[key] as? String ?? "" }
            self.id = id
            time = (json["time"] as? String).flatMap { Record.timeFormat.date(from: $0) }
            app = string("app")
            text = string("text")
            raw = string("raw")
            warning = string("warning")
            dropped = string("dropped")
            cancelled = json["cancelled"] as? Bool ?? false
            transcriptionModel = string("transcriptionModel")
            cleanupModel = string("cleanupModel")
            let parts = [json["transcribeSeconds"], json["cleanupSeconds"]].compactMap { $0 as? Double }
            seconds = parts.isEmpty ? nil : parts.reduce(0, +)
        }

        /// Reads the `time` field. One formatter serves every line, because
        /// building one is slow and a load reads hundreds of lines.
        private static let timeFormat = ISO8601DateFormatter()

        /// What the copy button copies: the pasted text, or the transcript when nothing was pasted.
        var copyText: String { text.isEmpty ? raw : text }
    }

    /// The most dictations the History tab lists. A long history would make
    /// the list slow to build, and the file keeps the rest.
    static let shownLimit = 500

    /// The newest `limit` dictations in `data`, newest first, and how many
    /// dictations the file holds. Lines that aren't JSON objects are skipped
    /// and left out of the count. Lines older than the newest `limit` aren't
    /// read, so each of them counts as a dictation.
    static func recent(in data: Data, limit: Int = shownLimit) -> (records: [Record], total: Int) {
        let lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
        var records: [Record] = []
        var skipped = 0
        for (index, line) in lines.enumerated().reversed() {
            guard records.count < limit else { break }
            if let record = Record(line: Data(line), id: index) {
                records.append(record)
            } else {
                skipped += 1
            }
        }
        return (records, lines.count - skipped)
    }

    static func recent(at url: URL = Paths.history, limit: Int = shownLimit) -> (records: [Record], total: Int) {
        guard let data = try? Data(contentsOf: url) else { return ([], 0) }
        return recent(in: data, limit: limit)
    }
}

/// Lists past dictations, newest first, from `history.jsonl`.
struct HistoryTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.history.isEmpty {
                empty
            } else {
                List(model.history) { HistoryRow(record: $0) }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
            }
            HStack {
                Text(summary).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") { model.reloadHistory() }
                Button("Show in Finder") {
                    if FileManager.default.fileExists(atPath: Paths.history.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([Paths.history])
                    } else {
                        NSWorkspace.shared.open(Paths.dir)
                    }
                }
            }
            .font(.callout)
        }
        .padding(4)
        .onAppear { model.reloadHistory() }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Text("No dictations yet").font(.headline)
            Text(model.config.saveHistory
                 ? "Each dictation shows up here after Logos pastes it."
                 : "History is off. Turn on Keep a history of dictations on the Config tab to keep one.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var summary: String {
        let shown = model.history.count
        let total = model.historyTotal
        if total > shown { return "The newest \(shown) of \(total) dictations, from history.jsonl" }
        return total == 1 ? "1 dictation, from history.jsonl" : "\(total) dictations, from history.jsonl"
    }
}

private struct HistoryRow: View {
    let record: History.Record

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let time = record.time {
                        Text(time, format: .dateTime.month(.abbreviated).day().hour().minute())
                    }
                    if !record.app.isEmpty { Text(record.app) }
                    if record.cancelled { Badge(text: "Cancelled", color: .orange) }
                    Spacer(minLength: 0)
                    Text(models).lineLimit(1).truncationMode(.middle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if record.text.isEmpty {
                    Text(record.cancelled ? "Nothing pasted" : "No text").foregroundStyle(.secondary).italic()
                } else {
                    Text(record.text).textSelection(.enabled)
                    if record.cancelled {
                        Text("Not pasted").font(.caption).foregroundStyle(.secondary).italic()
                    }
                }
                if !record.raw.isEmpty && record.raw != record.text {
                    detail("Transcript", record.raw)
                }
                if !record.dropped.isEmpty { detail("Dropped as no speech", record.dropped) }
                if !record.warning.isEmpty {
                    Label(record.warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                Paster.copy(record.copyText)
            } label: {
                Image(systemName: "square.on.square")
            }
            .buttonStyle(.borderless)
            .help("Copy")
            .accessibilityLabel("Copy")
            .disabled(record.copyText.isEmpty)
        }
        .padding(.vertical, 4)
    }

    private var models: String {
        var parts = [record.transcriptionModel, record.cleanupModel].filter { !$0.isEmpty }
        if let seconds = record.seconds { parts.append(String(format: "%.1f s", seconds)) }
        return parts.joined(separator: " · ")
    }

    private func detail(_ label: String, _ text: String) -> some View {
        (Text("\(label): ").bold() + Text(text))
            .font(.callout)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.2)))
            .foregroundStyle(color)
    }
}
