import Foundation
import Testing
import VoiceTypeCore
@testable import VoiceTypeWhisper

/// The model, from $VOICE_TYPE_TEST_MODEL or the app's default path. These tests skip
/// themselves when it isn't there, since it's 870 MB and never in git.
let testModelPath: String = {
    if let path = ProcessInfo.processInfo.environment["VOICE_TYPE_TEST_MODEL"], !path.isEmpty { return path }
    return VoiceTypePaths.defaultModel.path
}()
let haveModel = FileManager.default.fileExists(atPath: testModelPath)

@Suite(.enabled(if: haveModel, "needs a ggml model at $VOICE_TYPE_TEST_MODEL or the default path"))
struct WhisperEngineTests {
    // mlx-whisper's tokens for " " + the October 2026 word list prompt, which the
    // benchmark's wcpp-q8-vocab runs used.
    static let mlxPromptTokens: [Int32] = [
        2656, 303, 87, 11, 29866, 7967, 11, 12947, 2303, 11, 15549, 87, 11, 46074, 20033, 11,
        44316, 6886, 11, 589, 3599, 279, 11, 11568, 11, 37211, 11, 1726, 313, 11, 8061, 3423,
        543, 11, 691, 2869, 338, 11, 4548, 1756, 299, 11, 36915, 10780, 11, 13445, 78, 11,
        3457, 619, 302, 11, 41132, 610, 13,
    ]

    // Load once and release before Metal shuts down. A static context outlives its device.
    let engine: WhisperEngine

    init() throws {
        engine = try WhisperEngine(modelPath: testModelPath)
    }

    @Test func localModelTokenizesAndHandlesPreviewCancellation() throws {
        promptTokensMatchMlxWhisper()
        try anAbortedPreviewStopsBeforeTheEncoder()
        try aFlagThatIsNeverSetChangesNothing()
        try whisperPollsForCancellationDuringInference()
    }

    private func promptTokensMatchMlxWhisper() {
        let prompt = VocabularyPrompt.build(VoiceTypeSettings.defaultVocabulary)
        #expect(engine.promptTokens(for: prompt) == Self.mlxPromptTokens)
    }

    /// Quiet noise, deterministic, so a clip is the same on every run.
    func noise(seconds: Double) -> [Float] {
        var state: UInt32 = 12345
        return (0..<Int(seconds * 16000)).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return (Float(state >> 8) / Float(1 << 24) - 0.5) * 0.02
        }
    }

    private func aFlagThatIsNeverSetChangesNothing() throws {
        let clip = noise(seconds: 3)
        let options = TranscribeOptions(promptTokens: Self.mlxPromptTokens)
        let plain = try engine.transcribe(clip, options: options)
        let flagged = try engine.transcribe(clip, options: options, abort: AbortFlag())
        #expect(plain.text == flagged.text)
        #expect(plain.segments.map(\.tokenProbs) == flagged.segments.map(\.tokenProbs))
    }

    private func anAbortedPreviewStopsBeforeTheEncoder() throws {
        let clip = noise(seconds: 5)
        let flag = AbortFlag()
        flag.set()
        let started = ContinuousClock.now
        do {
            _ = try engine.transcribe(clip, options: TranscribeOptions(), abort: flag)
            Issue.record("An already cancelled preview must not run")
        } catch WhisperEngineError.aborted {}
        #expect(started.duration(to: .now) < .milliseconds(200))
    }

    /// First poll is the Swift preflight. Cancel in the C callback itself and verify
    /// that it ran, independent of how long a GPU step took on a busy machine.
    private func whisperPollsForCancellationDuringInference() throws {
        let clip = noise(seconds: 3)
        var polls = 0
        let cancellation = WhisperCancellation {
            polls += 1
            return polls > 1
        }
        do {
            _ = try engine.transcribe(clip, options: TranscribeOptions(), cancellation: cancellation)
            Issue.record("the preview ran to the end")
        } catch WhisperEngineError.aborted {}
        // Preflight, at least one callback, and the final check after whisper_full.
        #expect(polls >= 3)
    }
}
