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
    @State private var failed = false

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
            }
            if selected != InterfaceLanguage.atLaunch {
                HStack {
                    Text(BrowserText.label("重新打开应用后生效。", "Reopen the app to apply this change."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !failed {
                        Button(BrowserText.label("退出并重新打开", "Quit & Reopen")) { reopen() }
                            .controlSize(.small)
                    }
                }
            }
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
            try waiter.run()
            NSApp.terminate(nil)
        } catch { failed = true }
    }
}
