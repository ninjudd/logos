import AVFoundation
import Foundation
import Speech

enum Transcriber {
    /// Transcribes `audio`, listening especially for the words in `vocabulary`.
    /// Transcription models get only the words; their notes are for cleanup.
    /// `peakDB` is the recording's loudest 50 ms, which NoSpeech uses to tell an
    /// API model's echo of its `prompt` from a word you said.
    static func transcribe(_ audio: URL, config: Config, vocabulary entries: [Vocabulary.Entry],
                           peakDB: Double?) async throws -> NoSpeech.Transcript {
        let vocabulary = entries.map(\.term)
        let settings = config.transcription
        if let apple = AppleModel(settings.model) {
            let text = try await apple.transcribe(audio, localeID: settings.locale, vocabulary: vocabulary)
            return NoSpeech.Transcript(text: text)
        }
        let resolved = try config.resolve(settings.model)
        let hint = Vocabulary.transcriptionHint(settings.prompt, words: vocabulary)
        let response: NoSpeech.Response
        switch resolved.api {
        case "openai":
            response = try await openAI(audio, model: resolved, settings: settings, hint: hint, vocabulary: vocabulary)
        case "elevenlabs":
            response = try await elevenLabs(audio, model: resolved, settings: settings, vocabulary: vocabulary)
        default:
            throw LogosError("Provider \"\(resolved.provider)\" has no transcription API. Use \"apple\", \"elevenlabs\", or an OpenAI-compatible provider.")
        }
        // A model that gets the words as keywords or keyterms, not in a prompt,
        // can still answer a breath with one of them, so the echo check gets
        // the same hint either way.
        return NoSpeech.filter(response, hint: hint, peakDB: peakDB, silenceThresholdDB: config.silenceThresholdDB)
    }

    /// Downloads the on-device speech model ahead of the first dictation.
    static func prepare(_ config: Config.Transcription) async {
        _ = try? await AppleModel(config.model)?.installAssets(localeID: config.locale)
    }

    // MARK: Apple on-device

    /// Apple's two on-device models. "apple" is SpeechTranscriber, the newer
    /// general model. "apple/dictation" is DictationTranscriber, the model behind
    /// macOS keyboard dictation. Only DictationTranscriber listens for the words
    /// in dictionary.txt; SpeechTranscriber ignores them.
    enum AppleModel: Equatable {
        case speech, dictation

        init?(_ name: String) {
            switch name {
            case "apple", "apple/speech": self = .speech
            case "apple/dictation": self = .dictation
            default: return nil
            }
        }

        func transcribe(_ audio: URL, localeID: String, vocabulary: [String]) async throws -> String {
            let locale = try await supportedLocale(localeID)
            switch self {
            case .speech:
                let module = SpeechTranscriber(locale: locale, preset: .transcription)
                return try await analyze(audio, module: module, vocabulary: vocabulary) {
                    var text = ""
                    for try await result in module.results where result.isFinal { text += String(result.text.characters) }
                    return text
                }
            case .dictation:
                let module = DictationTranscriber(locale: locale, preset: .longDictation)
                return try await analyze(audio, module: module, vocabulary: vocabulary) {
                    var text = ""
                    for try await result in module.results where result.isFinal { text += String(result.text.characters) }
                    return text
                }
            }
        }

        /// Downloads the model for `localeID`, ahead of the first dictation.
        func installAssets(localeID: String) async throws {
            let locale = try await supportedLocale(localeID)
            let module: any SpeechModule = self == .speech
                ? SpeechTranscriber(locale: locale, preset: .transcription)
                : DictationTranscriber(locale: locale, preset: .longDictation)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
        }

        private func supportedLocale(_ id: String) async throws -> Locale {
            let wanted = Locale(identifier: id)
            let locale = self == .speech
                ? await SpeechTranscriber.supportedLocale(equivalentTo: wanted)
                : await DictationTranscriber.supportedLocale(equivalentTo: wanted)
            guard let locale else { throw LogosError("On-device transcription doesn't support locale \(id)") }
            return locale
        }

        private func analyze(_ audio: URL, module: any SpeechModule, vocabulary: [String],
                             results: @escaping () async throws -> String) async throws -> String {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            let context = AnalysisContext()
            if !vocabulary.isEmpty { context.contextualStrings[.general] = vocabulary }
            let collector = Task { try await results() }
            // The collector is a task of its own, so a cancelled dictation has to cancel it too.
            return try await withTaskCancellationHandler {
                do {
                    // The context goes in when the analyzer is created; setting it
                    // afterwards had no effect in testing.
                    _ = try await SpeechAnalyzer(inputAudioFile: AVAudioFile(forReading: audio), modules: [module],
                                                 analysisContext: context, finishAfterFile: true)
                } catch {
                    collector.cancel()
                    throw error
                }
                return try await collector.value.trimmingCharacters(in: .whitespacesAndNewlines)
            } onCancel: {
                collector.cancel()
            }
        }
    }

    // MARK: OpenAI-compatible

    /// Whether to ask `model` for `verbose_json`, whose segments carry Whisper's
    /// no-speech probability. OpenAI's gpt-4o transcription models accept only
    /// `json` and `text`, so only models named for Whisper are asked.
    static func asksForSegments(_ model: String) -> Bool {
        model.lowercased().contains("whisper")
    }

