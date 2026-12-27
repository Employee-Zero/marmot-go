import SwiftUI
import AppKit
import Carbon
import QuickLookUI
import OmniKit
import OmniLink

struct Chord: Codable, Equatable {
    let code: UInt32
    let mods: UInt32
    let title: String
    static let preferred = Chord(code: 49, mods: UInt32(optionKey), title: ("⌥ " + BrowserText.ui("Space")))
    static let alternate = Chord(code: 49, mods: UInt32(controlKey | optionKey), title: ("⌃⌥ " + BrowserText.ui("Space")))
    static func read(_ e: NSEvent) -> Chord? {
        let flags = e.modifierFlags
        var mask = 0, glyphs = ""
        for (flag, bit, glyph) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"),
                                    (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] where flags.contains(flag) {
            mask |= bit
            glyphs += glyph
        }
        guard mask & (controlKey | optionKey | cmdKey) != 0,
              let key = e.charactersIgnoringModifiers?.uppercased(), !key.isEmpty,
              e.keyCode == 49 || key.allSatisfy({ $0.isLetter || $0.isNumber || $0.isPunctuation }) else { return nil }
        return Chord(code: UInt32(e.keyCode), mods: UInt32(mask), title: glyphs + (e.keyCode == 49 ? (" " + BrowserText.ui("Space")) : key))
    }
}

@MainActor
final class QuickSearch: ObservableObject {
    static let shared = QuickSearch()
    private let defaultsKey = "local.quickSearch.chord"
    private var active: Chord?
    private var hot: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private weak var model: AppModel?
    private var panel: SearchPanel?
    private var ticket: UInt32 = 0
    @Published var title = BrowserText.ui("Off")
    @Published var message = ""
    @Published var query = ""
    @Published var pending = false
    @Published private(set) var hits: [SearchHit] = []
    @Published var choice = ""
    var visible: Bool { panel?.isVisible == true }
    @Published var preview = false
    @Published var webExpanded = false
    func toggleWeb() {
        webExpanded.toggle()
        preview = false
        choice = webExpanded ? (rows.first { $0.section == "Search web" }?.id ?? "") : ""
    }
    func focusInput() { panel?.focusInput() }
    private var debounce: Task<Void,Never>?

