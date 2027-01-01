import AppKit
import Combine
import SwiftUI
import VoiceTypeCore

/// What the settings window shows and changes. Main thread. Every change goes to
/// settings.json through `Actions.update`, which the app runs on one queue, so the window and
/// the menu can't overwrite each other's edits.
final class SettingsModel: ObservableObject {
    enum Tab: String, CaseIterable {
        case general = "General", shortcuts = "Shortcuts", transcription = "Transcription", words = "Words", permissions = "Permissions"

        var symbol: String {
            switch self {
            case .general: "slider.horizontal.3"
            case .shortcuts: "keyboard"
            case .transcription: "waveform"
            case .words: "text.book.closed"
            case .permissions: "lock.shield"
            }
        }
    }

    struct Actions {
        var setEnabled: (Bool) -> Void
        var setShortcutRecording: (Bool) -> Void = { _ in }
        var chooseMicrophone: (String) -> Void
        /// Changes settings.json on the app's settings queue, then hands the saved file back
        /// on the main thread.
        var update: (@escaping (inout SettingsFile) -> Void, ((SettingsFile) -> Void)?) -> Void
        var openLog: () -> Void
        var openDataFolder: () -> Void
        var restart: () -> Void
    }

    struct Microphone: Identifiable, Hashable {
        var name: String
        var title: String
        var id: String { name.lowercased() }
    }

    struct Word: Identifiable, Equatable {
        let id = UUID()
        var text: String
    }

    struct Correction: Identifiable, Equatable {
        let id = UUID()
        var heard: String
        var typed: String
    }

    struct PermissionRow: Identifiable, Equatable {
        var permission: Permission
        var state: String
        var id: String { permission.rawValue }
        var satisfied: Bool { permission.isSatisfied(state) }

        var stateText: String {
            switch state {
            case "allowed": return "Allowed"
            case "ask": return "Asks each time"
            case "not_asked": return "Not asked yet"
            default: return "Not allowed"
            }
        }

        var buttonTitle: String {
            if permission == .pasteFromOtherApps && state == "not_asked" { return "Check Now" }
            if permission == .microphone && state == "not_asked" { return "Ask Now" }
            if permission == .inputMonitoring { return "Allow Input Monitoring" }
            if permission == .accessibility { return "Allow Accessibility" }
            return "Open System Settings"
        }
    }

    private let actions: Actions
    private let catalog: AudioDeviceCatalog
    private var pendingWordsSave: DispatchWorkItem?
    /// The lists as settings.json last had them, so a save only applies what the window
    /// changed and keeps anything added to the file from outside meanwhile.
    private var savedWords: [String] = []
    private var savedCorrections: [(heard: String, typed: String)] = []

    @Published var tab: Tab = .general
    @Published var dictationOn = true
    @Published var canToggleDictation = false
    @Published var unreadableSettings = false
    @Published var microphone = ""
    @Published var microphones: [Microphone] = []
    @Published var savesHistory = true
    @Published var keepRecordings = false
    @Published var drawOnScreen = true
    struct MeetingApp: Identifiable {
        var id: String
        var title: String
    }
    @Published var recordingShortcut: Bool?
    private var shortcutMonitor: Any?
    private var focusObserver: NSObjectProtocol?
    private var shortcutRecorder = ShortcutRecording()
    @Published var shortcuts = ShortcutConfiguration.defaults
    @Published var shortcutMessage = ""
    @Published var meetingApp = ""
    @Published var meetingApps: [MeetingApp] = []
    let activeEngine: TranscriptionConfiguration
    @Published var selection: TranscriptionConfiguration
    @Published var statusText = "Starting"
    @Published var missingModel = false
    @Published var applying = false
    @Published var applyError = ""
    @Published var savedShortcuts = ShortcutConfiguration.defaults
    @Published var hasSavedAPIKey: Bool?
    @Published var apiKey = ""
    @Published var keyMessage = ""
    @Published var accurateMarkers = true
    @Published var words: [Word] = []
    @Published var corrections: [Correction] = []
    @Published var permissions: [PermissionRow] = []

    init(actions: Actions, catalog: AudioDeviceCatalog, engine: TranscriptionConfiguration) {
        activeEngine = engine
        selection = engine
        self.actions = actions
        self.catalog = catalog
    }

