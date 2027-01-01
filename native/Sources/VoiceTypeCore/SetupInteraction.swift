import Foundation

/// A shortcut is accepted on release, keeping dictation suspended for its entire press.
public struct ShortcutRecording {
    public enum Outcome: Equatable { case waiting, invalid, cancelled, captured(KeyboardShortcut) }
    private var candidate: KeyboardShortcut?
    public init() {}
    public mutating func handle(_ kind: HotkeyState.EventKind, keycode: Int64, flags: UInt64) -> Outcome {
        switch kind {
        case .flagsChanged: return .waiting
        case .keyDown:
            if candidate != nil { return .waiting }
            if keycode == 53 && flags & KeyboardShortcut.modifierMask == 0 { return .cancelled }
            let shortcut = KeyboardShortcut(keycode: keycode, modifiers: flags)
            guard shortcut.isValid else { return .invalid }
            candidate = shortcut
            return .waiting
        case .keyUp:
            guard let candidate, candidate.keycode == keycode else { return .waiting }
            self.candidate = nil
            return .captured(candidate)
        }
    }
}

/// Avoid opening AUHAL while the OS is still waiting for microphone permission.
public struct MicrophonePermissionGate {
    public enum Action: Equatable { case start, wait }
    public init() {}
    public func next(state: String) -> Action { state == "allowed" ? .start : .wait }
}

public enum MenuText {
    /// Full diagnostics belong in tooltips and the log, not in the menu's width calculation.
    public static func compact(_ text: String) -> String {
        let line = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return line.count > 64 ? String(line.prefix(63)) + "…" : line
    }
}

public enum MenuState: Sendable {
    case ready, paused, blocked, recording, transcribing, attention, starting

    public init(_ status: NativeStatus) {
        switch status.state {
        case "idle": self = !status.enabled ? .paused : status.keysBlockedBy == nil ? .ready : .blocked
        case "recording": self = .recording
        case "finalising": self = .transcribing
        case "waiting_for_lock", "waiting_for_permission", "waiting_for_microphone",
             "needs_model", "needs_attention", "retrying": self = .attention
        default: self = .starting
        }
    }
}

public extension MenuText {
    static func last(_ last: NativeStatus.LastDictation) -> String {
        switch last.status {
        case "transcription_error": return "Transcription failed"
        case "finalization_error": return "Couldn’t finish dictation"
        case "flatline_capture": return "No audio received"
        case "skipped_low_level": return "Audio too quiet"
        case "completed":
            let count = "\(last.words) word\(last.words == 1 ? "" : "s")"
            return last.landed == false ? count + " on clipboard" : count
        default: return "No speech detected"
        }
    }
}

public extension ShortcutConfiguration {
    var microphoneTitle: String { microphone.title + (rightControl ? " or Right Control" : "") }
}
