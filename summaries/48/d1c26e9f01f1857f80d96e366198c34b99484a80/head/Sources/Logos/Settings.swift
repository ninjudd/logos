import AppKit
import SwiftUI

/// Writes single settings into config.json. Every other key stays as it is,
/// including ones Logos doesn't know, so hand-written settings survive.
enum ConfigFile {
    static func set(_ value: Any, at path: [String], in url: URL = Paths.config) throws {
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url), !data.isEmpty {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw LogosError("config.json isn't valid JSON, so Logos won't overwrite it. Fix it in a text editor first.")
            }
            root = object
        }
        root = setting(value, at: path[...], in: root)
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
        // The file holds API keys.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func setting(_ value: Any, at path: ArraySlice<String>, in dict: [String: Any]) -> [String: Any] {
        guard let key = path.first else { return dict }
        var dict = dict
        dict[key] = path.count == 1 ? value : setting(value, at: path.dropFirst(), in: dict[key] as? [String: Any] ?? [:])
        return dict
    }
}

/// The tabs of the Logos window.
enum MainTab: Hashable {
    case config, prompt, dictionary, history
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var tab = MainTab.config
    @Published var config = Config()
    @Published var prompt = ""
    @Published var dictionary = ""
    @Published var error: String?
    /// The newest dictations in history.jsonl, newest first.
    @Published var history: [History.Record] = []
    /// How many dictations history.jsonl holds, which can be more than `history` lists.
    @Published var historyTotal = 0
    /// Tells the app whether a new hotkey is being recorded.
    var setRecording: (Bool) -> Void = { _ in }
    private var pendingSaves: [String: Task<Void, Never>] = [:]

    /// Reads config, the prompt, the dictionary, and history again, so edits
    /// made elsewhere show up.
    func reload() {
        config = ConfigStore.shared.current
        error = ConfigStore.shared.lastError
        prompt = (try? String(contentsOf: Paths.prompt, encoding: .utf8)) ?? DefaultPrompt.text
        dictionary = (try? String(contentsOf: Paths.dictionary, encoding: .utf8)) ?? Vocabulary.defaultText
        reloadHistory()
    }

    func reloadHistory() {
        (history, historyTotal) = History.recent()
    }

    /// A binding to one setting that saves it to config.json shortly after it changes.
    func binding<T>(_ keyPath: WritableKeyPath<Config, T>, _ path: [String],
                    json: @escaping (T) -> Any = { $0 }) -> Binding<T> {
        Binding(
            get: { self.config[keyPath: keyPath] },
            set: { value in
                self.config[keyPath: keyPath] = value
                self.save(path.joined(separator: ".")) { try ConfigFile.set(json(value), at: path) }
            })
    }

    func key(_ provider: String) -> Binding<String> {
        Binding(
            get: { self.config.keys[provider] ?? "" },
            set: { value in
                self.config.keys[provider] = value
                self.save("keys.\(provider)") { try ConfigFile.set(value, at: ["keys", provider]) }
            })
    }

    var promptText: Binding<String> {
        Binding(get: { self.prompt }, set: { text in
            self.prompt = text
            self.save("prompt") { try text.write(to: Paths.prompt, atomically: true, encoding: .utf8) }
        })
    }

    var dictionaryText: Binding<String> {
        Binding(get: { self.dictionary }, set: { text in
            self.dictionary = text
            self.save("dictionary") { try text.write(to: Paths.dictionary, atomically: true, encoding: .utf8) }
        })
    }

