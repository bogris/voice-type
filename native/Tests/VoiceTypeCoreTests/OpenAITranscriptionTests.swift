import Foundation
import Testing
@testable import VoiceTypeCore

private final class FakeTranscriptionSocket: TranscriptionSocket {
    var sent: [[String: Any]] = []
    var events: [[String: Any]] = []
    var closed = false
    func send(_ event: [String: Any]) throws { sent.append(event) }
    func receive() throws -> [String: Any] {
        guard !events.isEmpty else { throw URLError(.notConnectedToInternet) }
        return events.removeFirst()
    }
    func close() { closed = true }
}

struct OpenAITranscriptionTests {
    @Test func defaultsToLocalAndPreservesOtherSettings() throws {
        var file = SettingsFile(url: URL(fileURLWithPath: "/unused"), json: .object([("legacy", .string("keep"))]))
        #expect(file.transcriptionProvider == .whisper)
        file.setNative("transcription_provider", .string("openai"))
        #expect(file.transcriptionProvider == .openai)
        #expect(file.json["legacy"] == .string("keep"))
        file.setNative("transcription_provider", .string("unknown"))
        #expect(file.transcriptionProvider == .whisper)
    }

    @Test func sendsPCMAndWaitsForMatchingFinalTranscript() throws {
        let socket = FakeTranscriptionSocket()
        socket.events = [["type": "session.created"], ["type": "session.updated"],
                         ["type": "input_audio_buffer.committed", "item_id": "ours"],
                         ["type": "conversation.item.input_audio_transcription.completed", "item_id": "other", "transcript": "wrong"],
                         ["type": "conversation.item.input_audio_transcription.completed", "item_id": "ours", "transcript": "Salut, hello!"]]
        let engine = OpenAITranscriptionEngine(apiKey: { "test-key" }, connect: { _ in socket })
        let result = try engine.transcribe([Float](repeating: 0.5, count: 16000), options: .init())
        #expect(result.text == "Salut, hello!")
        #expect(result.segments.first?.endSec == 1)
        #expect(socket.closed)
        #expect(socket.sent.first?["type"] as? String == "session.update")
        let chunks = socket.sent.filter { $0["type"] as? String == "input_audio_buffer.append" }
        var bytes = 0
        for chunk in chunks {
            let encoded = try #require(chunk["audio"] as? String)
            bytes += try #require(Data(base64Encoded: encoded)).count
        }
        #expect(bytes == 48000)
        #expect(socket.sent.last?["type"] as? String == "input_audio_buffer.commit")
    }

    @Test func silentWarmUpDoesNotConnect() throws {
        let engine = OpenAITranscriptionEngine(apiKey: { "" }, connect: { _ in
            Issue.record("A wake probe must stay offline")
            return FakeTranscriptionSocket()
        })
        #expect(try engine.transcribe([Float](repeating: 0, count: 8000), options: .init()).text.isEmpty)
    }

    @Test func missingKeyDoesNotConnect() {
        let engine = OpenAITranscriptionEngine(apiKey: { " " }, connect: { _ in
            Issue.record("Should not connect without a key")
            return FakeTranscriptionSocket()
        })
        #expect(throws: OpenAITranscriptionError.missingKey) { try engine.transcribe([0.1], options: .init()) }
    }

    @Test func offlineConnectionExplainsHowToRetryWithoutUploading() {
        let socket = FakeTranscriptionSocket()
        let engine = OpenAITranscriptionEngine(apiKey: { "test" }, connect: { _ in socket })
        #expect(throws: OpenAITranscriptionError.offline) { try engine.transcribe([0.1], options: .init()) }
        #expect(socket.closed && socket.sent.count == 1)
    }

    @Test func reportsFailureAndClosesConnection() {
        let socket = FakeTranscriptionSocket()
        socket.events = [["type": "error"]]
        let engine = OpenAITranscriptionEngine(apiKey: { "test" }, connect: { _ in socket })
        #expect(throws: OpenAITranscriptionError.failed) { try engine.transcribe([0.1], options: .init()) }
        #expect(socket.closed)
    }
}

struct TranscriptionConfigurationTests {
    @Test func freshInstallUsesLocalAutomaticAndSystemInput() throws {
        let dir = try temporaryDirectory("new-install")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = SettingsFile.load(from: dir.appendingPathComponent("settings.json"))
        #expect(file.transcription.provider == .whisper)
        #expect(file.transcription.language == .automatic)
        #expect(file.microphoneName.isEmpty)
        #expect(file.vocabularyWords.isEmpty && file.correctionPairs.isEmpty)
        #expect(!file.audioRecordingEnabled && !file.drawOnScreenEnabled)
    }

    @Test func oldProviderSelectionIsNotUploadConsent() {
        var file = SettingsFile(url: URL(fileURLWithPath: "/unused"), json: .object([]))
        #expect(file.transcription.language.whisperCode == "en")
        file.setNative("transcription_provider", .string("openai"))
        #expect(file.transcription.provider == .whisper)
        file.setNative("openai_opt_in", .string("false"))
        #expect(file.transcription.provider == .whisper)
        let cloud = TranscriptionConfiguration(provider: .openai, language: .automatic)
        cloud.save(in: &file)
        #expect(file.transcription == cloud)
        #expect(file.transcription.language.openAIHints.isEmpty)
        file.setNative("language", .string("ro"))
        #expect(file.transcription.language.whisperCode == "ro")
        file.setNative("language", .string("auto"))
        #expect(file.transcription.language.whisperCode == "auto")
        file.setNative("language", .string("invalid"))
        #expect(file.transcription.language == .automatic)
        TranscriptionConfiguration(provider: .whisper, language: .romanian).save(in: &file)
        #expect(file.native("openai_opt_in") == .bool(false))
    }

    @Test func languageHintsMatchTheLiveTranscribeProtocol() throws {
        for language in [DictationLanguage.automatic, .romanian, .english, .bilingual] {
            let socket = FakeTranscriptionSocket()
            socket.events = [["type": "error"]]
            let engine = OpenAITranscriptionEngine(language: language, apiKey: { "test" }, connect: { _ in socket })
            #expect(throws: OpenAITranscriptionError.failed) { try engine.transcribe([0.1], options: .init()) }
            let event = try #require(socket.sent.first)
            let session = event["session"] as? [String: Any]
            let audio = session?["audio"] as? [String: Any]
            let input = audio?["input"] as? [String: Any]
            let config = try #require(input?["transcription"] as? [String: Any])
            #expect(config["language"] == nil)
            let expected: [String]? = switch language {
            case .automatic: nil
            case .romanian: ["ro"]
            case .english: ["en"]
            case .bilingual: ["ro", "en"]
            }
            #expect(config["languages"] as? [String] == expected)
        }
    }
}