    /// Fills the window from settings.json and the app's status, when it opens.
    func reload(status: NativeStatus) {
        let file = SettingsFile.load()
        unreadableSettings = file.isUnreadable
        shortcuts = file.shortcuts
        savedShortcuts = file.shortcuts
        meetingApp = file.meetingAppBundleID
        refreshMeetingApps()
        savesHistory = file.savesHistory
        keepRecordings = file.audioRecordingEnabled
        drawOnScreen = file.drawOnScreenEnabled
        accurateMarkers = file.markerTimings == .accurate
        showLists(file)
        update(status: status)
        refreshMicrophones()
        refreshPermissions()
    }

    func update(status: NativeStatus) {
        statusText = StatusMenu.describe(status)
        canToggleDictation = ["idle", "recording", "finalising"].contains(status.state)
        missingModel = status.state == "needs_model"
        dictationOn = status.enabled
        if microphone.caseInsensitiveCompare(status.preferredMicrophone) != .orderedSame {
            microphone = status.preferredMicrophone
            refreshMicrophones()
        }
    }

    private func showLists(_ file: SettingsFile) {
        savedWords = file.vocabularyWords
        savedCorrections = file.correctionPairs
        words = savedWords.map { Word(text: $0) }
        corrections = savedCorrections.map { Correction(heard: $0.heard, typed: $0.typed) }
    }

    /// The same list as the menu's: System Default, every input, and the chosen one even
    /// when it's unplugged.
    func refreshMicrophones() {
        let live = catalog.inputDevices().map(\.name)
        var names = [""] + live
        if !microphone.isEmpty && !names.contains(where: { $0.caseInsensitiveCompare(microphone) == .orderedSame }) { names.append(microphone) }
        var seen = Set<String>()
        microphones = names.filter { seen.insert($0.lowercased()).inserted }.map { name in
            let present = name.isEmpty || live.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
            return Microphone(name: name, title: name.isEmpty ? "System Default" : present ? name : "\(name) (unavailable)")
        }
        // The picker matches exactly, so use the list's spelling of the chosen name.
        if let match = microphones.first(where: { $0.name.caseInsensitiveCompare(microphone) == .orderedSame }) { microphone = match.name }
    }

    func refreshPermissions() {
        let rows = Permission.allCases.map { PermissionRow(permission: $0, state: $0.state) }
        if rows != permissions { permissions = rows }
    }

    // MARK: Changes

    func setDictationOn(_ on: Bool) {
        dictationOn = on
        actions.setEnabled(on)
    }

    func chooseMicrophone(_ name: String) {
        microphone = name
        actions.chooseMicrophone(name)
    }

