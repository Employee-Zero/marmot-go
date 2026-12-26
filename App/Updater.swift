import AppKit

/// The local agent validates the upstream release and applies Marmot Go's changes before installing.
@MainActor enum Updater {
    static let projectURL = URL(string: "https://github.com/Employee-Zero/marmot-go")!
    static let releasesURL = projectURL.appendingPathComponent("releases")
    static let upstreamURL = URL(string: "https://github.com/hanxiao/omni-macos")!

    static func checkOnLaunchIfDue() {}
    static func promptForPerfScript(url: String) { check(userInitiated:true) }
    static func check(userInitiated:Bool) {
        guard userInitiated else { return }
        let alert = NSAlert()
        alert.messageText = BrowserText.ui("Marmot Go")
        do {
            let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/OmniLocal")
            guard FileManager.default.fileExists(atPath:root.appendingPathComponent("marmot-update.py").path) else {
                NSWorkspace.shared.open(releasesURL)
                return
            }
            try Data().write(to:root.appendingPathComponent("check-now"))
            let job = Process()
            job.executableURL = URL(fileURLWithPath:"/bin/launchctl")
            job.arguments = ["kickstart","gui/\(getuid())/local.marmot.update"]
            try job.run()
            job.waitUntilExit()
            guard job.terminationStatus == 0 else { throw CocoaError(.executableRuntimeMismatch) }
            alert.informativeText = BrowserText.label("正在后台检查更新。兼容版本将在退出 Marmot Go 后安装。","Checking in the background. Compatible updates install after you quit Marmot Go.")
        } catch {
            alert.informativeText = BrowserText.label("自动更新不可用。请使用 Marmot Go 安装包更新。","Automatic updates are unavailable. Use a Marmot Go installer to update.")
        }
        alert.addButton(withTitle: BrowserText.label("好", "OK"))
        alert.addButton(withTitle: BrowserText.ui("Download Releases"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(releasesURL)
        }
    }
}
