"""Verify adjustable spacing in a mounted SwiftUI gallery without touching the display."""
from pathlib import Path
import subprocess
import tempfile

options = Path("App/GalleryViewOptions.swift").read_text().split("private struct GalleryViewOptions")[0]
keys = "enum GridColumns" + Path("App/ContentKeys.swift").read_text().split("enum GridColumns", 1)[1]
checks = r'''
@MainActor final class Frames {
    var items: [Int: CGRect] = [:]
}

struct Grid: View {
    let frames: Frames
    let gap: CGFloat
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: GalleryGrid.browserCellWidth), spacing: gap)], spacing: gap) {
            ForEach(0..<8) { index in
                Text(index == 0 ? "An example file name that can wrap to a second line.txt" : "Folder")
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("test-grid")) }) {
                        frames.items[index] = $0
                    }
            }
        }
        .frame(width: 430)
        .coordinateSpace(name: "test-grid")
    }
}

@MainActor func measure(_ preference: Double) -> (Int, CGFloat) {
    let gap = GalleryGrid.spacing(preference)
    let frames = Frames()
    let content = NSHostingView(rootView: Grid(frames: frames, gap: gap))
    let window = NSPanel(contentRect: NSRect(x: -26000, y: -26000, width: 430, height: 420),
                         styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    window.contentView = content
    content.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    let first = frames.items[0]!, second = frames.items[1]!
    let nextRow = frames.items.filter { $0.value.minX < 1 && $0.key > 0 }.keys.min()!
    precondition(nextRow == GridColumns.count(width: 430, minimum: GalleryGrid.browserCellWidth, spacing: gap))
    return (nextRow, second.minX - first.maxX)
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let compact = measure(14)
    let spacious = measure(64)
    precondition(compact.0 > spacious.0 && compact.1 < spacious.1)
    precondition(GalleryGrid.spacing(-1) == 14 && GalleryGrid.spacing(999) == 64)
    print("PASS a wider gallery gap leaves more empty space and keeps keyboard column navigation in sync")
}
'''
with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / "main.swift"
    source.write_text(options + keys + checks)
    subprocess.run(["swift", source], check=True)