    func beginShortcutRecording(meeting: Bool) {
        stopShortcutRecording()
        recordingShortcut = meeting
        shortcutRecorder = ShortcutRecording()
        shortcutMessage = "Press a shortcut, then release its main key. Escape cancels."
        actions.setShortcutRecording(true)
        focusObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stopShortcutRecording()
        }
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, let meeting = self.recordingShortcut else { return event }
            let kind: HotkeyState.EventKind = event.type == .keyDown ? .keyDown : event.type == .keyUp ? .keyUp : .flagsChanged
            switch self.shortcutRecorder.handle(kind, keycode: Int64(event.keyCode), flags: UInt64(event.modifierFlags.rawValue)) {
            case .waiting: break
            case .invalid: self.shortcutMessage = "Choose a function key or a modified key. Common editing shortcuts are reserved. Escape cancels."
            case .cancelled:
                self.stopShortcutRecording()
                self.shortcutMessage = "Shortcut recording cancelled."
            case .captured(let shortcut):
                if meeting { self.shortcuts.meeting = shortcut } else { self.shortcuts.microphone = shortcut }
                self.stopShortcutRecording()
                self.shortcutMessage = "Shortcut recorded. Click Save Shortcuts to apply."
            }
            return nil
        }
    }

    func stopShortcutRecording() {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor); self.shortcutMonitor = nil }
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver); self.focusObserver = nil }
        if recordingShortcut != nil { shortcutMessage = "" }
        recordingShortcut = nil
        actions.setShortcutRecording(false)
    }

    deinit {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        actions.setShortcutRecording(false)
    }

    func saveShortcuts() {
        stopShortcutRecording()
        guard shortcuts.isValid else {
            shortcutMessage = "Choose different shortcuts. Letters, numbers and Space need Command, Option or Control."
            return
        }
        let selected = shortcuts
        actions.update({ $0.setNative("shortcuts", selected.json) }, { [weak self] saved in
            self?.savedShortcuts = saved.shortcuts
            self?.shortcutMessage = saved.shortcuts == selected ? "Shortcuts saved. No restart needed." : "Could not save shortcuts."
        })
    }

    func refreshMeetingApps() {
        var apps = NSWorkspace.shared.runningApplications.compactMap { app -> MeetingApp? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier else { return nil }
            return MeetingApp(id: id, title: app.localizedName ?? id)
        }
        var seen = Set<String>()
        apps = apps.filter { seen.insert($0.id).inserted }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if !meetingApp.isEmpty && !apps.contains(where: { $0.id == meetingApp }) {
            apps.append(MeetingApp(id: meetingApp, title: meetingApp + " (not running)"))
        }
        meetingApps = [MeetingApp(id: "", title: "All system audio")] + apps
    }

    func chooseMeetingApp(_ id: String) {
        meetingApp = id
        actions.update({ $0.setNative("meeting_app_bundle_id", .string(id)) }, nil)
    }

    func openSystemAudioSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    func applyEngine() {
        let next = selection
        let restart = actions.restart
        applying = true
        applyError = ""
        saveWordsNow()
        actions.update({ next.save(in: &$0) }, { [weak self] saved in
            guard saved.transcription == next else {
                self?.applying = false
                self?.applyError = "Couldn’t save changes. Check the data folder and try again."
                return
            }
            restart()
        })
    }

    func refreshAPIKeyStatus() { hasSavedAPIKey = OpenAIKeychain.hasSavedKey() }

    func saveAPIKey() {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try OpenAIKeychain.save(apiKey)
            apiKey = ""
            refreshAPIKeyStatus()
            keyMessage = "API key saved. Its validity will be checked when you transcribe."
        } catch { keyMessage = "Could not save the API key in Keychain." }
    }

    func removeAPIKey() {
        do {
            try OpenAIKeychain.save("")
            apiKey = ""
            refreshAPIKeyStatus()
            keyMessage = "API key removed. OpenAI transcription needs a key."
        } catch { keyMessage = "Could not remove the API key from Keychain." }
    }

    func setHistory(_ on: Bool) {
        storageError = ""
        savesHistory = on
        if !on { keepRecordings = false }
        actions.update({ file in
            file.setNative("save_history", .bool(on))
            if !on { file.set("audio_recording_enabled", .bool(false)) }
        }, { [weak self] saved in
            if saved.savesHistory != on {
                self?.savesHistory = saved.savesHistory
                self?.keepRecordings = saved.audioRecordingEnabled
                self?.storageError = "Couldn’t update history. Check access to the data folder."
            }
        })
    }

    @Published var storageError = ""

    func setKeepRecordings(_ on: Bool) {
        storageError = ""
        keepRecordings = on
        actions.update({ $0.set("audio_recording_enabled", .bool(on)) }, { [weak self] saved in
            self?.keepRecordings = saved.audioRecordingEnabled
            if saved.audioRecordingEnabled != on { self?.storageError = "Couldn’t change audio retention. Check the data folder." }
        })
    }

    func setDrawOnScreen(_ on: Bool) {
        storageError = ""
        drawOnScreen = on
        actions.update({ $0.set("draw_on_screen_enabled", .bool(on)) }, { [weak self] saved in
            self?.drawOnScreen = saved.drawOnScreenEnabled
            if saved.drawOnScreenEnabled != on { self?.storageError = "Couldn’t change drawing. Check the data folder." }
        })
    }

    func setAccurateMarkers(_ accurate: Bool) {
        accurateMarkers = accurate
        let value = accurate ? SettingsFile.MarkerTimings.accurate : .rough
        actions.update({ $0.setNative("marker_timings", .string(value.rawValue)) }, nil)
    }

    /// Adds a word typed into the box, unless it's blank or already there.
    func addWord(_ text: String) {
        let word = PythonText.strip(text)
        guard !word.isEmpty, !words.contains(where: { $0.text == word }) else { return }
        words.append(Word(text: word))
    }

    func removeWord(_ id: UUID) {
        words.removeAll { $0.id == id }
        saveWordsSoon()
    }

    func addCorrection() -> UUID {
        let row = Correction(heard: "", typed: "")
        corrections.append(row)
        return row.id
    }

    func removeCorrection(_ id: UUID) {
        corrections.removeAll { $0.id == id }
        saveWordsSoon()
    }

    /// Typing saves half a second after the last key, rather than on every one.
    func saveWordsSoon() {
        pendingWordsSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveWordsNow() }
        pendingWordsSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    /// Writes the word list and corrections now, if anything's waiting (the window closing).
    func saveWordsNow() {
        guard let pending = pendingWordsSave else { return }
        pending.cancel()
        pendingWordsSave = nil
        let words = self.words.map(\.text)
        let corrections = self.corrections.map { (heard: $0.heard, typed: $0.typed) }
        let (baseWords, baseCorrections) = (savedWords, savedCorrections)
        actions.update({ file in
            file.applyVocabularyEdit(from: baseWords, to: words)
            file.applyCorrectionsEdit(from: baseCorrections, to: corrections)
        }, { [weak self] saved in
            guard let self else { return }
            let outside = saved.vocabularyWords != words.map(PythonText.strip).filter { !$0.isEmpty }
                || saved.correctionPairs.map(\.heard) != corrections.map { PythonText.strip($0.heard) }.filter { !$0.isEmpty }
            // Someone else changed the file too: show the merged lists, unless more typing
            // is already waiting to be saved.
            if outside && self.pendingWordsSave == nil {
                self.showLists(saved)
            } else {
                self.savedWords = saved.vocabularyWords
                self.savedCorrections = saved.correctionPairs
            }
        })
    }

    func grant(_ permission: Permission) {
        if permission == .pasteFromOtherApps && permission.state != "not_asked" {
            NSWorkspace.shared.open(permission.settingsURL)
        } else {
            permission.request()
        }
        refreshPermissions()
    }

    func openLog() { actions.openLog() }
    func openDataFolder() { actions.openDataFolder() }
    func restart() {
        saveWordsNow()
        let restart = actions.restart
        actions.update({ _ in }, { _ in restart() })
    }
}

