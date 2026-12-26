import AppKit

/// Review builds are replaced only by the owner after a successful Orbit build.
@MainActor enum Updater {
    static func checkOnLaunchIfDue() {}
    static func promptForPerfScript(url: String) { check(userInitiated:true) }
    static func check(userInitiated:Bool) {
        guard userInitiated else { return }
        let alert = NSAlert()
        alert.messageText = "AI Finder"
        alert.informativeText = BrowserText.label("AI Finder 仅支持手动更新。","AI Finder uses manual updates.")
        alert.runModal()
    }
}
