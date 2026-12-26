import AppKit

/// Review builds are replaced only by the owner after a successful Orbit build.
@MainActor enum Updater {
    static func checkOnLaunchIfDue() {}
    static func promptForPerfScript(url: String) { check(userInitiated:true) }
    static func check(userInitiated:Bool) {
        guard userInitiated else { return }
        let alert = NSAlert()
        alert.messageText = "AI Finder & Spotlight"
        alert.informativeText = BrowserText.label("此预览版仅支持手动更新。请使用 AI Finder & Spotlight 的安装包。","This preview uses manual updates. Install only AI Finder & Spotlight builds.")
        alert.runModal()
    }
}