struct SettingsView: View {
    static let size = NSSize(width: 764, height: 656)
    static let minimum = NSSize(width: 704, height: 468)
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(SettingsModel.Tab.allCases, id: \.self, selection: $model.tab) { tab in
                Label(tab.rawValue, systemImage: tab.symbol)
                    .badge(tab == .permissions ? model.permissions.filter { $0.permission.isRequired && !$0.satisfied }.count : 0)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 168, ideal: 190, max: 250)
            .safeAreaInset(edge: .bottom, alignment: .leading) {
                Button { model.tab = .transcription } label: {
                    Label(model.activeEngine.title, systemImage: model.activeEngine.provider == .openai ? "cloud" : "desktopcomputer")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Active transcription provider")
                .padding()
            }
        } detail: {
            Group {
                switch model.tab {
                case .general: GeneralSettings(model: model)
                case .shortcuts: ShortcutSettings(model: model)
                case .transcription: TranscriptionSettings(model: model)
                case .words: WordSettings(model: model)
                case .permissions: PermissionSettings(model: model)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(model.tab.rawValue)
            .navigationSubtitle(model.statusText)
        }
        .frame(minWidth: Self.minimum.width, minHeight: Self.minimum.height)
        .disabled(model.unreadableSettings)
        .safeAreaInset(edge: .top) {
            if model.unreadableSettings {
                HStack {
                    Label("Can’t read settings.json. Your file is unchanged. Repair it and reopen Settings to make changes.", systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Open Data Folder") { model.openDataFolder() }
                }
                .padding()
            }
        }
        .onChange(of: model.shortcutMessage) { announce(model.shortcutMessage) }
        .onChange(of: model.keyMessage) { announce(model.keyMessage) }
        .onChange(of: model.storageError) { announce(model.storageError) }
        .onChange(of: model.tab) {
            if model.recordingShortcut != nil { model.stopShortcutRecording() }
            model.apiKey = ""
        }
    }

    private func announce(_ message: String) {
        guard !message.isEmpty else { return }
        AccessibilityNotification.Announcement(message).post()
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: SettingsModel
    @State private var confirmRestart = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { model.dictationOn }, set: model.setDictationOn)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Dictation").fontWeight(.medium)
                        Text("Hold \(model.savedShortcuts.microphoneTitle) to speak. Release to paste.")
                            .foregroundStyle(.secondary).font(.callout)
                    }
                }
                .disabled(!model.canToggleDictation)
                Picker("Microphone", selection: Binding(get: { model.microphone }, set: model.chooseMicrophone)) {
                    ForEach(model.microphones) { Text($0.title).tag($0.name) }
                }
            }
            Section {
                Picker("Source", selection: Binding(get: { model.meetingApp }, set: model.chooseMeetingApp)) {
                    ForEach(model.meetingApps) { Text($0.title).tag($0.id) }
                }
                HStack {
                    Button("Refresh Apps") { model.refreshMeetingApps() }
                    Spacer()
                    Button("System Audio Settings…") { model.openSystemAudioSettings() }
                }
            } header: { Text("Meeting audio") } footer: {
                Text("Hold \(model.savedShortcuts.meeting.title) to transcribe playback. All system audio includes notifications. A browser can include other tabs.")
            }
            Section {
                Toggle("Save new dictations in History", isOn: Binding(get: { model.savesHistory }, set: model.setHistory))
                if model.savesHistory {
                    Toggle("Keep audio for 30 days", isOn: Binding(get: { model.keepRecordings }, set: model.setKeepRecordings))
                }
                if !model.storageError.isEmpty { Text(model.storageError) }
                Toggle("Draw on screen", isOn: Binding(get: { model.drawOnScreen }, set: model.setDrawOnScreen))
                if model.drawOnScreen {
                    Picker("Marker timing", selection: Binding(get: { model.accurateMarkers }, set: model.setAccurateMarkers)) {
                        Text("Accurate").tag(true)
                        Text("Rough").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .help("Accurate timing uses about 1 GB of extra memory for five minutes after drawing.")
                }
            } header: { Text("Storage and drawing") } footer: {
                Text("Turning off History stops saving new text and audio. Drawing saves marked screenshots separately for 7 days.")
            }
            Section {
                HStack {
                    Button("Open Data Folder") { model.openDataFolder() }
                    Button("Open Log") { model.openLog() }
                    Spacer()
                    Button("Restart…") { confirmRestart = true }
                }
            } footer: {
                Text("Voice Type Native \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
            }
        }
        .confirmationDialog("Restart Voice Type Native?", isPresented: $confirmRestart) {
            Button("Restart") { model.restart() }
        } message: { Text("Voice Type will finish the current dictation first.") }
    }
}