    /// Whether `model` takes the dictionary as `keywords[]` and the language as
    /// `languages[]`, as OpenAI's gpt-transcribe does. Such a model gets only
    /// your own `transcription.prompt` as its prompt, and it rejects a request
    /// that sends both `language` and `languages`.
    static func takesKeywords(_ model: String) -> Bool {
        model.lowercased().hasPrefix("gpt-transcribe")
    }

    /// The dictionary words OpenAI accepts as keywords: one line each, without
    /// "<" or ">". A keyword it rejects fails the whole request.
    static func keywords(_ words: [String]) -> [String] {
        words.filter { !$0.contains(where: { "<>\r\n".contains($0) }) }
    }

    private static func openAI(_ audio: URL, model: ResolvedModel, settings: Config.Transcription,
                               hint: String, vocabulary: [String]) async throws -> NoSpeech.Response {
        let data = try Data(contentsOf: audio)
        if asksForSegments(model.model) {
            do {
                return try await openAI(data, model: model, settings: settings, hint: hint, vocabulary: vocabulary,
                                        format: "verbose_json")
            } catch let error as LogosError where error.status == 400 || error.status == 422 {
                // A server without verbose_json rejects the request. A transcript
                // without segments is better than none, so ask again for json.
            }
        }
        return try await openAI(data, model: model, settings: settings, hint: hint, vocabulary: vocabulary, format: "json")
    }

    private static func openAI(_ audio: Data, model: ResolvedModel, settings: Config.Transcription,
                               hint: String, vocabulary: [String], format: String) async throws -> NoSpeech.Response {
        var form = MultipartForm()
        form.add("model", model.model)
        form.add("response_format", format)
        let language = Locale(identifier: settings.locale).language.languageCode?.identifier
        if takesKeywords(model.model) {
            if !settings.prompt.isEmpty { form.add("prompt", settings.prompt) }
            for keyword in keywords(vocabulary) { form.add("keywords[]", keyword) }
            if let language { form.add("languages[]", language) }
        } else {
            if !hint.isEmpty { form.add("prompt", hint) }
            if let language { form.add("language", language) }
        }
        form.addFile("file", filename: "audio.wav", contentType: "audio/wav", data: audio)

        var request = URLRequest(url: model.baseURL.appending(path: "audio/transcriptions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        if !model.apiKey.isEmpty { request.setValue("Bearer \(model.apiKey)", forHTTPHeaderField: "Authorization") }
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finish()

        guard let response = NoSpeech.Response(json: try await HTTP.json(request)) else {
            throw LogosError("Transcription response had no text")
        }
        return response
    }

    // MARK: ElevenLabs

    /// ElevenLabs bills a request with more than 100 keyterms for at least 20
    /// seconds, so Logos sends the first 100.
    static let maxKeyterms = 100

    /// The dictionary words ElevenLabs accepts as keyterms: at most 50
    /// characters and five words each, without the characters it rejects. A
    /// keyterm it rejects fails the whole request.
    static func keyterms(_ words: [String]) -> [String] {
        Array(words.filter { word in
            word.count <= 50
                && word.split(whereSeparator: \.isWhitespace).count <= 5
                && !word.contains(where: { "<>{}[]\\\r\n".contains($0) })
        }.prefix(maxKeyterms))
    }

    /// Scribe, through ElevenLabs' speech-to-text API. It takes no prompt, so
    /// `transcription.prompt` doesn't reach it; the dictionary goes as keyterms.
    private static func elevenLabs(_ audio: URL, model: ResolvedModel, settings: Config.Transcription,
                                   vocabulary: [String]) async throws -> NoSpeech.Response {
        var form = MultipartForm()
        form.add("model_id", model.model)
        if let language = Locale(identifier: settings.locale).language.languageCode?.identifier {
            form.add("language_code", language)
        }
        // Without this, a cough or a laugh comes back as "(cough)" in the text.
        form.add("tag_audio_events", "false")
        for keyterm in keyterms(vocabulary) { form.add("keyterms", keyterm) }
        form.addFile("file", filename: "audio.wav", contentType: "audio/wav", data: try Data(contentsOf: audio))

        var request = URLRequest(url: model.baseURL.appending(path: "speech-to-text"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        if !model.apiKey.isEmpty { request.setValue(model.apiKey, forHTTPHeaderField: "xi-api-key") }
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finish()

        guard let response = NoSpeech.Response(json: try await HTTP.json(request)) else {
            throw LogosError("Transcription response had no text")
        }
        return response
    }
}

struct MultipartForm {
    private let boundary = "logos-\(UUID().uuidString)"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func add(_ name: String, _ value: String) {
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
    }

    mutating func addFile(_ name: String, filename: String, contentType: String, data: Data) {
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(contentType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n".data(using: .utf8)!)
    }

    mutating func finish() -> Data {
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }
}

enum HTTP {
    /// Sends the request and returns the JSON object body, throwing the API's own
    /// error message on a non-2xx status.
    static func json(_ request: URLRequest, session: URLSession = .shared) async throws -> [String: Any] {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            // OpenAI-compatible APIs put the error under "error", ElevenLabs under "detail".
            let error = json?["error"] ?? json?["detail"]
            let message = (error as? [String: Any])?["message"] as? String
                ?? error as? String
                ?? String(data: data.prefix(300), encoding: .utf8)
                ?? ""
            throw LogosError("HTTP \(status): \(message)", status: status)
        }
        guard let json else { throw LogosError("Response wasn't a JSON object") }
        return json
    }
}
