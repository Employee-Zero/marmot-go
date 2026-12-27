import Foundation

/// Local destinations in System Settings. The query only ranks these entries;
/// it never becomes part of a URL.
struct SystemSetting {
    let title: String
    let chineseTitle: String
    let destination: String
    let symbol: String
    let aliases: [String]

    init(_ title: String, _ chineseTitle: String, _ destination: String, _ symbol: String, _ aliases: String = "") {
        self.title = title
        self.chineseTitle = chineseTitle
        self.destination = destination
        self.symbol = symbol
        self.aliases = aliases.split(separator: "|").map(String.init)
    }

    var url: URL { URL(string: "x-apple.systempreferences:" + destination)! }

    static func matching(_ query: String) -> [Self] {
        var query = normalized(query)
        for prefix in ["system settings ", "settings ", "系统设置 ", "系统设置"] where query.hasPrefix(prefix) {
            query = String(query.dropFirst(prefix.count))
            break
        }
        guard query.count >= 2 || query.unicodeScalars.contains(where: { (0x3400...0x9FFF).contains($0.value) }) else { return [] }
        let words = query.split(separator: " ")
        return searchIndex.enumerated().compactMap { index, entry -> (Int, Int, Self)? in
            let score = entry.names.map { name in
                if name == query { return 3 }
                if name.hasPrefix(query) { return 2 }
                if query.count >= 3 && words.allSatisfy({ name.contains($0) }) { return 1 }
                return 0
            }.max() ?? 0
            return score > 0 ? (score, index, entry.setting) : nil
        }.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
            .prefix(6).map { $0.2 }
    }

    private static let searchIndex = entries.map { setting in
        (setting: setting, names: ([setting.title, setting.chineseTitle] + setting.aliases).map(normalized))
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }

    private static let privacy = "com.apple.settings.PrivacySecurity.extension"
    private static let sound = "com.apple.Sound-Settings.extension"
    private static let keyboard = "com.apple.Keyboard-Settings.extension"
    private static let battery = "com.apple.Battery-Settings.extension"
    private static let entries: [Self] = [
        .init("Wi-Fi", "无线局域网", "com.apple.wifi-settings-extension", "wifi", "wifi|wlan|无线|无线网络"),
        .init("Bluetooth", "蓝牙", "com.apple.BluetoothSettings", "wave.3.right", "bt"),
        .init("Network", "网络", "com.apple.Network-Settings.extension", "network"),
        .init("Displays", "显示器", "com.apple.Displays-Settings.extension", "display", "resolution|brightness|refresh rate|分辨率|亮度|刷新率"),
        .init("Sound", "声音", sound, "speaker.wave.2", "volume|音量"),
        .init("Sound Input", "声音输入", sound + "?input", "mic", "input device|microphone input|麦克风输入|输入设备"),
        .init("Sound Output", "声音输出", sound + "?output", "speaker.wave.2", "output device|speakers|扬声器|输出设备"),
        .init("Battery", "电池", battery, "battery.75percent", "power|low power mode|电源|低电量模式"),
        .init("Battery Health", "电池健康", battery + "?batteryhealth", "battery.100percent", "battery capacity|电池状况|电池容量"),
        .init("Keyboard", "键盘", keyboard, "keyboard", "keyboard shortcuts|键盘快捷键"),
        .init("Input Sources", "输入源", keyboard + "?InputSources", "character.cursor.ibeam", "input method|ime|输入法"),
        .init("Text Replacements", "文本替换", keyboard + "?TextReplacements", "text.badge.checkmark", "text expansion|文字替换"),
        .init("Trackpad", "触控板", "com.apple.Trackpad-Settings.extension", "trackpad", "touchpad|触摸板"),
        .init("Trackpad Gestures", "触控板手势", "com.apple.Trackpad-Settings.extension?MoreGestures", "hand.point.up.left", "more gestures|trackpad swipe|更多手势"),
        .init("Appearance", "外观", "com.apple.Appearance-Settings.extension", "circle.lefthalf.filled", "dark mode|light mode|深色模式|浅色模式"),
        .init("Wallpaper", "墙纸", "com.apple.Wallpaper-Settings.extension", "photo", "background|壁纸|桌面背景"),
        .init("Notifications", "通知", "com.apple.Notifications-Settings.extension", "bell.badge"),
        .init("Lock Screen", "锁定屏幕", "com.apple.Lock-Screen-Settings.extension", "lock", "屏幕锁定|锁屏"),
        .init("Accessibility", "辅助功能", "com.apple.Accessibility-Settings.extension", "accessibility", "assistive features|无障碍"),
        .init("VoiceOver", "旁白", "com.apple.Accessibility-Settings.extension?VoiceOver", "waveform", "screen reader|屏幕朗读"),
        .init("Software Update", "软件更新", "com.apple.Software-Update-Settings.extension", "arrow.trianglehead.clockwise.rotate.90", "macos update|system update|系统更新"),
        .init("Login Items & Extensions", "登录项与扩展", "com.apple.LoginItems-Settings.extension", "power", "startup apps|login items|开机启动|登录项"),
        .init("Time Machine", "时间机器", "com.apple.Time-Machine-Settings.extension", "clock.arrow.circlepath", "backup|备份"),
        .init("Spotlight", "聚焦", "com.apple.Spotlight-Settings.extension", "magnifyingglass", "spotlight settings|聚焦搜索"),
        .init("Privacy & Security", "隐私与安全性", privacy, "hand.raised", "security|privacy|隐私设置"),
        .init("Full Disk Access", "完全磁盘访问权限", privacy + "?Privacy_AllFiles", "internaldrive", "disk permission|全盘访问"),
        .init("Files & Folders", "文件与文件夹", privacy + "?Privacy_FilesAndFolders", "folder", "file permissions|文件夹权限"),
        .init("Accessibility Permissions", "辅助功能权限", privacy + "?Privacy_Accessibility", "accessibility", "accessibility access|无障碍权限"),
        .init("Location Services", "定位服务", privacy + "?Privacy_LocationServices", "location", "location permissions|定位权限"),
        .init("Camera Permissions", "相机权限", privacy + "?Privacy_Camera", "camera", "camera access|摄像头权限"),
        .init("Microphone Permissions", "麦克风权限", privacy + "?Privacy_Microphone", "mic", "microphone access|录音权限"),
        .init("Screen & System Audio Recording", "屏幕与系统音频录制", privacy + "?Privacy_ScreenCapture", "record.circle", "screen recording|screen capture|屏幕录制|录屏权限")
    ]
}
