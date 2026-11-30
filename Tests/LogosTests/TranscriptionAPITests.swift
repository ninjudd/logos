import Foundation
import Testing
@testable import Logos

/// What each transcription API is sent, checked at a stub server.
@Suite struct TranscriptionAPITests {
    private let vocabulary = ["Logos", "Zanzibar"].map { Vocabulary.Entry(term: $0) }

    private func config(_ api: StubTranscriptionAPI, kind: String, model: String, key: String = "test-key") -> Config {
        var config = Config()
        config.providers["stub"] = Config.Provider(api: kind, baseURL: api.baseURL)
        config.keys["stub"] = key
        config.transcription.model = "stub/\(model)"
        config.cleanup.enabled = false
        config.saveHistory = false
        return config
    }

    private func run(_ config: Config) async throws -> Pipeline.Outcome {
        let url = try TestAudio.speech("hello there")
        defer { try? FileManager.default.removeItem(at: url) }
        return try await Pipeline.run(audio: url, config: config, prompt: "", vocabulary: vocabulary, app: "Test")
    }

    // Catches gpt-transcribe being sent `language`, which it rejects alongside
    // `languages`, or getting the dictionary only inside the prompt.
    @Test func gptTranscribeGetsKeywordsAndLanguages() async throws {
        let api = StubTranscriptionAPI { _ in (200, #"{"text":"Hello there.","languages":[{"code":"en"}]}"#) }
        var config = config(api, kind: "openai", model: "gpt-transcribe")
        config.transcription.prompt = "A software engineer dictating."
        let outcome = try await run(config)
        let request = try #require(api.requests.only)
        #expect(request.path == "/v1/audio/transcriptions")
        #expect(request.headers["Authorization"] == "Bearer test-key")
        #expect(request.values("keywords[]") == ["Logos", "Zanzibar"])
        #expect(request.values("languages[]") == ["en"])
        #expect(request.value("language") == nil)
        #expect(request.value("prompt") == "A software engineer dictating.")
        #expect(request.value("response_format") == "json")
        #expect(outcome.raw == "Hello there.")
    }

    // Catches the older models losing the dictionary hint or the language.
    @Test func gpt4oTranscribeStillGetsThePromptHint() async throws {
        let api = StubTranscriptionAPI { _ in (200, #"{"text":"Hello there."}"#) }
        _ = try await run(config(api, kind: "openai", model: "gpt-4o-transcribe"))
        let request = try #require(api.requests.only)
        #expect(request.value("prompt") == "Vocabulary: Logos, Zanzibar. Nothing. …")
        #expect(request.value("language") == "en")
        #expect(request.values("keywords[]").isEmpty)
        #expect(request.values("languages[]").isEmpty)
    }

    @Test func onlyGPTTranscribeTakesKeywords() {
        #expect(Transcriber.takesKeywords("gpt-transcribe"))
        #expect(Transcriber.takesKeywords("gpt-transcribe-2026-07-28"))
        for model in ["gpt-4o-transcribe", "gpt-4o-mini-transcribe", "whisper-large-v3-turbo", "whisper-1"] {
            #expect(!Transcriber.takesKeywords(model), "\(model)")
        }
    }

    // Catches a dictionary entry that OpenAI rejects failing every dictation.
    @Test func keywordsDropWhatOpenAIRejects() {
        #expect(Transcriber.keywords(["Logos", "<tag>", "a > b", "fine one"]) == ["Logos", "fine one"])
    }

    // Catches the ElevenLabs request going to the wrong path, with the wrong
    // auth header, or without the dictionary.
    @Test func elevenLabsGetsItsOwnRequest() async throws {
        let api = StubTranscriptionAPI { _ in
            (200, #"{"language_code":"en","language_probability":0.98,"text":"Hello there.","words":[]}"#)
        }
        var config = config(api, kind: "elevenlabs", model: "scribe_v3")
        config.transcription.prompt = "Not sent: Scribe takes no prompt."
        let outcome = try await run(config)
        let request = try #require(api.requests.only)
        #expect(request.path == "/v1/speech-to-text")
        #expect(request.headers["xi-api-key"] == "test-key")
        #expect(request.headers["Authorization"] == nil)
        #expect(request.value("model_id") == "scribe_v3")
        #expect(request.value("language_code") == "en")
        #expect(request.value("tag_audio_events") == "false")
        #expect(request.values("keyterms") == ["Logos", "Zanzibar"])
        #expect(request.value("prompt") == nil)
        #expect(outcome.raw == "Hello there.")
    }

    // Catches ElevenLabs' error message, which it puts under "detail", being
    // replaced by the raw body.
    @Test func elevenLabsErrorShowsItsMessage() async throws {
        let api = StubTranscriptionAPI { _ in
            (401, #"{"detail":{"status":"invalid_api_key","message":"Invalid API key"}}"#)
        }
        do {
            _ = try await run(config(api, kind: "elevenlabs", model: "scribe_v3"))
            Issue.record("expected an error")
        } catch let error as LogosError {
            #expect(error.message == "HTTP 401: Invalid API key")
        }
    }

    // Catches a keyterm ElevenLabs rejects failing every dictation, and a long
    // dictionary raising each request's billed length to 20 seconds.
    @Test func keytermsKeepWithinElevenLabsLimits() {
        let long = String(repeating: "x", count: 51)
        #expect(Transcriber.keyterms(["Logos", long, "one two three four five six", "[tag]", "a\\b", "one two"])
                == ["Logos", "one two"])
        let many = (1...150).map { "word\($0)" }
        #expect(Transcriber.keyterms(many) == Array(many.prefix(100)))
    }

    @Test func elevenLabsIsBuiltIn() throws {
        var config = Config()
        config.keys["elevenlabs"] = "sk_test"
        let model = try config.resolve("elevenlabs/scribe_v3")
        #expect(model.api == "elevenlabs")
        #expect(model.baseURL.absoluteString == "https://api.elevenlabs.io/v1")
        #expect(model.apiKey == "sk_test")
    }
}

private extension Array {
    /// The one element, or nil when there are none or several.
    var only: Element? { count == 1 ? first : nil }
}