    func install(_ model: AppModel) {
        self.model = model
        guard handler == nil, !AppModel.isolatedByLaunchArgument else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x4F4D4E49 else { return OSStatus(eventNotHandledErr) }
            let token = key.id
            Task { @MainActor in
                let target = QuickSearch.shared
                if target.ticket == token, target.hot != nil { target.toggle() }
                else { Launcher.shared.fire(token) }
            }
            return noErr
        }, 1, &type, nil, &handler)
        guard status == noErr else { message = BrowserText.label("无法启用快捷键（\(status)）。","Shortcut handler unavailable (\(status))."); return }
        if let data = UserDefaults.standard.data(forKey: defaultsKey) {
            if let chord = try? JSONDecoder().decode(Chord.self, from: data) { bind(chord) }
        } else if !bind(.preferred) { bind(.alternate) }
        Launcher.shared.start()
    }

    @discardableResult private func bind(_ key: Chord) -> Bool {
        if key == active { message = ""; return true }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4F4D4E49, id: ticket &+ 1)
        var status = RegisterEventHotKey(key.code, key.mods, id, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
        // macOS may reserve exclusive registration for the disabled Spotlight shortcut.
        // Don't override an enabled system binding. Keep the previous key if registration fails.
        if status == OSStatus(eventHotKeyExistsErr), key.code == 49, key.mods == UInt32(cmdKey) {
            var symbolic: Unmanaged<CFArray>?
            if CopySymbolicHotKeys(&symbolic) == noErr,
               let rows = symbolic?.takeRetainedValue() as? [[String:Any]],
               rows.contains(where: {
                   $0[kHISymbolicHotKeyCode as String] as? Int == 49 &&
                   $0[kHISymbolicHotKeyModifiers as String] as? Int == cmdKey &&
                   $0[kHISymbolicHotKeyEnabled as String] as? Bool == false
               }) {
                status = RegisterEventHotKey(key.code, key.mods, id, GetApplicationEventTarget(), 0, &ref)
            }
        }
        guard status == noErr, let ref else { message = BrowserText.ui("Shortcut unavailable or already in use. Choose another."); return false }
        if let hot { UnregisterEventHotKey(hot) }
        ticket = id.id
        hot = ref
        active = key
        title = key.title
        message = ""
        UserDefaults.standard.set(try? JSONEncoder().encode(key), forKey: defaultsKey)
        return true
    }
    func record(_ event: NSEvent) {
        guard let key = Chord.read(event) else { message = BrowserText.ui("Use Control, Option or Command with Space or a character."); return }
        bind(key)
    }
    func disable() {
        if let hot { UnregisterEventHotKey(hot) }
        hot = nil
        active = nil
        title = BrowserText.ui("Off")
        message = ""
        UserDefaults.standard.set(Data(), forKey: defaultsKey)
    }
    func toggle() {
        guard let model else { return }
        if panel?.isVisible == true { dismiss(); return }
        if panel == nil {
            let p = SearchPanel(contentRect: NSRect(x: 0, y: 0, width: 780, height: 56),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            p.hasShadow = true
            p.isOpaque = false
            p.backgroundColor = .clear
            let host = NSHostingView(rootView: QuickPalette(controller: self, model: model))
            host.sizingOptions = []
            p.contentView = host
            panel = p
        }
        guard let p = panel else { return }
        Launcher.shared.refresh()
        preview = false
        choice = ""
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let r = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: r.midX - p.frame.width / 2, y: r.maxY - min(r.height * 0.16, max(0,r.height - 480)) - p.frame.height))
        }
        p.makeKeyAndOrderFront(nil)
        if !query.isEmpty { update(query) }
        p.focusInput(selectAll: true)
    }
    func dismiss() {
        debounce?.cancel()
        hits = []
        pending = false
        preview = false
        panel?.orderOut(nil)
    }
    func update(_ text: String) {
        debounce?.cancel()
        choice = ""
        preview = false
        hits = []
        webExpanded = false
        query = text
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        DispatchQueue.main.async {
            guard let panel = self.panel, self.query == text else { return }
            let h: CGFloat = q.isEmpty ? 56 : 480
            if panel.frame.height != h {
                var frame = panel.frame
                frame.origin.y = frame.maxY - h
                frame.size.height = h
                panel.setFrame(frame,display:true)
            }
        }
        pending = !q.isEmpty
        guard pending else { return }
        if let first = rows.first, case .web(let site,_) = first.action,
           first.section == "Websites", site.alias.lowercased() == q.split(separator: " ").first?.lowercased() {
            pending = false
            return
        }
        debounce = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let model else { return }
            await model.paletteResults(q) { results in
                guard !Task.isCancelled, self.query == text else { return }
                self.hits = results
            }
            if !Task.isCancelled { pending = false }
        }
    }
    var current: QuickRow? {
        let all = rows
        return all.first { $0.id == choice } ?? all.first
    }
    func handoff() {
        guard let model else { return }
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var path: String?
        if case .file(let hit) = current?.action { path = hit.path }
        dismiss()
        model.acceptPaletteSearch(raw,selecting:path)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else { AppDelegate.showMainWindow() }
    }
    func open(reveal: Bool = false) {
        guard let row = current, let model else { return }
        switch row.action {
        case .file(let hit):
            dismiss()
            if reveal { PhotoActions.reveal(hit.path) }
            else if RemotePath.isRemote(hit.path) {
                Task {
                    if let url = try? await RemoteFiles.shared.fetch(hit.path) {
                        OpenAtHit.open(url.path, locator:hit.locator, snippet:hit.snippet)
                    }
                }
            } else if ResultPath.isShot(hit.path) {
                Task {
                    if let url = await Task.detached(priority:.userInitiated, operation:{ ShotActions.file(hit.path) }).value {
                        NSWorkspace.shared.openAsync(url)
                    }
                }
            } else {
                CloudStatus.watchDownload(hit.path)
                OpenAtHit.open(hit.path, locator:hit.locator, snippet:hit.snippet)
            }
        case .web(let site,let words):
            guard !reveal, row.section != "Search web" || !choice.isEmpty else { return }
            dismiss()
            site.open(words)
        case .app(let app):
            dismiss()
            if reveal { model.revealInOmni([app.id]) }
            else { NSWorkspace.shared.openApplication(at: app.url,configuration:.init()) }
        case .setting(let setting):
            guard !reveal else { return }
            dismiss()
            NSWorkspace.shared.openAsync(setting.url)
        }
    }
    func handle(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command,.control,.option,.shift])
        switch e.keyCode {
        case 53: if preview { preview = false } else { dismiss() }
        case 125 where mods.isEmpty, 126 where mods.isEmpty:
            let all = rows
            guard !all.isEmpty else { return true }
            let i = all.firstIndex { $0.id == choice } ?? (e.keyCode == 125 && all.first?.section != "Search web" ? 0 : 1)
            let target = all[max(0,min(all.count-1,i + (e.keyCode == 125 ? 1 : -1)))]
            choice = target.id
            if target.path == nil { preview = false }
        case 36,76:
            if mods == .shift { handoff() }
            else if mods.isEmpty || mods == .command { open(reveal:mods == .command) }
            else { return false }
        case 48:
            guard case .web(let site,_) = current?.action, !site.search.isEmpty else { return false }
            update(site.alias + " ")
        case 49 where mods.isEmpty && (!choice.isEmpty || preview) && current?.path != nil,
             16 where mods == .command && current?.path != nil:
            preview.toggle()
        case 31 where mods == .command: handoff()
        case 17 where mods == .command && !query.isEmpty: toggleWeb()
        case 8 where mods == .command:
            if choice.isEmpty, let tv = panel?.firstResponder as? NSTextView, tv.selectedRange().length > 0 { return false }
            guard let path = current?.path, !ResultPath.isVirtual(path) else { return false }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([NSURL(fileURLWithPath:path)])
        default: return false
        }
        return true
    }
}

