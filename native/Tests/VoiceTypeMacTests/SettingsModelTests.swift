import Foundation
import Testing
import VoiceTypeCore
@testable import VoiceTypeMac

@MainActor
struct SettingsModelTests {
    private final class NoDevices: AudioDeviceCatalog {
        func inputDevices() -> [InputDevice] { [] }
        func defaultInputDevice() -> InputDevice? { nil }
    }

    @Test func privacyControlsReflectTheSavedFileWhenWritesFail() {
        let saved = SettingsFile(url: URL(fileURLWithPath: "/unused"), json: .object([
            ("audio_recording_enabled", .bool(true)), ("draw_on_screen_enabled", .bool(true))
        ]))
        let model = SettingsModel(actions: .init(setEnabled: { _ in }, chooseMicrophone: { _ in },
            update: { _, done in done?(saved) }, openLog: {}, openDataFolder: {}, restart: {}),
            catalog: NoDevices(), engine: saved.transcription)
        model.keepRecordings = true
        model.setKeepRecordings(false)
        #expect(model.keepRecordings && !model.storageError.isEmpty)
        model.setDrawOnScreen(false)
        #expect(model.drawOnScreen && !model.storageError.isEmpty)
        model.setHistory(false)
        #expect(model.savesHistory && model.keepRecordings)
    }

    @Test func engineSwitchRestartsOnlyAfterPersistingTheSelection() {
        var saved = SettingsFile(url: URL(fileURLWithPath: "/unused"), json: .object([]))
        var writable = false
        var restarts = 0
        let model = SettingsModel(actions: .init(setEnabled: { _ in }, chooseMicrophone: { _ in },
            update: { edit, done in
                if writable { edit(&saved) }
                done?(saved)
            }, openLog: {}, openDataFolder: {}, restart: { restarts += 1 }),
            catalog: NoDevices(), engine: saved.transcription)
        model.selection = .init(provider: .openai, language: .romanian)
        model.applyEngine()
        #expect(!model.applyError.isEmpty && restarts == 0)
        writable = true
        model.applyEngine()
        #expect(restarts == 1 && saved.transcription == model.selection)
        #expect(model.activeEngine.provider == .whisper)
    }
}
