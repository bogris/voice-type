import AppKit
import VoiceTypeCore

/// A monochrome version of the app icon. Draw at menu size so neither the waveform
/// nor the insertion point relies on downsampling the full colour artwork.
enum StatusGlyph {
    static func image(for state: MenuState, description: String) -> NSImage? {
        let symbol: String
        switch state {
        case .ready:
            let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
                NSColor.black.set()
                for (i, height) in [5, 14, 9, 4].enumerated() {
                    let rect = NSRect(x: CGFloat(i) * 3.5, y: 9 - CGFloat(height) / 2, width: 2.3, height: CGFloat(height))
                    NSBezierPath(roundedRect: rect, xRadius: 1.15, yRadius: 1.15).fill()
                }
                let caret = NSBezierPath()
                caret.lineWidth = 2
                caret.lineCapStyle = .round
                caret.move(to: NSPoint(x: 16, y: 2))
                caret.line(to: NSPoint(x: 16, y: 16))
                for y: CGFloat in [2, 16] {
                    caret.move(to: NSPoint(x: 14, y: y))
                    caret.line(to: NSPoint(x: 18, y: y))
                }
                caret.stroke()
                return true
            }
            image.isTemplate = true
            image.accessibilityDescription = description
            return image
        case .paused: symbol = "pause.circle"
        case .blocked: symbol = "lock.fill"
        case .recording: symbol = "record.circle.fill"
        case .transcribing: symbol = "ellipsis.circle"
        case .attention: symbol = "exclamationmark.triangle"
        case .starting: symbol = "hourglass"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        return image
    }
}

final class StatusMenu: NSObject, NSMenuDelegate {
    struct Actions {
        var chooseMicrophone: (String) -> Void
        var setEnabled: (Bool) -> Void
        var showPermissions: () -> Void
        var showSettings: () -> Void
        var showHistory: () -> Void
        var showTranscription: () -> Void
        var showShortcuts: () -> Void
        var tryAgain: () -> Void
        var quit: () -> Void
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let actions: Actions
    private let catalog: AudioDeviceCatalog
    private let engine: TranscriptionConfiguration
    private var status = NativeStatus(pid: getpid(), state: "starting")
    var shortcuts = SettingsFile.load().shortcuts
    var recovered = 0

    init(actions: Actions, catalog: AudioDeviceCatalog, engine: TranscriptionConfiguration) {
        self.actions = actions
        self.catalog = catalog
        self.engine = engine
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        update(status)
    }

    func update(_ status: NativeStatus) {
        self.status = status
        let description = "Voice Type Native · \(Self.describe(status)) · \(engine.title)"
        let state = MenuState(status)
        item.button?.image = StatusGlyph.image(for: state, description: description)
        item.button?.contentTintColor = state == .recording ? .systemRed : nil
        item.button?.setAccessibilityLabel(description)
        item.button?.toolTip = description
    }

    static func describe(_ status: NativeStatus) -> String {
        switch status.state {
        case "idle": return !status.enabled ? "Paused" : status.keysBlockedBy ?? "Ready"
        case "recording": return "Recording"
        case "finalising": return "Transcribing"
        case "waiting_for_lock": return "Another copy is running"
        case "waiting_for_microphone": return "Microphone permission needed"
        case "waiting_for_permission": return "Check keyboard permissions"
        case "needs_model": return "Speech model missing or incomplete"
        case "stopping": return "Stopping"
        case "retrying": return "Trying again soon"
        case "needs_attention": return "Stopped after repeated problems"
        default: return status.message.isEmpty ? "Starting" : MenuText.compact(status.message)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult
        func add(_ title: String, _ symbol: String, _ action: Selector, key: String = "", subtitle: String? = nil) -> NSMenuItem {
            let row = NSMenuItem(title: title, action: action, keyEquivalent: key)
            row.target = self
            row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            row.subtitle = subtitle.map(MenuText.compact)
            menu.addItem(row)
            return row
        }

        menu.addItem(.sectionHeader(title: "Voice Type Native · " + MenuText.compact(Self.describe(status))))
        if ["retrying", "needs_attention"].contains(status.state) {
            add("Try Again", "arrow.clockwise", #selector(tryAgain), subtitle: status.message).toolTip = status.message
        }
        if MenuState(status) == .blocked {
            let reason = NSMenuItem(title: "Secure Input is on", action: nil, keyEquivalent: "")
            reason.subtitle = "Leave the password field or disable Secure Keyboard Entry."
            reason.isEnabled = false
            menu.addItem(reason)
        }
        if status.state.hasPrefix("waiting_for_") && status.state != "waiting_for_lock" {
            add("Review Permissions…", "lock.shield", #selector(showPermissions))
        }
        if status.state != "waiting_for_lock" {
            add(status.enabled ? "Pause Dictation" : "Resume Dictation",
                status.enabled ? "pause.fill" : "play.fill", #selector(toggleEnabled))
                .isEnabled = ["idle", "recording", "finalising"].contains(status.state)
            add(engine.title, engine.provider == .openai ? "cloud" : "desktopcomputer",
                #selector(showTranscription), subtitle: status.state == "needs_model" ? "Restore the local model…" : engine.language.title)
            menu.addItem(.separator())
            let microphones = add("Microphone", "mic", #selector(showSettings), subtitle: status.microphone.isEmpty ? "System Default" : status.microphone)
            let submenu = NSMenu()
            let chosen = status.preferredMicrophone
            let live = catalog.inputDevices().map(\.name)
            var seen = Set<String>()
            for name in [""] + live + [chosen] where seen.insert(name.lowercased()).inserted {
                let present = name.isEmpty || live.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
                let title = name.isEmpty ? "System Default" : present ? name : "\(name) (unavailable)"
                let entry = NSMenuItem(title: title, action: #selector(chooseMicrophone(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = name
                entry.state = name.caseInsensitiveCompare(chosen) == .orderedSame ? .on : .off
                submenu.addItem(entry)
            }
            microphones.submenu = submenu
            add("Shortcuts…", "keyboard", #selector(showShortcuts),
                subtitle: "Voice  \(shortcuts.microphoneTitle)   ·   Meeting  \(shortcuts.meeting.title)")
        }
        menu.addItem(.separator())
        if status.lastDictation?.status == "transcription_error" {
            add("Last Dictation Failed", "exclamationmark.circle", #selector(showTranscription), subtitle: "Review transcription settings…")
        }
        let last = recovered > 0 ? "\(recovered) recovered" : status.lastDictation.map(MenuText.last)
        add("History…", "clock.arrow.circlepath", #selector(showHistory), key: "y", subtitle: last)
        add("Settings…", "gearshape", #selector(showSettings), key: ",")
        menu.addItem(.separator())
        add("Quit Voice Type Native", "power", #selector(quit), key: "q")
    }

    @objc private func chooseMicrophone(_ sender: NSMenuItem) { actions.chooseMicrophone(sender.representedObject as? String ?? "") }
    @objc private func toggleEnabled() { actions.setEnabled(!status.enabled) }
    @objc private func showPermissions() { actions.showPermissions() }
    @objc private func showSettings() { actions.showSettings() }
    @objc private func showHistory() { actions.showHistory() }
    @objc private func showTranscription() { actions.showTranscription() }
    @objc private func showShortcuts() { actions.showShortcuts() }
    @objc private func tryAgain() { actions.tryAgain() }
    @objc private func quit() { actions.quit() }
}
