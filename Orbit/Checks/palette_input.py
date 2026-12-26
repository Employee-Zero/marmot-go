"""Regression check for the quick search editor in a nonactivating AppKit panel."""
from pathlib import Path
import subprocess
import tempfile

app = Path(__file__).resolve().parents[2] / "App"

def block(file, start, stop):
    source = (app / file).read_text()
    offset = source.index(start)
    return source[offset:source.index(stop, offset)]

s='''import SwiftUI
import AppKit
@MainActor final class QuickSearch: ObservableObject {
    static let shared = QuickSearch()
    @Published var query = ""
    func update(_ v:String) { query = v }
    func handle(_ e:NSEvent)->Bool { false }
    func dismiss() {}
}
enum BrowserText { static func label(_ cn:String, _ en:String)->String { en } }
'''
s+=block('QuickSearch.swift','final class SearchPanel:', 'struct PalettePreview:')
s+=block('QuickRows.swift','struct PaletteSearchInput:', 'struct QuickPalette:')
s+='''
struct TestView: View {
    @ObservedObject var controller = QuickSearch.shared
    var body: some View {
        VStack {
            PaletteSearchInput(controller: controller).frame(height: 55)
            if !controller.query.isEmpty { Button("Result for " + controller.query) {} }
        }
    }
}
@MainActor func run() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let panel = SearchPanel(contentRect: NSRect(x:-28000,y:-28000,width:780,height:56),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
    let host = NSHostingView(rootView: TestView())
    panel.contentView = host
    func tick() {
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.10))
    }
    func key(_ chars:String,_ code:UInt16) {
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:panel.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
        panel.sendEvent(event)
        tick()
    }
    func expect(_ text:String) {
        guard QuickSearch.shared.query == text else {
            print("FAIL expected",text,"got",QuickSearch.shared.query);exit(1)
        }
    }
    tick()
    panel.focusInput(selectAll:true)
    guard let field=panel.input, field.currentEditor() != nil else { print("FAIL no editor");exit(2) }
    key("p",35);key("h",4);expect("ph")
    panel.setContentSize(NSSize(width:780,height:480));tick()
    key("o",31);expect("pho")
    key(String(UnicodeScalar(127)!),51);expect("ph")
    panel.focusInput(selectAll:true);key("m",46);expect("m")
    key(String(UnicodeScalar(127)!),51);expect("")
    key("p",35);key("h",4);expect("ph")
    panel.makeFirstResponder(nil)
    key("o",31)
    expect("pho")
    guard let editor = field.currentEditor() as? NSTextView else { exit(3) }
    editor.selectAll(nil)
    editor.setMarkedText("zhong",selectedRange:NSRange(location:5,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
    tick()
    guard editor.hasMarkedText(), panel.firstResponder === editor else { print("lost marked text");exit(4) }
    editor.insertText("中",replacementRange:NSRange(location:NSNotFound,length:0));tick();expect("中")
    key("a",0);expect("中a")
    QuickSearch.shared.update("alias ");tick()
    guard field.stringValue == "alias " else {print("FAIL programmatic update got", field.stringValue);exit(5)}
    print("PASS programmatic alias completion")
    print("PASS marked text and committed Chinese input")
    print("PASS native panel key events, resize, backspace, replacement, empty query and focus recovery")
}
MainActor.assumeIsolated { run() }
'''
with tempfile.TemporaryDirectory() as directory:
    source = Path(directory) / "main.swift"
    binary = Path(directory) / "input-check"
    source.write_text(s)
    subprocess.run(["swiftc", source, "-o", binary], check=True)
    subprocess.run([binary], check=True)
