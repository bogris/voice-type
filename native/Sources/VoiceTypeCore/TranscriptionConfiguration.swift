/// Whisper accepts one language per pass. Live Transcribe can use multiple hints.
public enum DictationLanguage: String, Sendable, CaseIterable {
    case automatic = "auto", english = "en", romanian = "ro", bilingual = "ro-en"

    public var title: String {
        switch self {
        case .automatic: "Detect automatically"
        case .english: "English"
        case .romanian: "Română"
        case .bilingual: "Română + English"
        }
    }

    public var whisperCode: String { self == .bilingual ? "auto" : rawValue }
    public var openAIHints: [String] {
        switch self {
        case .automatic: []
        case .bilingual: ["ro", "en"]
        default: [rawValue]
        }
    }
}

/// A snapshot of the engine actually running. Editing the next launch's configuration
/// must never change how the app describes the destination of the current audio.
public struct TranscriptionConfiguration: Sendable, Equatable {
    public var provider: SettingsFile.TranscriptionProvider
    public var language: DictationLanguage

    public init(provider: SettingsFile.TranscriptionProvider, language: DictationLanguage) {
        self.provider = provider
        self.language = language
    }

    public var title: String { provider == .openai ? "OpenAI · Cloud" : "Whisper · On this Mac" }

    public func save(in file: inout SettingsFile) {
        file.setNative("transcription_provider", .string(provider.rawValue))
        file.setNative("openai_opt_in", .bool(provider == .openai))
        file.setNative("language", .string(language.rawValue))
    }
}

public extension SettingsFile {
    var transcription: TranscriptionConfiguration {
        let language = native("language")?.stringValue.flatMap(DictationLanguage.init(rawValue:))
        // A saved key or a pre-release provider preference alone does not grant consent.
        let optedIn = transcriptionProvider == .openai && native("openai_opt_in") == .bool(true)
        let fallback: DictationLanguage = transcriptionProvider == .whisper ? .english : .automatic
        return .init(provider: optedIn ? .openai : .whisper, language: language ?? fallback)
    }
}
