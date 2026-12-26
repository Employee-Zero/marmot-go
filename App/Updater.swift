// Modified by Marmot Go contributors from Omni 0.24.3.
import AppKit

/// Stable Marmot Go releases only. Ignore model assets, drafts and pre-releases.
struct MarmotRelease: Decodable {
    struct Asset: Decodable { let browser_download_url: URL }
    let tag_name: String
    let draft, prerelease: Bool
    let assets: [Asset]

    static let repository = "Employee-Zero/marmot-go"
    static let project = URL(string: "https://github.com/" + repository)!
    static let releases = project.appendingPathComponent("releases")
    static let feed = URL(string: "https://api.github.com/repos/" + repository + "/releases?per_page=100")!

    static func version(_ value: String) -> [Int]? {
        let parts = value.components(separatedBy: ".")
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init) == parts else { return nil }
        return numbers
    }

    static func newest(in data: Data, after current: String) throws -> String? {
        guard var best = version(current) else { throw URLError(.cannotParseResponse) }
        var result: String?
        for item in try JSONDecoder().decode([Self].self, from: data) where !item.draft && !item.prerelease {
            let value = String(item.tag_name.dropFirst())
            guard item.tag_name.hasPrefix("v"), let v = version(value), best.lexicographicallyPrecedes(v) else { continue }
            let expected = releases.appendingPathComponent("download/v\(value)/Marmot-Go-\(value).dmg")
            guard item.assets.contains(where: { $0.browser_download_url == expected }) else { continue }
            best = v
            result = value
        }
        return result
    }
}

@MainActor enum Updater {
    static let projectURL = MarmotRelease.project
    static let releasesURL = MarmotRelease.releases
    private static let checkedKey = "marmot.lastReleaseCheck"
    private static var checking = false

    static func checkOnLaunchIfDue() {
        let last = UserDefaults.standard.object(forKey: checkedKey) as? Date ?? .distantPast
        if Date().timeIntervalSince(last) >= 86400 && !AppModel.isolatedByLaunchArgument {
            check(userInitiated: false)
        }
    }

    static func promptForPerfScript(url: String) { check(userInitiated: true) }

    static func check(userInitiated: Bool) {
        if checking {
            if userInitiated { NSWorkspace.shared.open(releasesURL) }
            return
        }
        checking = true
        Task {
            defer { checking = false }
            var request = URLRequest(url: MarmotRelease.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("Marmot-Go", forHTTPHeaderField: "User-Agent")
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let message: String
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      response.url == MarmotRelease.feed else { throw URLError(.badServerResponse) }
                let update = try MarmotRelease.newest(in: data, after: current)
                UserDefaults.standard.set(Date(), forKey: checkedKey)
                if let update {
                    message = BrowserText.label("Marmot Go \(update) 已可下载。", "Marmot Go \(update) is available.")
                } else {
                    guard userInitiated else { return }
                    message = BrowserText.label("没有比 \(current) 更新的正式版本。", "There are no stable releases newer than \(current).")
                }
            } catch {
                guard userInitiated else { return }
                message = BrowserText.label("无法检查更新。请前往 GitHub 查看版本。", "Couldn’t check for updates. View releases on GitHub.")
            }
            guard userInitiated || NSApp.isActive else { return }
            let alert = NSAlert()
            alert.messageText = "Marmot Go"
            alert.informativeText = message
            alert.addButton(withTitle: BrowserText.ui("Download Releases"))
            alert.addButton(withTitle: BrowserText.label("关闭", "Close"))
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(releasesURL)
            }
        }
    }
}
