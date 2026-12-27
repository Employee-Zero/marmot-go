import SwiftUI
import OmniKit

enum QuickAction {
    case file(SearchHit), app(LaunchApp), web(Website,String), setting(SystemSetting)
}
struct QuickRow: Identifiable {
    let section: String
    let action: QuickAction
    var path: String? {
        switch action {
        case .file(let hit): hit.path
        case .app(let app): app.id
        default: nil
        }
    }
    var id: String {
        if case .web(let site, _) = action { return section + site.id.uuidString }
        if case .setting(let setting) = action { return section + setting.destination }
        return section + (path ?? "")
    }
    var name: String {
        switch action {
        case .file(let hit): (hit.path as NSString).lastPathComponent
        case .web(let site, _): site.name
        case .app(let app): app.name
        case .setting(let setting): BrowserText.label(setting.chineseTitle, setting.title)
        }
    }
    var subtitle: String {
        if case .setting = action { return BrowserText.label("系统设置", "System Settings") }
        if case .web(let site,let words) = action {
            return site.alias + "   ·   " + (words.isEmpty ? (site.destination()?.host ?? "") : words)
        }
        return ((path ?? "") as NSString).deletingLastPathComponent
    }
    var facts: String {
        guard case .file(let hit) = action else { return "" }
        var items = [BrowserText.ui(hit.kind.capitalized)]
        if hit.modified > 0 { items.append(Date(timeIntervalSince1970: hit.modified).formatted(date: .abbreviated,time: .omitted)) }
        if hit.width > 0 { items.append("\(hit.width) × \(hit.height)") }
        if hit.size > 0 { items.append(ByteCountFormatter.string(fromByteCount: Int64(hit.size), countStyle: .file)) }
        return items.joined(separator: "  ·  ")
    }
}

extension QuickSearch {
    var rows: [QuickRow] {
        let store = Launcher.shared
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return [] }
        let q = input.lowercased()
        let parts = input.split(maxSplits: 1,whereSeparator: \.isWhitespace)
        let words = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        let sites = store.config.sites.filter(\.enabled)
        var list: [QuickRow] = []
        let key = parts.first?.lowercased()
        let exact = sites.first { ($0.alias.lowercased() == key && (words.isEmpty || !$0.search.isEmpty)) || $0.name.lowercased() == q }
        if let site = exact {
            list.append(QuickRow(section: "Websites", action: .web(site, site.name.lowercased() == q ? "" : words)))
        }
        list += SystemSetting.matching(input).map { QuickRow(section: "System Settings", action: .setting($0)) }
        let apps = store.applications(q)
        list += apps.map { QuickRow(section: "Applications", action: .app($0.0)) }
        var order: [String] = []
        var groups: [String:[QuickRow]] = [:]
        var seen = Set<String>()
        for hit in hits where seen.insert(hit.path).inserted {
            let kind = ResultPath.showsShot(hit.path) ? "Screenshots" :
                (["image":"Images","video":"Videos","audio":"Audio","text":"Documents","scan":"Documents"][hit.kind] ?? "Files")
            if groups[kind] == nil { order.append(kind) }
            groups[kind,default: []].append(QuickRow(section: kind, action: .file(hit)))
        }
        for kind in order { list += groups[kind] ?? [] }
        if exact == nil {
            for site in sites where site.alias.lowercased().hasPrefix(q) || site.name.lowercased().contains(q) {
                list.append(QuickRow(section: "Websites", action: .web(site, "")))
            }
        }
        if webExpanded {
            for site in sites where site.fallback && !site.search.isEmpty && site.id != exact?.id {
                list.append(QuickRow(section: "Search web", action: .web(site, input)))
            }
        }
        return list
    }
}

// The same AppKit editor lives through result refreshes and panel resizes.
struct PaletteSearchInput: NSViewRepresentable {
    @ObservedObject var controller: QuickSearch