final class SearchPanel: NSPanel {
    weak var input: NSTextField?

    func focusInput(selectAll: Bool = false) {
        guard let input, input.window === self else { return }
        if input.currentEditor() == nil || firstResponder !== input.currentEditor() {
            guard makeFirstResponder(input) else { return }
            if let editor = input.currentEditor() as? NSTextView {
                editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
            }
        }
        if selectAll { input.currentEditor()?.selectAll(nil) }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            if QuickSearch.shared.handle(e) { return }
            // Results and previews can acquire focus. Route typing and deletion back
            // to the native field editor, preserving normal AppKit key interpretation.
            if e.modifierFlags.intersection([.command, .control]).isEmpty,
               e.keyCode == 51 || e.keyCode == 117 ||
               e.characters?.unicodeScalars.contains(where: { !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value) }) == true {
                focusInput()
            }
        }
        super.sendEvent(e)
    }
    override func resignKey() {
        super.resignKey()
        if isVisible { QuickSearch.shared.dismiss() }
    }
}

struct PalettePreview: View {
    let path: String
    @State private var url: URL?
    @State private var done = false
    var body: some View {
        Group {
            if let url { QuickItem(url: url).allowsHitTesting(false) }
            else if done { Text("Preview unavailable") }
            else { ProgressView() }
        }.task(id: path) {
            let file = await Task.detached { PhotoActions.materialize(path) }.value
            if !Task.isCancelled { url = file; done = true }
        }
    }
}
private struct QuickItem: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView { QLPreviewView(frame: .zero, style: .normal)! }
    func updateNSView(_ view: QLPreviewView, context: Context) { view.previewItem = url as NSURL }
}

struct QuickPreferences: View {
    @ObservedObject var controller = QuickSearch.shared
    @State private var recording = false
    var body: some View {
        VStack(spacing: 0) {
        Form {
            Section("Quick Search") {
                LabeledContent("Global shortcut") {
                    Button(recording ? BrowserText.ui("Press shortcut…") : controller.title) { recording = true }
                        .background(ShortcutRecorder(recording: $recording))
                    Button("Clear") { recording = false; controller.disable() }
                }
                if !controller.message.isEmpty { Text(controller.message).foregroundStyle(.red) }
                Text("Click to record a shortcut. Esc cancels. Keep the app running for global search.").foregroundStyle(.secondary)
                Text("↑↓ selects, Space previews, and ⌘O searches in the main window.").foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).frame(height: 166)
        LaunchSettings()
        }
        .onDisappear { recording = false }
    }
}
struct ShortcutRecorder: NSViewRepresentable {
    @Binding var recording: Bool
    var receive: ((NSEvent) -> Void)? = nil
    final class Field: NSView {
        var captured: ((NSEvent?) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func keyDown(with event: NSEvent) { captured?(event) }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self else { return false }
            captured?(event); return true
        }
        override func resignFirstResponder() -> Bool {
            let callback = captured
            DispatchQueue.main.async { callback?(nil) }
            return true
        }
    }
    func makeNSView(context: Context) -> Field { Field() }
    func updateNSView(_ field: Field, context: Context) {
        field.captured = { e in
            if let e, e.keyCode != 53 { if let receive { receive(e) } else { QuickSearch.shared.record(e) } }
            recording = false
        }
        if recording { field.window?.makeFirstResponder(field) }
        else if field.window?.firstResponder === field { field.window?.makeFirstResponder(nil) }
    }
}
