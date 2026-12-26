import SwiftUI
import AppKit

enum InterfaceLanguage: String, CaseIterable {
    case system, english = "en", simplifiedChinese = "zh-Hans"

    // Read only this app's preference. The global domain also contains AppleLanguages.
    static func saved(in defaults: UserDefaults, domain: String) -> Self {
        let languages = defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String]
        guard let first = languages?.first else { return .system }
        if first.hasPrefix("zh-Hans") || first == "zh-CN" { return .simplifiedChinese }
        if first.hasPrefix("en") { return .english }
        return .system
    }

    func save(in defaults: UserDefaults) {
        if self == .system { defaults.removeObject(forKey: "AppleLanguages") }
        else { defaults.set([rawValue], forKey: "AppleLanguages") }
    }

    // Seed only a new profile. AppKit resolves menu localization before SwiftUI starts.
    static func configureFirstLaunch() {
        let defaults = UserDefaults.standard
        guard let domain = Bundle.main.bundleIdentifier,
              !defaults.bool(forKey: "marmot.languageInitialized"),
              !CommandLine.arguments.contains("-AppleLanguages"),
              !CommandLine.arguments.contains("-omni.dbDir") else { return }
        let previous = defaults.persistentDomain(forName: domain)
        defaults.set(true, forKey: "marmot.languageInitialized")
        guard previous?["AppleLanguages"] == nil else { return }
        Self.english.save(in: defaults)
        // Re-exec once in place so native menu titles also use English on the first launch.
        guard BrowserText.chinese else { return }
        guard defaults.synchronize(), getenv("MARMOT_LANGUAGE_SEEDED") == nil,
              let executable = Bundle.main.executablePath else { return }
        setenv("MARMOT_LANGUAGE_SEEDED", "1", 1)
        execv(executable, CommandLine.unsafeArgv)
    }

    static let atLaunch = saved(in: .standard, domain: Bundle.main.bundleIdentifier ?? "")
    var label: String {
        switch self {
        case .system: BrowserText.label("跟随系统", "System Default")
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }
}

struct LanguageSetting: View {
    @State private var selected = InterfaceLanguage.saved(in: .standard, domain: Bundle.main.bundleIdentifier ?? "")
    @State private var restartPrompt = false
    @State private var failed = false

    private var promptInChinese: Bool {
        selected == .simplifiedChinese || (selected == .system && BrowserText.chinese)
    }

    private var restartTitle: String {
        promptInChinese ? "重新打开 Marmot Go 以切换语言" : "Reopen Marmot Go to change the language"
    }

    private var restartMessage: String {
        promptInChinese ? "重新打开后，菜单、设置和其他应用界面将使用所选语言。"
                        : "Menus, settings, and other app controls will use the selected language after reopening."
    }

    private var restartButton: String { promptInChinese ? "立即重启" : "Restart Now" }

    var body: some View {
        Section {
            Picker(BrowserText.label("语言", "Language"), selection: $selected) {
                ForEach(InterfaceLanguage.allCases, id: \.self) { item in
                    Text(verbatim: item.label).tag(item)
                }
            }
            .onChange(of: selected) { _, language in
                language.save(in: .standard)
                failed = false
                restartPrompt = language != InterfaceLanguage.atLaunch
            }
            if selected != InterfaceLanguage.atLaunch {
                HStack {
                    Text(failed ? (promptInChinese ? "请手动退出并重新打开 Marmot Go。" : "Quit and reopen Marmot Go to apply the change.") : restartTitle)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !failed {
                        Button(restartButton) { reopen() }
                            .controlSize(.small)
                    }
                }
            }
        }
        .alert(restartTitle, isPresented: $restartPrompt) {
            Button(restartButton) { reopen() }
                .keyboardShortcut(.defaultAction)
            Button(promptInChinese ? "稍后" : "Later", role: .cancel) {}
        } message: {
            Text(restartMessage)
        }
    }

    private func reopen() {
        // Use normal termination so OCR can ask to save. Wait for this PID to exit before
        // Launch Services opens the same bundle. A cancelled quit must not spawn a second copy.
        let waiter = Process()
        waiter.executableURL = URL(fileURLWithPath: "/bin/sh")
        waiter.arguments = ["-c", """
            for i in $(/usr/bin/jot 100); do
                if ! kill -0 "$1" 2>/dev/null; then exec /usr/bin/open "$2"; fi
                /bin/sleep 0.1
            done
            """, "reopen", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do {
            UserDefaults.standard.synchronize()
            try waiter.run()
            NSApp.terminate(nil)
        } catch { failed = true }
    }
}