private struct ShortcutSettings: View {
    @ObservedObject var model: SettingsModel
    @State private var reset = false

    var body: some View {
        Form {
            Section {
                shortcut("Microphone", meeting: false)
                shortcut("Meeting audio", meeting: true)
                Toggle("Also use Right Control for microphone", isOn: $model.shortcuts.rightControl)
            } header: { Text("Hold to record, release to paste") }
            footer: { Text("Use a function key or combine a key with Command, Option or Control. On a MacBook you may need Fn with a function key.") }
            Section {
                if model.recordingShortcut != nil {
                    Button("Cancel Recording") { model.stopShortcutRecording() }
                } else {
                    HStack {
                        Button("Restore Defaults…") { reset = true }
                        Spacer()
                        if model.shortcuts != model.savedShortcuts {
                            Button("Revert") { model.shortcuts = model.savedShortcuts; model.shortcutMessage = "" }
                            Button("Save Shortcuts") { model.saveShortcuts() }.buttonStyle(.borderedProminent)
                        }
                    }
                }
                if !model.shortcutMessage.isEmpty { Text(model.shortcutMessage) }
                if model.shortcuts != model.savedShortcuts {
                    Label("Unsaved changes. Current keys are \(model.savedShortcuts.microphoneTitle) and \(model.savedShortcuts.meeting.title).", systemImage: "info.circle")
                }
            }
        }
        .confirmationDialog("Restore default shortcuts?", isPresented: $reset) {
            Button("Use F12, Right Control and F11") { model.shortcuts = .defaults; model.saveShortcuts() }
        }
    }

    private func shortcut(_ title: String, meeting: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(meeting ? model.shortcuts.meeting.title : model.shortcuts.microphone.title)
                .monospaced().padding(.horizontal, 7).padding(.vertical, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            Button(model.recordingShortcut == meeting ? "Listening…" : "Record Shortcut") { model.beginShortcutRecording(meeting: meeting) }
                .disabled(model.recordingShortcut != nil)
                .accessibilityLabel(model.recordingShortcut == meeting ? "Listening for \(title) shortcut" : "Record \(title) shortcut")
        }
    }
}

