import SwiftUI
import AppKit

enum DirectoryFiles {
    static func child(_ name: String, in folder: URL) throws -> URL {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..", !name.contains("/"), !name.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
        let target = folder.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: target.path) else { throw CocoaError(.fileWriteFileExists) }
        return target
    }
    static func create(in folder: URL, name: String, directory: Bool, original: URL? = nil) throws {
        if let original, original.lastPathComponent == name { return }
        let target = try child(name,in:folder)
        if let original { try FileManager.default.moveItem(at:original,to:target) }
        else if directory { try FileManager.default.createDirectory(at:target,withIntermediateDirectories:false) }
        else { try Data().write(to:target,options:.withoutOverwriting) }
    }
    static func transfer(_ urls: [URL], to folder: URL, move: Bool) throws {
        let fm = FileManager.default
        for source in urls {
            let root = source.resolvingSymlinksInPath().standardizedFileURL.path
            let parent = folder.resolvingSymlinksInPath().standardizedFileURL.path
            guard parent != root, !parent.hasPrefix(root + "/") else { throw CocoaError(.fileWriteInvalidFileName) }
            var name = source.lastPathComponent
            if move && source.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path { continue }
            if !move {
                var n = 1
                let ext = source.pathExtension
                let stem = source.deletingPathExtension().lastPathComponent
                while fm.fileExists(atPath: folder.appendingPathComponent(name).path) {
                    name = stem + (n == 1 ? " copy" : " copy \(n)") + (ext.isEmpty ? "" : "." + ext)
                    n += 1
                }
            }
            let target = try child(name,in:folder)
            if move { try fm.moveItem(at:source,to:target) }
            else { try fm.copyItem(at:source,to:target) }
        }
    }
    static func trash(_ urls: [URL]) throws {
        for url in urls {
            // A network share without a Trash must never fall back to permanent removal.
            let bin = try FileManager.default.url(for:.trashDirectory,in:.userDomainMask,appropriateFor:url,create:false)
            guard let volume = try url.deletingLastPathComponent().resourceValues(forKeys:[.volumeURLKey]).volume,
                  let binVolume = try bin.resourceValues(forKeys:[.volumeURLKey]).volume, volume == binVolume else {
                throw CocoaError(.featureUnsupported)
            }
            try FileManager.default.trashItem(at:url,resultingItemURL:nil)
        }
    }
}

extension AppModel {
    var liveDirectory: URL? {
        guard !ocrMode, filterFolders.count == 1, !hasQuery, fileQuery == nil, !hasResults,
              queryError == nil, !isResolving, browsedPhotoSource == nil,
              let folder = filterFolder, folder != Self.clipboardDirectory, folder != Self.screenshotsDirectory else { return nil }
        return folder
    }
    var activeDirectory: URL? {
        guard !awaitingNextQuery, NSApp.keyWindow?.identifier?.rawValue.hasPrefix("main") == true, NSApp.keyWindow?.attachedSheet == nil else { return nil }
        return liveDirectory
    }
    var directorySelection: [URL] {
        guard let folder = liveDirectory else { return [] }
        return selectedPaths.sorted().map { URL(fileURLWithPath:$0,isDirectory:false) }
            .filter { $0.deletingLastPathComponent().path == folder.path }
    }
    func directoryWork(_ work: @escaping @Sendable () throws -> Void) {
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try work() } }.value
            requestBrowserReload()
            if case .failure(let error) = result, let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
                NSAlert(error:error).beginSheetModal(for:main, completionHandler:nil)
            }
        }
    }
    func nameItem(in folder: URL, original: URL? = nil, suffix: String? = nil) {
        guard let window = NSApp.keyWindow else { return }
        let alert = NSAlert()
        alert.messageText = original != nil ? BrowserText.label("重命名","Rename") : (suffix == nil ? BrowserText.label("新建文件夹","New Folder") : BrowserText.label("新建文件","New File"))
        alert.informativeText = folder.path
        let input = NSTextField(frame:NSRect(x:0,y:0,width:340,height:24))
        input.stringValue = original?.lastPathComponent ?? (suffix.map { BrowserText.label("未命名.","Untitled.") + $0 } ?? BrowserText.label("未命名文件夹","Untitled Folder"))
        alert.accessoryView = input
        alert.addButton(withTitle:original == nil ? BrowserText.label("创建","Create") : BrowserText.label("重命名","Rename"))
        alert.addButton(withTitle:BrowserText.label("取消","Cancel"))
        alert.window.initialFirstResponder = input
        alert.beginSheetModal(for:window) { response in
            guard response == .alertFirstButtonReturn else { return }
            let name = input.stringValue
            self.directoryWork { try DirectoryFiles.create(in:folder,name:name,directory:suffix == nil,original:original) }
        }
    }
    @discardableResult func pasteFiles(into folder: URL, move: Bool = false) -> Bool {
        guard let urls = NSPasteboard.general.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL], !urls.isEmpty else { return false }
        directoryWork { try DirectoryFiles.transfer(urls,to:folder,move:move) }
        return true
    }
    func trashFiles(_ urls: [URL]) {
        guard !urls.isEmpty, let window = NSApp.keyWindow else { return }
        let alert = NSAlert()
        alert.messageText = urls.count == 1 ? BrowserText.label("要将“\(urls[0].lastPathComponent)”移到废纸篓吗？","Move “\(urls[0].lastPathComponent)” to Trash?") : BrowserText.label("要将 \(urls.count) 个项目移到废纸篓吗？","Move \(urls.count) items to Trash?")
        alert.informativeText = BrowserText.label("如果该宗卷没有废纸篓，操作将停止。","If this volume has no Trash, the operation will stop.")
        alert.addButton(withTitle:BrowserText.label("移到废纸篓","Move to Trash"))
        alert.addButton(withTitle:BrowserText.label("取消","Cancel"))
        alert.beginSheetModal(for:window) { response in
            if response == .alertFirstButtonReturn { self.directoryWork { try DirectoryFiles.trash(urls) } }
        }
    }
}

