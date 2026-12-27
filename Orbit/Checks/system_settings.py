"""Check the real catalog and local System Settings handler without opening a window."""
from pathlib import Path
import subprocess
import tempfile

catalog = Path("App/SystemSetting.swift").read_text()
checks = r'''
import AppKit
let examples: [(String, String)] = [
    ("WiFi", "Wi-Fi"),
    ("蓝牙", "Bluetooth"),
    ("system settings sound input", "Sound Input"),
    ("系统设置输入法", "Input Sources"),
    ("电池健康", "Battery Health"),
    ("full disk access", "Full Disk Access"),
    ("麦克风权限", "Microphone Permissions"),
    ("录屏权限", "Screen & System Audio Recording"),
    ("software update", "Software Update"),
]
for (query, title) in examples {
    guard let row = SystemSetting.matching(query).first else {
        fatalError("No result for \(query)")
    }
    precondition(row.title == title, "Unexpected result for \(query): \(row.title)")
    precondition(row.url.scheme == "x-apple.systempreferences")
    let handler = NSWorkspace.shared.urlForApplication(toOpen: row.url)
    precondition(handler.flatMap { Bundle(url: $0)?.bundleIdentifier } == "com.apple.systempreferences")
}
precondition(SystemSetting.matching("unrelated filename.pdf").isEmpty)
precondition(SystemSetting.matching(" ").isEmpty)
precondition(SystemSetting.matching("https://example.com").isEmpty)
print("PASS English and Chinese settings search, subpage destinations and the macOS URL handler")
'''
with tempfile.TemporaryDirectory() as tmp:
    script = Path(tmp) / "main.swift"
    script.write_text(catalog + checks)
    subprocess.run(["swift", script], check=True)