    /// Saves after typing pauses, so a burst of keystrokes writes the file once.
    private func save(_ id: String, _ write: @escaping () throws -> Void) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            do {
                try write()
                self.error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

struct MainView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TabView(selection: $model.tab) {
            ConfigTab(model: model).tabItem { Label("Config", systemImage: "gearshape") }.tag(MainTab.config)
            TextFileTab(
                text: model.promptText,
                help: "The cleanup prompt. {{app}} becomes the app you're dictating into, and {{dictionary}} the words in your dictionary. With {{transcript}}, the whole prompt is sent as one message with the transcript in that spot.",
                file: Paths.prompt,
                status: nil
            ).tabItem { Label("Prompt", systemImage: "text.bubble") }.tag(MainTab.prompt)
            TextFileTab(
                text: model.dictionaryText,
                help: "Words and names to transcribe and spell exactly, one per line. Context chooses their letter case; to say how, add a note after \": \", such as  logos: \"Logos\" for the app, \"logos\" for the command. Lines starting with # are ignored.",
                file: Paths.dictionary,
                status: "\(Vocabulary.parse(model.dictionary).count) words"
            ).tabItem { Label("Dictionary", systemImage: "character.book.closed") }.tag(MainTab.dictionary)
            HistoryTab(model: model).tabItem { Label("History", systemImage: "clock") }.tag(MainTab.history)
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 520)
    }
}

private struct ConfigTab: View {
    @ObservedObject var model: SettingsModel

    private static let transcriptionModels = [
        "apple", "apple/dictation", "openai/gpt-transcribe", "elevenlabs/scribe_v3",
        "groq/whisper-large-v3-turbo",
    ]
    private static let cleanupModels = [
        "anthropic/claude-opus-5-5", "anthropic/claude-sonnet-5-5", "anthropic/claude-haiku-5-5",
    ]
    private static let efforts = ["", "low", "medium", "high", "xhigh", "max"]

