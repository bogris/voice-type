// Run with swift scripts/compare-local.swift [path-to-voice-type-native].
// No microphone, clipboard, saved settings, cloud provider or model downloads.
import AVFoundation
import Foundation
import Speech

func run(_ program: String, _ arguments: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [program] + arguments
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw NSError(domain: program, code: Int(process.terminationStatus)) }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

func apple(_ url: URL, locale: Locale, modern: Bool) async throws -> String {
    let file = try AVAudioFile(forReading: url)
    var text = ""
    if modern {
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
        for try await result in module.results { text += String(result.text.characters) }
    } else {
        let module = DictationTranscriber(locale: locale, preset: .shortDictation)
        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
        for try await result in module.results { text += String(result.text.characters) }
    }
    return text
}

func words(_ text: String) -> [Substring] {
    text.lowercased().split { !$0.isLetter }
}

let cli = CommandLine.arguments.dropFirst().first ?? "voice-type-native"
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: directory) }
var failed = false
for (id, voice, phrase) in [
    ("en_US", "Samantha", "Good morning, please check the microphone before the meeting starts."),
    ("ro_RO", "Ioana", "Bună dimineața! Astăzi verificăm dacă putem scrie în limba română, cu diacritice.")
] {
    print("\n\(id) · \(voice)")
    let locale = Locale(identifier: id)
    let input = directory.appendingPathComponent(id + ".aiff")
    let wav = directory.appendingPathComponent(id + ".wav")
    _ = try run("say", ["-v", voice, "-o", input.path, phrase])
    _ = try run("afconvert", ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", input.path, wav.path])
    for modern in [true, false] {
        let name = modern ? "SpeechTranscriber" : "DictationTranscriber"
        let supported = modern ? await SpeechTranscriber.supportedLocales : await DictationTranscriber.supportedLocales
        let installed = modern ? await SpeechTranscriber.installedLocales : await DictationTranscriber.installedLocales
        guard supported.contains(where: { $0.identifier == id }) else { print(name, "unsupported"); continue }
        guard installed.contains(where: { $0.identifier == id }) else { print(name, "available to download"); continue }
        do { print(name, try await apple(wav, locale: locale, modern: modern)) }
        catch { print(name, error.localizedDescription) }
    }
    for language in ["auto", String(id.prefix(2))] {
        let settings = directory.appendingPathComponent("settings.json")
        let config: [String: Any] = ["vocabulary": [], "corrections": [:], "native": ["language": language]]
        try JSONSerialization.data(withJSONObject: config).write(to: settings)
        let text = try run(cli, ["transcribe", wav.path, "--settings", settings.path])
        print("Whisper", language, text)
        if words(text) != words(phrase) { failed = true }
    }
}
if failed {
    FileHandle.standardError.write(Data("Whisper words differed from the synthetic phrase. Check the voice and model.\n".utf8))
    throw NSError(domain: "Synthetic speech mismatch", code: 1)
}
