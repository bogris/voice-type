import Testing
@testable import VoiceTypeCore

struct SetupInteractionTests {
    @Test func shortcutRecorderKeepsPressModifiersUntilMainKeyRelease() {
        var recorder = ShortcutRecording()
        #expect(recorder.handle(.keyDown, keycode: 2, flags: KeyboardShortcut.command | KeyboardShortcut.shift) == .waiting)
        #expect(recorder.handle(.flagsChanged, keycode: 56, flags: 0) == .waiting)
        #expect(recorder.handle(.keyUp, keycode: 2, flags: 0) == .captured(.init(keycode: 2, modifiers: KeyboardShortcut.command | KeyboardShortcut.shift)))
    }
    @Test func recorderRejectsPlainTypingAndEscapeCancels() {
        var recorder = ShortcutRecording()
        #expect(recorder.handle(.keyDown, keycode: 0, flags: 0) == .invalid)
        #expect(recorder.handle(.keyDown, keycode: 53, flags: 0) == .cancelled)
    }
    @Test func microphonePermissionGateWaitsForExplicitGrant() {
        let gate = MicrophonePermissionGate()
        #expect(gate.next(state: "not_asked") == .wait)
        #expect(gate.next(state: "denied") == .wait)
        #expect(gate.next(state: "allowed") == .start)
    }
    @Test func longDiagnosticDoesNotWidenMenu() {
        let reason = String(repeating: "Opening microphone hung inside Core Audio. ", count: 10)
        #expect(MenuText.compact(reason).count <= 64)
        #expect(MenuText.compact(reason).hasSuffix("…"))
        #expect(MenuText.compact("Ready") == "Ready")
    }

    @Test func globalShortcutsCannotStealPasteOrEditingKeys() {
        for code: Int64 in [9, 8, 7, 0, 6, 12, 13, 3] {
            #expect(!KeyboardShortcut(keycode: code, modifiers: KeyboardShortcut.command).isValid)
        }
    }

    @Test func statusSeparatesPauseBlockedAndRecording() {
        var status = NativeStatus(pid: 1, state: "idle")
        #expect(MenuState(status) == .ready)
        status.keysBlockedBy = "Secure Input"
        #expect(MenuState(status) == .blocked)
        status.enabled = false
        #expect(MenuState(status) == .paused)
        status.state = "recording"
        #expect(MenuState(status) == .recording)
        status.state = "needs_model"
        #expect(MenuState(status) == .attention)
        #expect(MenuText.last(.init(at: "", status: "completed", seconds: 1, words: 1, landed: false)) == "1 word on clipboard")
        #expect(MenuText.last(.init(at: "", status: "transcription_error", seconds: 1, words: 0, landed: nil)) == "Transcription failed")
    }
}
