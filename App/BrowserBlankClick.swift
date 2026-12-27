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

// Own presses that start in the viewport's empty space, so NSTableView row
// tracking and SwiftUI's file-drag gesture never claim the same mouse drag.
struct BrowserSelectionSurface: NSViewRepresentable {
    let frames: ResultFrames
    let selection: () -> Set<String>
    let apply: (Set<String>) -> Void
    let finish: () -> Void

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) { view.owner = self }

    final class Surface: NSView {
        var owner: BrowserSelectionSurface?
        private var origin: CGPoint?
        private var base = Set<String>()
        private var toggles = false
        private var band: CGRect? { didSet { needsDisplay = true } }
        nonisolated(unsafe) private var monitor: Any?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            origin = nil
            band = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                self?.track(event) == true ? nil : event
            }
        }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        override func draw(_ dirtyRect: NSRect) {
            guard let band else { return }
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            band.fill()
            NSColor.labelColor.withAlphaComponent(0.33).setStroke()
            NSBezierPath(rect: band.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }

        func track(_ event: NSEvent) -> Bool {
            guard let owner, let window, event.window === window, window.attachedSheet == nil,
                  !isHiddenOrHasHiddenAncestor else { return false }
            let point = convert(event.locationInWindow, from: nil)
            if event.type == .leftMouseDown {
                origin = nil
                band = nil
                guard event.clickCount == 1, visibleRect.contains(point),
                      event.modifierFlags.intersection([.control, .option]).isEmpty,
                      !owner.frames.frames.values.contains(where: { $0.contains(point) }),
                      let content = window.contentView else { return false }
                var hit = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
                while let view = hit {
                    if view is NSScroller || view is NSButton || view is NSTableHeaderView || view is NSTextField { return false }
                    if let table = view as? NSTableView, table.row(at: table.convert(event.locationInWindow, from: nil)) >= 0 { return false }
                    hit = view.superview
                }
                origin = point
                toggles = event.modifierFlags.contains(.command)
                base = toggles || event.modifierFlags.contains(.shift) ? owner.selection() : []
                ContentKeyMonitor.takeKeyboard()
                return true
            }
            guard let origin else { return false }
            let area = CGRect(x: origin.x, y: origin.y, width: point.x - origin.x, height: point.y - origin.y).standardized
            if band != nil || max(area.width, area.height) >= 4 {
                band = area
                let hits = owner.frames.frames.compactMap { $0.value.intersects(area) ? $0.key : nil }
                owner.apply(toggles ? base.symmetricDifference(hits) : base.union(hits))
            }
            if event.type == .leftMouseUp {
                if band == nil { owner.apply(base) }
                owner.finish()
                self.origin = nil
                band = nil
                base.removeAll()
            }
            return true
        }
    }
}

struct BrowserSelection: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var frames = ResultFrames()
    let finish: (String?) -> Void
    func body(content: Content) -> some View {
        content.environment(\.resultFrames,frames)
            .coordinateSpace(name:"orbit.viewport")
            .overlay(BrowserSelectionSurface(frames: frames, selection: { model.selectedPaths },
                apply: { model.applyMarqueeSelection($0) }, finish: { finish(model.selection) })
                .allowsHitTesting(false).accessibilityHidden(true))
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
