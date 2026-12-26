import SwiftUI
import Carbon

struct Website: Codable, Identifiable {
    var id = UUID()
    var name = "", alias = "", home = "", search = "", icon = "", browser = ""
    var enabled = true, fallback = false
    var shortcut: Chord?

    func destination(_ words: String = "") -> URL? {
        let escape = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
        let query = words.addingPercentEncoding(withAllowedCharacters: escape) ?? ""
        let address = words.isEmpty ? home : search.replacingOccurrences(of: "{query}", with: query)
        guard let url = URL(string: address), ["http","https"].contains(url.scheme?.lowercased() ?? ""),
              url.host?.isEmpty == false else { return nil }
        return url
    }
    func open(_ words: String = "") {
        guard let url = destination(words) else { NSSound.beep(); return }
        if browser.isEmpty { NSWorkspace.shared.open(url) }
        else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else { NSSound.beep() }
    }
}

struct LaunchApp: Identifiable, Sendable {
    let url: URL
    let name: String
    let keys: Set<String>
    var id: String { url.path }
    static func names(_ names: [String]) -> Set<String> {
        var keys = Set<String>()
        for name in Set(names) where !name.isEmpty {
            keys.insert(name.lowercased())
            let latin = (name.applyingTransform(.mandarinToLatin, reverse: false) ?? name)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            keys.insert(latin.joined())
            // A product name often follows a vendor, e.g. Adobe Photoshop.
            for word in name.lowercased().split(whereSeparator: \.isWhitespace) where word.count >= 3 {
                keys.insert(String(word))
            }
            if latin.count > 1 { keys.insert(String(latin.compactMap(\.first))) }
        }
        return keys
    }
    static func discover(cached: [LaunchApp] = []) -> [LaunchApp] {
        let previous = Dictionary(uniqueKeysWithValues:cached.map { ($0.id,$0) })
        let fm = FileManager.default
        let dirs = fm.urls(for: .applicationDirectory, in: [.userDomainMask, .localDomainMask, .systemDomainMask])
        var paths = Set<URL>()
        for dir in dirs {
            guard let scan = fm.enumerator(at: dir, includingPropertiesForKeys: [.isApplicationKey], options: [.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
            for case let url as URL in scan {
                if url.pathExtension == "app" { paths.insert(url); scan.skipDescendants() }
            }
        }
        paths.insert(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        return paths.compactMap { url in
            if let known = previous[url.path] { return known }
            guard let bundle = Bundle(url: url), bundle.executableURL != nil else { return nil }
            var name = fm.displayName(atPath: url.path)
            if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
            var labels = [name, url.deletingPathExtension().lastPathComponent]
            for dict in [bundle.infoDictionary, bundle.localizedInfoDictionary] {
                for key in ["CFBundleDisplayName","CFBundleName"] {
                    if let label = dict?[key] as? String { labels.append(label) }
                }
            }
            for key in ["CFBundleDisplayName","CFBundleName"] {
                guard #available(macOS 15.4, *) else { continue }
                let zh = bundle.localizedString(forKey:key,value:nil,table:"InfoPlist",localizations:[Locale.Language(identifier:"zh-Hans")])
                if zh != key && !zh.isEmpty {
                    labels.append(zh)
                    if key == "CFBundleDisplayName" && Locale.preferredLanguages.first?.hasPrefix("zh") == true { name = zh }
                }
            }
            return Self(url: url, name: name, keys: names(labels))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@MainActor final class Launcher: ObservableObject {
    struct Config: Codable {
        var sites: [Website] = []
        var aliases: [String:String] = [:]
    }
    static let shared = Launcher()
    static let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AI Finder & Spotlight")
    static let file = base.appendingPathComponent("launcher.json")
    @Published private(set) var config = Config()
    @Published private(set) var apps: [LaunchApp] = []
    @Published var warning = ""
    private var unavailable = false
    private var registered: [UUID: (UInt32, EventHotKeyRef)] = [:]
    private var serial: UInt32 = 0x80000000
    private var scan: Task<Void,Never>?
    func refresh() {
        guard scan == nil else { return }
        scan = Task {
            let current = apps
            apps = await Task.detached(priority: .utility) { LaunchApp.discover(cached:current) }.value
            scan = nil
        }
    }
    func start() {
        refresh()
        guard FileManager.default.fileExists(atPath: Self.file.path) else { return }
        do {
            config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: Self.file))
            for site in config.sites where site.enabled && site.shortcut != nil {
                guard let key = site.shortcut, let ref = register(key) else { warning += BrowserText.ui("Shortcut unavailable: ") + site.name + "  "; continue }
                registered[site.id] = ref
            }
        } catch { unavailable = true; warning = error.localizedDescription }
    }
    private func register(_ key: Chord) -> (UInt32, EventHotKeyRef)? {
        serial &+= 1
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4F4D4E49, id: serial)
        guard RegisterEventHotKey(key.code, key.mods, id, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref) == noErr, let ref else { return nil }
        return (serial, ref)
    }
    func fire(_ token: UInt32) {
        if let site = config.sites.first(where: { registered[$0.id]?.0 == token && $0.enabled }) { site.open() }
    }
    private func persist(_ value: Config) throws {
        if unavailable { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: Self.base, withIntermediateDirectories: true, attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(value).write(to: Self.file, options: .atomic)
        config = value
    }
    func alias(_ app: LaunchApp, value: String) {
        var next = config
        next.aliases[app.id] = value.isEmpty ? nil : value
        do { try persist(next) } catch { warning = error.localizedDescription }
    }
    func save(_ site: Website, remove: Bool = false) -> String? {
        var next = config
        let old = config.sites.first { $0.id == site.id }
        if remove { next.sites.removeAll { $0.id == site.id } }
        else {
            guard !site.name.isEmpty, !site.alias.isEmpty, !site.alias.contains(where: { $0.isWhitespace }),
                  !next.sites.contains(where: { $0.id != site.id && $0.alias.lowercased() == site.alias.lowercased() })
                  else { return BrowserText.ui("Enter a name and a unique alias without spaces.") }
            guard site.destination() != nil, (site.search.isEmpty && !site.fallback) ||
                (site.search.contains("{query}") && site.destination("test") != nil)
                else { return BrowserText.ui("Use a web address. Search URLs must include {query}.") }
            if let i = next.sites.firstIndex(where: { $0.id == site.id }) { next.sites[i] = site }
            else { next.sites.append(site) }
        }
        let replace = remove || !site.enabled || old?.shortcut != site.shortcut || registered[site.id] == nil
        var newKey: (UInt32,EventHotKeyRef)?
        if replace && !remove && site.enabled, let chord = site.shortcut {
            guard let ref = register(chord) else { return BrowserText.ui("Shortcut already in use. Choose another.") }
            newKey = ref
        }
        do { try persist(next) }
        catch { if let newKey { UnregisterEventHotKey(newKey.1) }; return error.localizedDescription }
        if replace {
            if let previous = registered[site.id] { UnregisterEventHotKey(previous.1) }
            registered[site.id] = newKey
        }
        return nil
    }
    func applications(_ q: String) -> [(LaunchApp,Int)] {
        apps.compactMap { app -> (LaunchApp,Int)? in
            let alias = config.aliases[app.id]?.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
            if alias.contains(q) || app.name.lowercased() == q { return (app,0) }
            if app.keys.contains(q) { return (app,1) }
            if app.keys.contains(where: { $0.hasPrefix(q) }) || alias.contains(where: { $0.hasPrefix(q) }) { return (app,2) }
            if q.count > 1 && app.keys.contains(where: { $0.contains(q) }) { return (app,3) }
            return nil
        }.sorted { $0.1 < $1.1 }
    }
}