struct DirectorySortMenu: View {
    let folder: URL
    @AppStorage("local.directorySort") var orders = Data()
    static func read(_ data: Data, _ folder: URL) -> String {
        let saved = try? JSONDecoder().decode([String:String].self,from:data)
        return saved?[folder.path] ?? (folder.lastPathComponent == "Downloads" ? "-dateAdded" : "+name")
    }
    static func write(_ data: Data,_ folder: URL,_ sort: BrowserSort,_ ascending: Bool) -> Data {
        var saved = (try? JSONDecoder().decode([String:String].self,from:data)) ?? [:]
        var name = "name"
        if case .column(let col) = sort { name = col.rawValue }
        saved[folder.path] = (ascending ? "+" : "-") + name
        return (try? JSONEncoder().encode(saved)) ?? data
    }
    var body: some View {
        let value = Self.read(orders,folder)
        let key = String(value.dropFirst())
        let up = value.hasPrefix("+")
        let active: BrowserSort = BrowserColumn(rawValue:key).map { .column($0) } ?? .name
        Menu {
            ForEach(["name","dateModified","dateAdded","size","kind"],id:\.self) { column in
                Button {
                    let next = BrowserColumn(rawValue:column).map { BrowserSort.column($0) } ?? .name
                    orders = Self.write(orders,folder,next,key == column ? !up : ["kind","name"].contains(column))
                } label: {
                    let title = BrowserColumn(rawValue:column)?.title ?? BrowserText.label("名称","Name")
                    if column == key { Label(title,systemImage:up ? "arrow.up" : "arrow.down") } else { Text(title) }
                }
            }
            Divider()
            Button(BrowserText.label("升序","Ascending")) { orders = Self.write(orders,folder,active,true) }.disabled(up)
            Button(BrowserText.label("降序","Descending")) { orders = Self.write(orders,folder,active,false) }.disabled(!up)
        } label: { Label(BrowserText.label("排序方式","Sort By"),systemImage:"line.3.horizontal.decrease") }.help(BrowserText.label("排序方式","Sort By"))
    }
}

struct DirectoryMenu: View {
    @Environment(AppModel.self) var model
    let folder: URL
    var item: URL? = nil
    var directory = false
    @ViewBuilder private func favorite(_ url: URL) -> some View {
        if let saved = model.historyBookmarks.first(where: { $0.favoriteFolder == url.path }) {
            Button(BrowserText.label("从个人收藏移除","Remove from Favorites"),systemImage:"sidebar.left") {
                model.toggleHistoryBookmark(saved)
            }
        } else {
            Button(BrowserText.label("添加到个人收藏","Add to Favorites"),systemImage:"sidebar.left") {
                model.addFavorite(url)
            }
        }
    }
    var body: some View {
        let urls = item.map { model.selectedPaths.contains($0.path) ? model.directorySelection : [$0] } ?? []
        if let item {
            Button(BrowserText.label("打开","Open"),systemImage:"arrow.up.forward.app") {
                if directory { model.enterFolder(item) } else { PhotoActions.open(item.path) }
            }
            Button(BrowserText.label("快速查看","Quick Look"),systemImage:"eye") { model.showPreview(item) }
            Button(BrowserText.reveal,systemImage:"folder") { model.revealInOmni([item.path]) }
            Divider()
            Button(BrowserText.label("重命名…","Rename…"),systemImage:"pencil") { model.nameItem(in:folder,original:item) }
            Button(BrowserText.label("拷贝","Copy"),systemImage:"doc.on.doc") { OmniPasteboard.copyFiles(urls,text:urls.map(\.path).joined(separator:"\n")) }
            Button(BrowserText.label("拷贝名称","Copy Name")) { OmniPasteboard.copy(urls.map(\.lastPathComponent).joined(separator:"\n")) }
            Button(BrowserText.label("复制路径","Copy Path")) { OmniPasteboard.copy(urls.map(\.path).joined(separator:"\n")) }
            if directory { favorite(item) }
            if directory { Button(BrowserText.label("粘贴到文件夹","Paste into Folder")) { model.pasteFiles(into:item) } }
            Button(BrowserText.label("复制","Duplicate")) { model.directoryWork { try DirectoryFiles.transfer(urls,to:folder,move:false) } }
            Divider()
            Button(BrowserText.label("移到废纸篓…","Move to Trash…"),systemImage:"trash",role:.destructive) { model.trashFiles(urls) }
        } else {
            Button(BrowserText.label("新建文件夹…","New Folder…"),systemImage:"folder.badge.plus") { model.nameItem(in:folder) }
            Menu(BrowserText.label("新建文件","New File"),systemImage:"doc.badge.plus") {
                ForEach(["txt","md","csv","json"],id:\.self) { ext in
                    Button(ext.uppercased()) { model.nameItem(in:folder,suffix:ext) }
                }
            }
            Button(BrowserText.label("粘贴项目","Paste Items"),systemImage:"doc.on.clipboard") { model.pasteFiles(into:folder) }
            Button(BrowserText.label("将项目移到这里","Move Items Here")) { model.pasteFiles(into:folder,move:true) }
            Button(BrowserText.label("复制路径","Copy Path")) { OmniPasteboard.copy(folder.path) }
            Divider()
            favorite(folder)
            DirectorySortMenu(folder:folder)
            Button(BrowserText.label("刷新","Refresh"),systemImage:"arrow.clockwise") { model.requestBrowserReload() }
        }
    }
}