private struct TranscriptionSettings: View {
    @ObservedObject var model: SettingsModel
    @State private var confirmUpload = false
    @State private var confirmRemoval = false

    var body: some View {
        Form {
            Section {
                Label("Active now · \(model.activeEngine.title)", systemImage: model.activeEngine.provider == .openai ? "cloud" : "desktopcomputer")
                    .fontWeight(.medium)
                Picker("Provider", selection: $model.selection.provider) {
                    Text("Whisper on this Mac").tag(SettingsFile.TranscriptionProvider.whisper)
                    Text("OpenAI (optional)").tag(SettingsFile.TranscriptionProvider.openai)
                }
                Picker("Spoken language", selection: $model.selection.language) {
                    ForEach(DictationLanguage.allCases, id: \.self) { language in
                        if language != .bilingual || model.selection.provider == .openai {
                            Text(language.title).tag(language)
                        }
                    }
                }
            } footer: {
                if model.selection.provider == .whisper {
                    Text("Whisper large-v3-turbo runs offline on Apple Silicon with live previews. Automatic detection chooses one language per clip. Live previews pause if your Mac gets too hot.")
                } else {
                    Text("GPT Live Transcribe sends microphone or meeting audio and vocabulary to OpenAI after release. Requires internet and a paid API account. No live preview. History and recovery stay local.")
                }
            }
            if model.selection.provider == .openai { keySection }
            if model.missingModel && model.selection.provider == .whisper {
                Section("Restore Whisper") {
                    Text("Run the installer again or put ggml-large-v3-turbo-q8_0.bin in the models folder inside the data folder. Voice Type retries automatically.")
                    Button("Open Data Folder") { model.openDataFolder() }
                }
            }
            if model.selection != model.activeEngine {
                Section {
                    HStack {
                        Button("Revert") { model.selection = model.activeEngine }
                        Spacer()
                        Button(model.selection.provider == .openai ? "Enable OpenAI…" : "Apply and Restart") {
                            if model.selection.provider == .openai { confirmUpload = true } else { model.applyEngine() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.selection.provider == .openai && (model.hasSavedAPIKey != true || !model.apiKey.isEmpty))
                    }
                    if !model.applyError.isEmpty { Text(model.applyError) }
                } footer: {
                    Text("Changes take effect after restart. Voice Type finishes any current dictation first.")
                }
            }
        }
        .disabled(model.applying)
        .onChange(of: model.selection.provider) {
            if model.selection.provider == .whisper && model.selection.language == .bilingual { model.selection.language = .automatic }
            model.apiKey = ""
            model.keyMessage = ""
        }
        .confirmationDialog("Send dictation audio to OpenAI?", isPresented: $confirmUpload, titleVisibility: .visible) {
            Button("Enable OpenAI and Restart") { model.applyEngine() }
        } message: {
            Text("Future microphone and meeting clips and your vocabulary will be sent to OpenAI for paid transcription. You can switch back to Whisper at any time.")
        }
    }

    private var keySection: some View {
        Section("OpenAI API key") {
            if model.hasSavedAPIKey == true { Label("Saved in Keychain · Unverified", systemImage: "key") }
            else if model.hasSavedAPIKey == false { Text("No key saved") }
            else { Text("Couldn’t check Keychain") }
            SecureField("API key", text: $model.apiKey, prompt: Text("Enter a key"))
            HStack {
                Button(model.hasSavedAPIKey == true ? "Replace Key" : "Save API Key") { model.saveAPIKey() }
                    .disabled(model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if model.hasSavedAPIKey == true {
                    Button("Remove Key…", role: .destructive) { confirmRemoval = true }
                }
            }
            if !model.keyMessage.isEmpty { Text(model.keyMessage).font(.callout) }
        }
        .onAppear { model.refreshAPIKeyStatus() }
        .confirmationDialog("Remove the saved API key?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Remove Key", role: .destructive) { model.removeAPIKey() }
        } message: { Text("OpenAI dictation will need another key. Local Whisper works without a key.") }
    }
}

private struct WordSettings: View {
    @ObservedObject var model: SettingsModel
    @FocusState private var focused: UUID?
    @State private var newWord = ""