    final class Field: NSTextField, NSTextFieldDelegate {
        var edited: ((String) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let panel = window as? SearchPanel {
                panel.input = self
                panel.initialFirstResponder = self
                if panel.isKeyWindow { panel.focusInput(selectAll: true) }
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            edited?(stringValue)
        }
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.font = .systemFont(ofSize: 18)
        field.placeholderString = BrowserText.label("搜索应用、文件和网页", "Search apps, files and websites")
        field.setAccessibilityLabel(field.placeholderString)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = field
        field.edited = controller.update
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        guard field.stringValue != controller.query,
              (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        field.stringValue = controller.query
    }
}

struct QuickPalette: View {
    @ObservedObject var controller: QuickSearch
    @ObservedObject private var launcher = Launcher.shared
    let model: AppModel
    private var expanded: Bool { !controller.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var progress: String {
        if let p = model.progress.timeDone { return BrowserText.ui("Indexing") + " \(Int(100 * p))%" }
        return BrowserText.ui("Indexing")
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .medium)).foregroundStyle(.secondary)
                PaletteSearchInput(controller: controller).frame(maxWidth: .infinity)
                if model.isIndexing {
                    Text(progress).font(.system(size: 11,weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(.quaternary,in: Capsule())
                }
            }.padding(.horizontal,18).frame(height: 56)
            if expanded {
                Divider()
                content.frame(maxWidth: .infinity,maxHeight: .infinity)
                Divider()
                HStack {
                    Button(BrowserText.label("主窗口搜索  ⌘O","Search in Main Window  ⌘O"),action: controller.handoff).buttonStyle(.plain)
                    if launcher.config.sites.contains(where: { $0.enabled && $0.fallback && !$0.search.isEmpty }) {
                        Button(action: controller.toggleWeb) {
                            Label(BrowserText.label("网页搜索", "Search web"),systemImage:"globe")
                        }.buttonStyle(.plain).help("⌘T")
                    }
                    Spacer()
                    if controller.pending { Text("Searching…") }
                    Text(BrowserText.label("↩ 打开    ⌘↩ 定位    ␣ 快速查看    ⌘C 拷贝","↩ Open    ⌘↩ Reveal    ␣ Quick Look    ⌘C Copy"))
                }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal,16).frame(height: 30)
            }
        }.frame(width: 780, height: expanded ? 480 : 56)
            .background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(.primary.opacity(0.10)))
            .onChange(of: model.phase) { _, phase in
                if phase == .ready && controller.visible && expanded { controller.update(controller.query) }
            }
    }
    private func sectionTitle(_ key: String) -> String {
        let labels = ["System Settings":"系统设置","Applications":"应用程序","Websites":"网页直达","Search web":"网页搜索",
                      "Documents":"文稿","Images":"图片","Videos":"视频","Audio":"音频","Screenshots":"截屏","Files":"文件"]
        return BrowserText.label(labels[key] ?? key, key.uppercased())
    }
    @State private var opened = Set<String>()
    @ViewBuilder private var content: some View {
        let rows = controller.rows
        let selected = rows.first { $0.id == controller.choice } ?? rows.first
        if controller.preview, let path = selected?.path {
            PalettePreview(path: path).id(path)
        } else {
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(rows.filterFirstSections, id: \.self) { group in
                                let matches = rows.filter { $0.section == group }
                                Text(sectionTitle(group)).font(.system(size:10,weight:.semibold)).tracking(0.7)
                                    .foregroundStyle(.secondary).padding(.leading,10).padding(.top,10).padding(.bottom,4)
                                ForEach(matches.prefix(opened.contains(group) ? matches.count : 6)) { row in
                                    rowView(row, selected: selected?.id == row.id).id(row.id)
                                }
                                if matches.count > 6 && !opened.contains(group) {
                                    Button(BrowserText.label("显示全部 \(matches.count) 项…","Show all \(matches.count) \(group.lowercased())…")) { opened.insert(group) }
                                        .buttonStyle(.link).readingFont(12).padding(.leading,10).padding(.vertical,4)
                                }
                            }
                        }.padding(.horizontal,8).padding(.bottom,8)
                    }.onChange(of: controller.choice) { _, id in
                        if let row = rows.first(where: { $0.id == id }) {
                            if rows.filter({ $0.section == row.section }).prefix(6).contains(where: { $0.id == id }) == false { opened.insert(row.section) }
                            DispatchQueue.main.async { proxy.scrollTo(id) }
                        }
                    }.onChange(of: controller.query) { opened = []; if let first = rows.first { proxy.scrollTo(first.id,anchor:.top) } }
                }.frame(width:330)
                Divider()
                if let selected { detail(selected) } else { Text(controller.pending ? BrowserText.label("正在搜索…","Searching…") : BrowserText.label("没有匹配结果","No matches")).foregroundStyle(.secondary).frame(maxWidth:.infinity) }
            }
        }
    }
    @ViewBuilder private func icon(_ row: QuickRow, _ side: CGFloat) -> some View {
        switch row.action {
        case .file(let hit): Thumbnail(path: hit.path,side:side,corner:6).id(hit.path)
        case .app(let app): PaletteAppIcon(path: app.id).frame(width:side,height:side)
        case .web(let site,_): SiteImage(site:site).frame(width:side,height:side)
        case .setting(let setting):
            Image(systemName: setting.symbol)
                .font(.system(size: side * 0.48, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: side, height: side)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: side * 0.2))
        }
    }
    private func rowView(_ row: QuickRow,selected: Bool) -> some View {
        HStack(spacing:10) {
            icon(row,36)
            VStack(alignment:.leading,spacing:2) {
                Text(row.name).readingFont().fontWeight(.semibold).truncationMode(.middle)
                Text(row.subtitle).readingFont(11).foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary).truncationMode(.head)
            }.lineLimit(1)
            Spacer(minLength:0)
        }.padding(.horizontal,8).padding(.vertical,5)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color(nsColor: .selectedContentBackgroundColor) : .clear,in:RoundedRectangle(cornerRadius:8))
            .contentShape(Rectangle())
            .onTapGesture(count:2) { controller.choice = row.id; controller.open() }
            .onTapGesture { controller.choice = row.id; controller.focusInput() }
    }
    private func detail(_ row: QuickRow) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Group {
                if case .file(let hit) = row.action {
                    PalettePreview(path:hit.path).id(hit.path)
                } else { icon(row,92) }
            }.frame(maxWidth:.infinity).frame(height:214).clipShape(RoundedRectangle(cornerRadius:10))
            Text(row.name).readingFont(14).fontWeight(.semibold).lineLimit(1).truncationMode(.middle).padding(.top,6)
            Text(row.subtitle).readingFont(12).lineLimit(1).truncationMode(.head).foregroundStyle(.secondary)
            if case .file(let hit) = row.action {
                Text(row.facts).readingFont(11).foregroundStyle(.secondary)
                Text(hit.snippet).readingFont(12).lineLimit(2).padding(.top,4)
            }
            Spacer(minLength:0)
            HStack {
                Button(BrowserText.label("打开","Open")) { controller.choice = row.id; controller.open() }.buttonStyle(.borderedProminent)
                if let path = row.path { Button(PhotoActions.revealTitle(path)) { controller.choice = row.id; controller.open(reveal:true) } }
            }
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
    }
}
// Launch Services can take time to resolve a bundle icon. Keep that IPC out
// of the search field's keystroke and result-rendering paths.
private struct PaletteAppIcon: View {
    let path: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable() }
            else { Image(systemName: "app").resizable().foregroundStyle(.secondary) }
        }
        .task(id: path) {
            let key = "launcher:" + path
            if let cached = ThumbnailCache.shared.image(key) { image = cached; return }
            image = nil
            let icon = await Task.detached(priority: .userInitiated) { [path] in
                NSWorkspace.shared.icon(forFile: path)
            }.value
            guard !Task.isCancelled else { return }
            ThumbnailCache.shared.store(icon, key)
            image = icon
        }
    }
}

private extension Array where Element == QuickRow {
    var filterFirstSections: [String] {
        var seen = Set<String>()
        return compactMap { seen.insert($0.section).inserted ? $0.section : nil }
    }
}
