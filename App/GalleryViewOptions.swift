import AppKit
import SwiftUI

enum GalleryGrid {
    static let spacingKey = "local.gallerySpacing"
    static let standardSpacing = 22.0
    static let spacingRange = 14.0...64.0
    static let browserCellWidth: CGFloat = 124

    static func spacing(_ value: Double) -> CGFloat {
        CGFloat(min(max(value, spacingRange.lowerBound), spacingRange.upperBound))
    }
}

private struct GalleryViewOptions: View {
    @AppStorage(GalleryGrid.spacingKey) private var spacing = GalleryGrid.standardSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(BrowserText.label("图标间距", "Grid spacing")).font(.headline)
            Slider(value: $spacing, in: GalleryGrid.spacingRange, step: 1)
                .accessibilityLabel(BrowserText.label("图标间距", "Grid spacing"))
            HStack {
                Text(BrowserText.label("紧凑", "Compact"))
                Spacer()
                Text(BrowserText.label("宽松", "Spacious"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 300)
    }
}

@MainActor enum GalleryViewOptionsPanel {
    private static var window: NSPanel?

    static func toggle() {
        if let window {
            if window.isVisible { window.orderOut(nil); return }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let panel = NSPanel(contentViewController: NSHostingController(rootView: GalleryViewOptions()))
        panel.styleMask = [.titled, .closable, .utilityWindow]
        panel.title = BrowserText.label("视图选项", "View Options")
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.center()
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }
}