    private func addWord() {
        model.addWord(newWord)
        newWord = ""
    }

    var body: some View {
        Form {
            Section {
                if !model.words.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(model.words) { word in
                            WordChip(text: word.text) { model.removeWord(word.id) }
                        }
                    }
                    .padding(.vertical, 2)
                }
                HStack {
                    TextField("Add a word", text: $newWord, prompt: Text("Add a word or name"))
                        .labelsHidden()
                        .onSubmit { addWord() }
                    Button("Add") { addWord() }.disabled(PythonText.strip(newWord).isEmpty)
                }
            } header: {
                HStack(spacing: 4) {
                    Text("Words to listen for")
                    InfoButton(text: "These names and terms help the active model recognize your vocabulary. Changes apply to the next dictation.")
                }
            }
            Section {
                if model.corrections.isEmpty {
                    Text("Replace a phrase after transcription. For example, change “voice type” to “Voice Type”.")
                        .foregroundStyle(.secondary)
                }
                ForEach($model.corrections) { $row in
                    HStack {
                        TextField("Heard", text: $row.heard, prompt: Text("Heard"))
                            .labelsHidden()
                            .focused($focused, equals: row.id)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("Typed", text: $row.typed, prompt: Text("Typed"))
                            .labelsHidden()
                        RemoveButton { model.removeCorrection(row.id) }
                    }
                }
                Button { focused = model.addCorrection() } label: { Label("Add Correction", systemImage: "plus") }
                    .buttonStyle(.borderless)
            } header: {
                HStack(spacing: 4) {
                    Text("Corrections")
                    InfoButton(text: "After every dictation, each word or phrase on the left is replaced with the one on the right: whole words, in any case, in this order.")
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: model.words) { model.saveWordsSoon() }
        .onChange(of: model.corrections) { model.saveWordsSoon() }
    }
}

/// One word in the list, with an x to take it out.
private struct WordChip: View {
    let text: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1).truncationMode(.middle).help(text)
            Button(action: remove) { Image(systemName: "xmark").font(.caption2.weight(.semibold)) }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Remove \(text)")
                .help("Remove \(text)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .padding(.vertical, 3)
        .background(.quaternary, in: Capsule())
    }
}

/// Lays its views out in rows, wrapping like words in a paragraph.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var items: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if !row.items.isEmpty && row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

private struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Remove correction")
            .help("Remove correction")
    }
}

private struct PermissionSettings: View {
    @ObservedObject var model: SettingsModel
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let required = model.permissions.filter { $0.permission.isRequired }
        let count = required.filter(\.satisfied).count
        Form {
            Section {
                ForEach(required) { permissionRow($0) }
            } header: {
                Text(count == required.count ? "All required permissions granted" : "Set up dictation · \(count) of \(required.count) granted")
            } footer: {
                if count == required.count {
                    Text("Focus a text field, hold \(model.savedShortcuts.microphoneTitle), speak and release to paste.")
                } else {
                    Text("Switch on Voice Type Native in System Settings. If it’s missing, use + to add it from your Applications folder.")
                }
            }
            Section {
                ForEach(model.permissions.filter { !$0.permission.isRequired }) { permissionRow($0) }
                HStack {
                    Label("Meeting audio", systemImage: "speaker.wave.2")
                    Spacer()
                    Button("Open System Settings") { model.openSystemAudioSettings() }
                }
            } header: { Text("Optional") } footer: {
                Text("macOS asks for System Audio Recording on first use. Restart Voice Type after enabling Screen Recording for drawing.")
            }
        }
        .onReceive(tick) { _ in model.refreshPermissions() }
    }

    private func permissionRow(_ row: SettingsModel.PermissionRow) -> some View {
        HStack(spacing: 8) {
            Image(systemName: row.state == "allowed" ? "checkmark.circle.fill" : row.permission.isRequired ? "exclamationmark.circle" : "circle")
                .foregroundStyle(row.state == "allowed" ? Color.green : row.permission.isRequired ? Color.orange : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.permission.title).fontWeight(.medium)
                Text(row.permission.why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if row.state == "allowed" {
                Text(row.stateText).foregroundStyle(.secondary)
            } else {
                Button(row.buttonTitle) { model.grant(row.permission) }
                    .accessibilityLabel("\(row.permission.title), \(row.stateText). \(row.buttonTitle)")
            }
        }
    }
}