    var body: some View {
        Form {
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Section("Dictation") {
                ShortcutField(hotkey: model.binding(\.hotkey, ["hotkey"]) { $0.spec },
                              setRecording: model.setRecording)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Double-tap the hotkey to record hands-free",
                           isOn: model.binding(\.doubleTapHandsFree, ["doubleTapHandsFree"]))
                    Text("Double-tap to record without holding, and tap once to paste. Click the X on the recording, or press Esc, to cancel it.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                MicrophonePicker(selection: model.binding(\.inputDevice, ["inputDevice"]))
                TextField("Shortest hold, in seconds", value: model.binding(\.minHoldSeconds, ["minHoldSeconds"]),
                          format: .number)
                TextField("Silence below, in dBFS", value: model.binding(\.silenceThresholdDB, ["silenceThresholdDB"]),
                          format: .number)
                Toggle("Add a space after each paste", isOn: model.binding(\.trailingSpace, ["trailingSpace"]))
                Toggle("Put the clipboard back after pasting", isOn: model.binding(\.restoreClipboard, ["restoreClipboard"]))
                Toggle("Show a card when there's no text field", isOn: model.binding(\.showWhenNoTextField, ["showWhenNoTextField"]))
                Toggle("Keep a history of dictations", isOn: model.binding(\.saveHistory, ["saveHistory"]))
            }
            Section("Transcription") {
                ModelField(title: "Model", value: model.binding(\.transcription.model, ["transcription", "model"]),
                           suggestions: Self.transcriptionModels)
                TextField("Language", text: model.binding(\.transcription.locale, ["transcription", "locale"]))
                TextField("Hint for API models", text: model.binding(\.transcription.prompt, ["transcription", "prompt"]))
            }
            Section("Cleanup") {
                Toggle("Clean up transcripts", isOn: model.binding(\.cleanup.enabled, ["cleanup", "enabled"]))
                Toggle("Send the text around the cursor to the cleanup model",
                       isOn: model.binding(\.readCursorContext, ["readCursorContext"]))
                ContactsToggle(isOn: model.binding(\.useContacts, ["useContacts"]))
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Include my email addresses", isOn: model.binding(\.includeMyEmails, ["includeMyEmails"]))
                    Text("When you mention mail or an address, the cleanup model gets your addresses: the ones on your card in Contacts, when contacts are on, and any below.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                EmailsField(addresses: model.binding(\.myEmails, ["myEmails"]))
                    .disabled(!model.config.includeMyEmails)
                ModelField(title: "Model", value: model.binding(\.cleanup.model, ["cleanup", "model"]),
                           suggestions: Self.cleanupModels)
                Picker("Effort (Anthropic)", selection: model.binding(\.cleanup.effort, ["cleanup", "effort"])) {
                    ForEach(Self.efforts, id: \.self) { Text($0.isEmpty ? "Model default" : $0).tag($0) }
                }
                TextField("Most tokens in a reply", value: model.binding(\.cleanup.maxTokens, ["cleanup", "maxTokens"]),
                          format: .number)
            }
            Section("Updates") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Check for updates automatically", isOn: model.binding(\.checkForUpdates, ["checkForUpdates"]))
                    Text("Logos asks GitHub for the newest release at most once a day. Check for Updates… in the menu works either way.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("API keys") {
                ForEach(providers, id: \.self) { provider in
                    SecureField(provider, text: model.key(provider))
                }
            }
            Section {
                HStack {
                    Text("Providers, extra request settings, and apps that always paste live in config.json.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open config.json") { NSWorkspace.shared.open(Paths.config) }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// The common providers, plus any others the config has a key for.
    private var providers: [String] {
        let common = ["anthropic", "openai", "groq", "elevenlabs", "openrouter"]
        return common + model.config.keys.keys.filter { !common.contains($0) }.sorted()
    }
}

/// Turns contact matching on or off, asking for Contacts access when it's turned on.
private struct ContactsToggle: View {
    @Binding var isOn: Bool
    @State private var denied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Use my contacts for names", isOn: Binding(
                get: { isOn },
                set: { on in
                    isOn = on
                    guard on else {
                        ContactsIndex.shared.disable()
                        return
                    }
                    Task { @MainActor in
                        denied = !(await ContactsIndex.shared.enable())
                        if denied { isOn = false }
                    }
                }))
            // Access can be turned off in System Settings while the toggle is on.
            if denied || (isOn && ContactsIndex.isDenied) {
                Text("Logos doesn't have Contacts access. Turn on Logos in System Settings → Privacy & Security → Contacts, then try again.")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Logos matches each dictation against your contacts on your Mac. Only the names of people it seems to mention go to the cleanup model, never their email addresses.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// More email addresses of yours, typed as a list. It keeps its own text, so a
/// trailing comma survives while you type the next address.
private struct EmailsField: View {
    @Binding var addresses: [String]
    @State private var text = ""

    var body: some View {
        TextField("Other email addresses", text: $text, prompt: Text("you@example.com, you@work.example"))
            .onAppear { text = addresses.joined(separator: ", ") }
            .onChange(of: text) { _, new in
                let parsed = People.parseEmails(new)
                if parsed != addresses { addresses = parsed }
            }
    }
}

/// Chooses the microphone. Logos switches only when you pick one here, not when
/// macOS changes its default input.
private struct MicrophonePicker: View {
    @Binding var selection: String
    @State private var devices: [AudioInput.Device] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Microphone", selection: $selection) {
                Text("Built-in microphone (recommended)").tag(AudioInput.builtIn)
                Text("System default input").tag(AudioInput.systemDefault)
                Divider()
                ForEach(devices.filter { !$0.isBuiltIn }, id: \.uid) { device in
                    Text(device.isBluetooth ? "\(device.name) (Bluetooth; lags)" : device.name).tag(device.uid)
                }
                if isDisconnected {
                    Text("Not connected; using the built-in microphone").tag(selection)
                }
            }
            if usesBluetooth {
                Label(AudioInput.bluetoothWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Text("Logos keeps using this microphone when macOS switches its default input, such as when you plug in an audio interface.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { devices = AudioInput.devices() }
    }

    /// Whether this choice records from a Bluetooth microphone, such as when
    /// "System default input" is chosen and macOS's default input is AirPods.
    private var usesBluetooth: Bool {
        AudioInput.recordingDevice(for: selection, among: devices)?.isBluetooth ?? false
    }

    private var isDisconnected: Bool {
        ![AudioInput.builtIn, AudioInput.systemDefault].contains(selection) && !devices.contains { $0.uid == selection }
    }
}

/// Shows the hotkey, records a new one when clicked, and offers common choices.
private struct ShortcutField: View {
    @Binding var hotkey: Hotkey
    let setRecording: (Bool) -> Void
    @State private var recording = false
    @State private var monitor: Any?
    @State private var pendingModifier: Hotkey.Modifier?

    private static let presets = ["option", "rightOption", "rightCommand", "fn", "f13"].compactMap(Hotkey.init)

    // Virtual key codes of the modifier keys, which identify the side pressed.
    private static let modifierKeys: [UInt16: Hotkey.Modifier] = [
        54: .rightCommand, 55: .leftCommand, 56: .leftShift, 60: .rightShift,
        58: .leftOption, 61: .rightOption, 59: .leftControl, 62: .rightControl, 63: .fn,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Hold to dictate")
                Spacer()
                Button(recording ? "Press a key…" : hotkey.description) { recording ? stop() : start() }
                Menu {
                    ForEach(Self.presets, id: \.spec) { preset in
                        Button(preset.description) { hotkey = preset }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            if recording {
                Text("Press the key or combination to hold. A modifier counts when you press and release it alone. Esc cancels.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if hotkey.typesText {
                Text("\(hotkey.description) types text, so it won't type anywhere while Logos runs.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        pendingModifier = nil
        setRecording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            record(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { setRecording(false) }
        recording = false
    }

    private func record(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            let modifiers = event.modifierFlags.intersection(Hotkey.comboModifiers)
            if event.keyCode == Keys.escape && modifiers.isEmpty {
                stop()
                return
            }
            hotkey = Hotkey(kind: .key(code: event.keyCode, modifiers: modifiers))
            stop()
        case .flagsChanged:
            let held = [NSEvent.ModifierFlags.command, .control, .option, .shift, .function]
                .filter { event.modifierFlags.contains($0) }.count
            if held == 0, let modifier = pendingModifier {
                hotkey = Hotkey(kind: .modifier(modifier))
                stop()
            } else if held == 1, pendingModifier == nil, let modifier = Self.modifierKeys[event.keyCode] {
                pendingModifier = modifier
            } else if held > 1 {
                // Becoming a combination; wait for its key.
                pendingModifier = nil
            }
        default:
            break
        }
    }
}

/// A text field for a "provider/model" string, with a menu of common choices.
private struct ModelField: View {
    let title: String
    @Binding var value: String
    let suggestions: [String]

    var body: some View {
        HStack {
            TextField(title, text: $value)
            Menu {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { value = suggestion }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

/// An editor for a whole text file, saved as you type.
private struct TextFileTab: View {
    @Binding var text: String
    let help: String
    let file: URL
    let status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(help).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
            HStack {
                Text(["Saved automatically", status].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
            .font(.callout)
        }
        .padding(4)
    }
}

/// Logos's window, with its settings and history, created the first time it's opened.
@MainActor
final class MainWindowController {
    private let model = SettingsModel()

    /// Pauses `hotkey` while the Config tab records a new one, so pressing the old
    /// hotkey doesn't start a dictation.
    init(hotkey: HotkeyMonitor) {
        model.setRecording = { hotkey.isSuspended = $0 }
    }
    private var window: NSWindow?

    /// Shows a setting that changed outside the window, such as from the menu.
    func refresh<T>(_ keyPath: WritableKeyPath<Config, T>) {
        model.config[keyPath: keyPath] = ConfigStore.shared.current[keyPath: keyPath]
    }

    /// Brings the window forward, on `tab` when one is given.
    func show(tab: MainTab? = nil) {
        model.reload()
        if let tab { model.tab = tab }
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: MainView(model: model)))
            window.title = "Logos"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 640, height: 600))
            window.isReleasedWhenClosed = false
            window.center()
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { _ in
                MainActor.assumeIsolated { _ = NSApp.setActivationPolicy(.accessory) }
            }
            self.window = window
        }
        // Logos runs without a Dock icon, and macOS can refuse to bring such
        // an app forward, which leaves the window behind the app in front. While
        // the window is open, Logos takes a Dock icon and a place in Cmd-Tab so
        // the window comes to the front and stays easy to find.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}
