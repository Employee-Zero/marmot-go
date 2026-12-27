"""Exercise folder selection on a private AppKit surface, then receive the selected files in a second process."""
from pathlib import Path
import subprocess
import tempfile

app = Path(__file__).resolve().parents[2] / "App"

def extract(file, begin, end):
    source = (app / file).read_text()
    start = source.index(begin)
    return source[start:source.index(end, start)]

source = """import SwiftUI
import AppKit
import UniformTypeIdentifiers
enum ContentKeyMonitor { static func takeKeyboard() {} }
struct Result { var path: String }
@MainActor final class Model {
    var results: [Result] = []
    var selection: String? { didSet { refreshSelectionOrdered() } }
    var selectedPaths: Set<String> = [] { didSet { refreshSelectionOrdered() } }
    var selectionAnchor: String?
"""
source += extract("AppModel.swift","    private(set) var selectionOrdered:", "        let menu = MenuSelection(") + "    }\n"
source += extract("AppModel.swift","    func dragPaths(for path:", "    /// Command-C")
source += extract("AppModel.swift","    func selectSingle(", "    /// Shift-click: select")
source += extract("AppModel.swift","    func applyMarqueeSelection(", "    /// Select every result") + "}\n"
source += extract("ResultsList.swift","@MainActor final class ResultFrames", "private struct ResultFramesKey")
source += extract("BrowserBlankClick.swift","struct BrowserSelectionSurface:", "struct BrowserSelection: ViewModifier")
source += """
@MainActor enum Writer {
"""
# Only the regular local-file branch is used by this regression.
source += extract("FileDrag.swift","    static func writer(", "        // A Photos path percent-encodes") + '        fatalError("unexpected virtual file")\n    }\n}\n'
source += r"""
enum ResultPath { static func isVirtual(_ path: String) -> Bool { !path.hasPrefix("/") } }
@MainActor func run() throws {
    let args = CommandLine.arguments
    let pasteboard = NSPasteboard(name: .init(args[2]))
    let names = ["one", "two", "three", "four"]
    let root = URL(fileURLWithPath: args[3], isDirectory: true)
    let files = names.enumerated().map { index, name in
        root.appendingPathComponent(index < 2 ? name : name + ".txt").path
    }
    if args[1] == "receive" {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        let expected = args.dropFirst(4).map { files[Int($0)!] }
        precondition(Set(urls.map(\.path)) == Set(expected) && urls.count == expected.count, "missing dragged files")
        for url in urls {
            let destination = root.appendingPathComponent("received-" + url.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.copyItem(at: url, to: destination)
            let source = url.hasDirectoryPath ? url.appendingPathComponent("child.txt") : url
            let copy = url.hasDirectoryPath ? destination.appendingPathComponent("child.txt") : destination
            precondition(FileManager.default.contentsEqual(atPath: source.path, andPath: copy.path))
        }
        return
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.prohibited)
    let window = NSPanel(contentRect: CGRect(x:-25000,y:-25000,width:400,height:300),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
    let host = NSView(frame: CGRect(x:0,y:0,width:400,height:300))
    window.contentView = host
    let surface = BrowserSelectionSurface.Surface(frame:host.bounds)
    host.addSubview(surface)
    let frames = ResultFrames()
    let model = Model()
    surface.owner = BrowserSelectionSurface(frames:frames, selection:{model.selectedPaths},apply:{model.applyMarqueeSelection($0)},finish:{})
    func event(_ type:NSEvent.EventType, _ x:Int, _ y:Int, _ flags:NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with:type,location:surface.convert(CGPoint(x:x,y:y),to:nil),modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    }
    func region(_ x:Int,_ y:Int,_ endX:Int,_ endY:Int, flags:NSEvent.ModifierFlags = []) {
        precondition(surface.track(event(.leftMouseDown,x,y,flags)), "blank start")
        precondition(surface.track(event(.leftMouseDragged,endX,endY,flags)))
        precondition(surface.track(event(.leftMouseUp,endX,endY,flags)))
    }
    func expect(_ indexes:[Int]) { precondition(model.selectedPaths == Set(indexes.map { files[$0] }), "expected \(indexes) got \(files.indices.filter { model.selectedPaths.contains(files[$0]) })") }
    func deliver(_ indexes:[Int]) throws {
        let paths = model.dragPaths(for: files[indexes.last!])
        let items = paths.map { Writer.writer(for:$0,shots:[:]) }
        pasteboard.clearContents()
        precondition(pasteboard.writeObjects(items))
        let receiver = Process()
        receiver.executableURL = URL(fileURLWithPath:args[0])
        receiver.arguments = ["receive",args[2],args[3]] + indexes.map(String.init)
        try receiver.run()
        receiver.waitUntilExit()
        precondition(receiver.terminationStatus == 0)
    }
    for i in files.indices { frames.frames[files[i]] = CGRect(x:10 + (i%2)*80,y:10 + (i/2)*70,width:65,height:50) }
    region(180,65,8,6);expect([0,1]);try deliver([0,1])
    region(2,155,70,79,flags:.shift);expect([0,1,2]);try deliver([0,1,2])
    region(2,64,70,6,flags:.command);expect([1,2])
    region(240,180,240,180);expect([])
    precondition(!surface.track(event(.leftMouseDown,18,20)), "row drag was intercepted by marquee")
    for i in files.indices { frames.frames[files[i]] = CGRect(x:5,y:10 + i*24,width:380,height:20) }
    region(390,115,15,35);expect([1,2,3]);try deliver([1,2,3])
    func click(_ index:Int,_ flags:NSEvent.ModifierFlags) {
        let mouse = event(.leftMouseDown,20,20,flags)
        model.browserClick(files[index],order:files,modifiers:mouse.modifierFlags)
    }
    click(0,[]);expect([0]);click(2,.command);expect([0,2]);try deliver([0,2])
    click(0,[]);click(3,.shift);expect([0,1,2,3]);try deliver([0,1,2,3])
    click(0,[]);precondition(model.dragPaths(for: files[2]) == [files[2]]);expect([2])
    print("PASS gallery and list marquee, additive and blank click, Command/Shift selection, external file transfer and single-item drag")
}
try MainActor.assumeIsolated { try run() }
"""
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    for name in ("one", "two"):
        folder = root / name
        folder.mkdir()
        (folder / "child.txt").write_text(name)
    for name in ("three", "four"):
        (root / (name + ".txt")).write_text(name)
    main, binary = root/"main.swift", root/"check"
    main.write_text(source)
    subprocess.run(["swiftc",main,"-o",binary],check=True)
    subprocess.run([binary,"send","marmot-test-"+root.name,root],check=True)
