import SwiftUI
import AppKit

// Observe the completed click without installing a recognizer on List (it
// would claim row taps). The viewport and item frames use the same origin.
struct BrowserBlankClick: NSViewRepresentable {
    let frames: ResultFrames
    let table: Bool
    let clear: () -> Void
    func makeNSView(context:Context) -> Observer { Observer() }
    func updateNSView(_ view:Observer, context:Context) { view.owner = self }
    final class Observer: NSView {
        var owner: BrowserBlankClick?
        nonisolated(unsafe) var monitor: Any?
        var down: NSPoint?
        override var isFlipped: Bool { true }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.leftMouseUp]) { [weak self] e in
                self?.receive(e)
                return e
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
        func receive(_ event:NSEvent) {
            let start = down
            down = nil
            guard let owner, let w = window, w === event.window, w.attachedSheet == nil, !isHiddenOrHasHiddenAncestor,
                  event.type != .leftMouseDragged, event.clickCount == 1,
                  event.modifierFlags.intersection([.control,.command,.shift,.option]).isEmpty, !FileDrag.isActive else { return }
            let p = convert(event.locationInWindow,from:nil)
            guard visibleRect.contains(p), !owner.frames.frames.values.contains(where: { $0.contains(p) }) else { return }
            var hit = w.contentView?.hitTest(w.contentView?.superview?.convert(event.locationInWindow,from:nil) ?? event.locationInWindow)
            while let v = hit {
                if v is NSScroller || v is NSButton || v is NSTextField || v is NSTableHeaderView { return }
                if owner.table, let table = v as? NSTableView, table.row(at:table.convert(event.locationInWindow,from:nil)) >= 0 { return }
                hit = v.superview
            }
            if event.type == .leftMouseDown { down = p }
            else if let start, hypot(p.x-start.x,p.y-start.y) < 4 { owner.clear() }
        }
    }
}

struct ClearBrowserBlank: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var frames = ResultFrames()
    let table: Bool
    let reset: () -> Void
    func body(content: Content) -> some View {
        content.environment(\.resultFrames,frames)
            .coordinateSpace(name:"orbit.viewport")
            .background(BrowserBlankClick(frames:frames,table:table) {
                reset()
                model.applyMarqueeSelection([])
            })
    }
}
