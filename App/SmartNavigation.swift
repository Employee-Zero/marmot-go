import SwiftUI
import AppKit
import OmniKit

extension AppModel {
    var usesCenteredSearch: Bool {
        if #available(macOS 26.0, *) { return !ocrMode && phase == .ready }
        return false
    }

    var toolbarParent: URL? {
        guard usesCenteredSearch else { return enclosingFolder }
        guard let folder = searchHome,
              folder != Self.clipboardDirectory, folder != Self.screenshotsDirectory else { return nil }
        let parent = folder.deletingLastPathComponent()
        guard parent != folder, parent.path != "/", parent.path != "/Volumes" else { return nil }
        return parent
    }

    func goUpFromToolbar() {
        guard let parent = toolbarParent else { return }
        if usesCenteredSearch {
            browserSearchOpen = false
            if fileQuery != nil || hasQuery { clearSearch() }
        }
        enterFolder(parent)
    }
}

// Anchor all three regions to the detail pane, independent of sidebar width.
// Only the search capsule and available title width change during editing.
@available(macOS 26.0, *)
struct SmartNavigation: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(OrbitButton.key) private var hidden = 0
    let browse: SearchToolbar.BrowseMode
    let onEdit: (String) -> Void
    let suggest: (String) -> [ContentView.Suggestion]
    private var expanded: Bool { model.browserSearchOpen || model.hasQuery }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let compact = width < 480 && OrbitButton.more.visible(hidden)
            let navWidth = OrbitButton.width(hidden)
            let actionWidth: CGFloat = (OrbitButton.more.visible(hidden) ? 42 : 0) + (OrbitButton.modes.visible(hidden) && !compact ? 74 : 0)
            let idle = min(260, max(136, width * 0.315))
            let field = expanded ? min(388, max(idle, width * 0.46)) : idle
            let visible = expanded || OrbitButton.search.visible(hidden)
            let desired:CGFloat = model.sidebarShown ? 0 : -32
            let shift = max(navWidth + 4 - (width - field)/2, min(desired,(width - field)/2 - actionWidth - 4))
            let room = (width - field) / 2 + shift
            ZStack {
                HStack(spacing: 7) {
                    if navWidth > 0 { OrbitNavigation() }
                    NavTitleItem(browse: browse)
                        .frame(width: max(0,(visible ? room : width - actionWidth) - navWidth - 12),alignment:.leading).clipped()
                    Spacer(minLength: 0)
                    if actionWidth > 0 { SmartActions(compact: compact, hidden:hidden) }
                }
                if visible { CenteredSearchInput(width: field, expanded: expanded, onEdit: onEdit, suggest: suggest)
                    .frame(width: field, height: 35).offset(x:shift) }
            }
            .frame(width: width, height: proxy.size.height)
            .background(ToolbarGaps(field:field,shift:shift,leading:navWidth,trailing:actionWidth))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: expanded)
        }
    }
}

@available(macOS 26.0, *)
private struct CenteredSearchInput: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    let width: CGFloat
    let expanded: Bool
    let onEdit: (String) -> Void
    let suggest: (String) -> [ContentView.Suggestion]
    private var label: String { BrowserText.label("智能搜索","Smart Search") }

    var body: some View {
        HStack(spacing: width < 245 ? 3 : 6) {
            if !expanded || width >= 225 {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .overlay(alignment:.topTrailing) {
                    Image(systemName:"sparkle").font(.system(size:8, weight:.medium))
                        .background(Color(nsColor:.textBackgroundColor),in:Circle()).offset(x:2,y:-2)
                }
                .foregroundStyle(focused ? Color.accentColor : .secondary)
                .onTapGesture { focused = true }
            }
            TextField(label, text: Binding(get: { model.query }, set: { onEdit($0) }))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(1)
                .autocorrectionDisabled()
                .focused($focused)
                .accessibilityLabel(label)
                .accessibilityIdentifier("omni.smartSearch")
                .textInputSuggestions {
                    if focused && model.suggestionsAllowed {
                        ForEach(suggest(model.query), id: \.completion) { item in
                            Label(item.label, systemImage: item.icon).textInputCompletion(item.completion)
                        }
                    }
                }
                .onKeyPress(.downArrow) {
                    guard focused, model.hasResults, !model.isResolving,
                          (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true,
                          !model.suggestionsAllowed || suggest(model.query).isEmpty,
                          let nav = ContentKeyMonitor.Coordinator.current?.nav?(), nav.count > 0 else { return .ignored }
                    focused = false
                    ContentKeyMonitor.takeKeyboard()
                    nav.select(0,false)
                    return .handled
                }
                .onSubmit {
                    model.promoteQualifiers()
                    guard !model.awaitingNextQuery else { return }
                    model.search()
                    model.recordCurrentSearchToHistory(viaSubmit: true)
                }
                .onExitCommand {
                    if (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true { return }
                    focused = false
                    if model.fileQuery != nil { model.clearSearch() }
                    model.exitBrowserSearch()
                }
            if !model.query.isEmpty {
                Button { onEdit(""); focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel(BrowserText.label("清空搜索","Clear search"))
            }
            if expanded {
                SmartScope(width:width) { focused = true }
            }
        }
        .padding(.leading,width < 225 ? 6 : 11).padding(.trailing,width < 225 ? 3 : 8)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(focused ? 0.94 : 0.48),in:Capsule())
        .background(.regularMaterial,in:Capsule())
        .overlay(Capsule().stroke(focused ? Color.accentColor : Color.primary.opacity(0.14),lineWidth:1))
        .overlay(Capsule().inset(by:-1.5).stroke(Color.accentColor.opacity(focused ? 0.28 : 0),lineWidth:3))
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .task(id:model.directoryMatchRequest) { await model.updateScopeMatches() }
        .onAppear { if model.browserSearchOpen { focused = true } }
        .onChange(of: focused) { _, active in
            if active { model.browserSearchOpen = true }
        }
        .onChange(of: model.browserSearchOpen) { _, open in
            if !open { focused = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: ScopeHints.resume)) { _ in focused = true }
        .onReceive(NotificationCenter.default.publisher(for: SearchFieldFocus.request)) { _ in
            if focused, let editor = NSApp.keyWindow?.firstResponder as? NSTextView, !editor.hasMarkedText() {
                editor.selectAll(nil)
            } else { focused = true }
        }
    }
}

struct UpButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        let active = enabled && (hovered || configuration.isPressed)
        configuration.label
            .frame(width:32,height:32)
            .background {
                if active {
                    Circle().fill(.regularMaterial)
                        .overlay(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.11 : 0.01)))
                        .overlay(Circle().strokeBorder(.primary.opacity(0.14),lineWidth:1))
                        .shadow(color:.black.opacity(configuration.isPressed ? 0 : 0.085),radius:3,y:1)
                }
            }
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(.easeOut(duration:0.09),value:active)
    }
}

// A titlebar is also a drag surface. Only end a search on a stationary
// click in the gaps, without swallowing events or changing other windows.
private struct ToolbarGaps: NSViewRepresentable {
    let field: CGFloat
    let shift: CGFloat
    let leading, trailing: CGFloat
    func makeNSView(context:Context) -> GapView { GapView() }
    func updateNSView(_ view:GapView,context:Context) { view.layoutInfo = self }
    final class GapView: NSView {
        var layoutInfo: ToolbarGaps?
        nonisolated(unsafe) var monitor: Any?
        var start: NSPoint?
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseUp]) { [weak self] e in
                self?.track(e)
                return e
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
        func track(_ e:NSEvent) {
            let down = start
            start = nil
            guard let layoutInfo, let w = window, e.window === w, w.attachedSheet == nil,
                  let m = AppModel.shared, m.browserSearchOpen, e.clickCount == 1 else { return }
            let point = convert(e.locationInWindow,from:nil)
            let x = point.x
            guard bounds.insetBy(dx:0,dy:-6).contains(point), x > layoutInfo.leading + 1,
                  x < bounds.width - layoutInfo.trailing,
                  abs(x - bounds.midX - layoutInfo.shift) > layoutInfo.field/2 + 3 else { return }
            let screen = w.convertPoint(toScreen:e.locationInWindow)
            if e.type == .leftMouseDown { start = screen }
            else if let down, hypot(screen.x-down.x,screen.y-down.y) < 4 { m.closeFromBlankSpace() }
        }
    }
}

private struct SmartScope: View {
    @Environment(AppModel.self) private var model
    @State private var showing = false
    @State private var term = ""
    @State private var counts = [String:Int]()
    @FocusState private var filtering: Bool
    let width: CGFloat
    let refocus: () -> Void
    private var home: URL? { model.searchHome }
    private var isAll: Bool {
        model.filterFolders.isEmpty && model.filterFolderNames.isEmpty && !model.filterRecents &&
        model.browsedPhotoSource == nil && model.linkedScope == nil
    }
    private var isHome: Bool { home != nil && home?.path == model.filterFolder?.path && model.filterFolders.count == 1 }
    private var title: String {
        if model.filterRecents { return BrowserText.label("最近使用","Recents") }
        if let photos = model.browsedPhotoSource { return photos.title }
        if model.linkedScope != nil { return BrowserText.label("远程","Remote") }
        if model.filterFolders.count > 1 || !model.filterFolderNames.isEmpty { return BrowserText.label("多位置","Locations") }
        guard let folder = model.filterFolder else { return BrowserText.label("全部索引","All indexed") }
        return SpecialFolder.name(for:folder)
    }
    private var extra: [AppModel.SearchToken] {
        model.searchTokens.filter { !($0.key == "in" && !$0.negated && model.filterFolders.count == 1 && $0.value == model.filterFolder?.path) }
    }
    private func set(_ url: URL?) {
        showing = false
        model.changeSearchScope(url)
        refocus()
    }
    private func choose() {
        guard let window = NSApp.mainWindow else { return }
        showing = false
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.beginSheetModal(for:window) { if $0 == .OK, let url = panel.url { set(url) } }
    }
    private func shortcut(_ text:String, selected:Bool, target:URL?) -> some View {
        Button { set(target) } label: {
            Text(text).font(.system(size:11,weight:.medium)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(selected ? Color.accentColor : .secondary)
                .padding(.horizontal,width < 245 ? 4 : 6).frame(height:23)
                .background(selected ? Color.accentColor.opacity(0.12) : .clear,in:Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).help(target?.path ?? BrowserText.label("全部索引","All indexed"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    var body: some View {
        HStack(spacing:1) {
            if width >= 185 {
                if let home, isHome || isAll || (model.filterFolder != nil && model.filterFolders.count == 1) {
                    shortcut(width < 245 ? BrowserText.label("当前","Here") : BrowserText.label("本目录","Here"),selected:isHome,target:home)
                } else if !isAll {
                    Button { showing = true } label: {
                        Text(title).lineLimit(1).truncationMode(.middle).font(.system(size:11,weight:.medium))
                            .padding(.horizontal,5).frame(maxWidth:width < 245 ? 38 : 66,minHeight:23)
                            .background(Color.accentColor.opacity(0.12),in:Capsule())
                    }.buttonStyle(.plain).foregroundStyle(Color.accentColor).help(title)
                }
            }
            shortcut(BrowserText.label("全部","All"),selected:isAll,target:nil)
            Button { term = ""; showing.toggle() } label: {
                HStack(spacing:2) {
                    if !extra.isEmpty && width > 260 { Text("+\(extra.count)") }
                    Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold))
                }.font(.system(size:10)).frame(minWidth:20,minHeight:24).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(BrowserText.label("全部索引","All indexed"))
                .help(BrowserText.label("全部索引","All indexed") + " · " + title)
                .popover(isPresented:$showing,arrowEdge:.bottom) { directoryList }
        }.fixedSize()
    }
    private var directoryList: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(BrowserText.label("全部索引","All indexed")).fontWeight(.semibold)
                Spacer()
                Text(model.query.isEmpty ? BrowserText.label("已索引项目","Indexed files") : BrowserText.label("全局结果中的文件","Files in top results"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField(BrowserText.label("查找目录","Find a folder"),text:$term)
                .textFieldStyle(.roundedBorder).focused($filtering)
                .onSubmit { if let url = filtered.first { set(url) } }
            ScrollView {
                LazyVStack(spacing:2) {
                    if term.isEmpty { row(nil); Divider() }
                    ForEach(filtered,id:\.path) { url in row(url) }
                    if filtered.isEmpty && !term.isEmpty {
                        Text(BrowserText.label("没有匹配的目录","No matching folders")).foregroundStyle(.secondary).padding()
                    }
                }
            }.frame(height:min(282,CGFloat(max(2,model.scopeLocations.count + 1))*30 + 8))
            Divider()
            Button(BrowserText.label("选择文件夹…","Choose folder…")) { choose() }
            ForEach(extra) { token in
                Button { model.setSearchTokens(model.searchTokens.filter { $0 != token }); showing = false; refocus() } label: {
                    Label(token.label,systemImage:"xmark.circle").lineLimit(1)
                }
            }
            Button(model.currentSearchIsBookmarked ? BrowserText.label("取消收藏","Unsave") : BrowserText.label("收藏搜索","Save Search")) {
                model.toggleBookmarkCurrentSearch(); showing = false; refocus()
            }.disabled(!model.hasQuery)
        }.buttonStyle(.plain).padding(14).frame(width:292)
            .onAppear { filtering = true }
            .task { counts = await model.scopeIndexCounts() }
            .onExitCommand { showing = false; refocus() }
    }
    private var filtered: [URL] {
        model.scopeLocations.filter { term.isEmpty || SpecialFolder.name(for:$0).localizedCaseInsensitiveContains(term) }
    }
    private func row(_ url:URL?) -> some View {
        let selected = url == nil ? isAll : model.filterFolders.contains(where: { $0.path == url?.path })
        let key = url?.path ?? ""
        let count = model.query.isEmpty ? counts[key] : (model.scopeReady ? model.scopeMatches[key] : nil)
        return Button { set(url) } label: {
            HStack(spacing:7) {
                Image(systemName:url == nil ? "square.grid.2x2" : "folder").frame(width:17)
                Text(url.map { SpecialFolder.name(for:$0) } ?? BrowserText.label("全部索引","All indexed"))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                if let count { Text(count.formatted()).monospacedDigit().font(.caption).foregroundStyle(.secondary) }
                if selected { Image(systemName:"checkmark").font(.caption).foregroundStyle(Color.accentColor) }
            }.padding(.horizontal,6).frame(height:28)
                .background(selected ? Color.accentColor.opacity(0.1) : .clear,in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(url?.path ?? BrowserText.label("全部索引","All indexed"))
    }
}

struct ScopeHints: View {
    @Environment(AppModel.self) private var model
    private var shown: [URL] {
        var choices = model.recommendedScopes
        if let url = model.filterFolder, let origin = model.searchHome, url.path != origin.path,
           model.filterFolders.count == 1, !choices.contains(where:{ $0.path == url.path }) {
            choices.insert(url,at:0)
        }
        return Array(choices.prefix(2))
    }
    var body: some View {
        let choices = shown
        let selectedOther = model.filterFolder != nil && model.searchHome?.path != model.filterFolder?.path
        if !choices.isEmpty {
            HStack(spacing:8) {
                Text(selectedOther ? BrowserText.label("搜索范围","Scope") : BrowserText.label("建议目录","Suggested folders")).foregroundStyle(.secondary).fixedSize()
                ForEach(choices,id:\.path) { url in
                    let selected = model.filterFolder?.path == url.path
                    Button {
                        model.changeSearchScope(url)
                        NotificationCenter.default.post(name: Self.resume,object:nil)
                    } label: {
                        HStack(spacing:4) {
                            Image(systemName:"folder").foregroundStyle(Color.accentColor)
                            Text(SpecialFolder.name(for:url)).lineLimit(1).truncationMode(.middle)
                            if model.scopeReady, let n = model.scopeMatches[url.path], n > 0 { Text(n.formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                        }.padding(.horizontal,7).frame(height:23)
                            .background(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045),in:Capsule())
                    }.buttonStyle(.plain).help(url.path)
                }
                Spacer(minLength:0)
            }.font(.system(size:12)).padding(.horizontal,13).padding(.vertical,4)
              .background(Color.clear.contentShape(Rectangle()).onTapGesture { model.closeFromBlankSpace() })
        }
    }
    static let resume = Notification.Name("omni.scope.resume")
}


@available(macOS 26.0, *)
private struct SmartActions: View {
    @Environment(AppModel.self) private var model
    let compact: Bool
    let hidden: Int
    private func mode(_ value: ResultViewMode, _ symbol: String, _ label: String) -> some View {
        Button { model.viewMode = value } label: {
            Image(systemName:symbol).font(.system(size:16,weight:.medium))
                .frame(width:34,height:30).contentShape(Rectangle())
                .background(model.viewMode == value ? Color.primary.opacity(0.09) : .clear,in:Capsule())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
    var body: some View {
        HStack(spacing:1) {
            if !compact && OrbitButton.modes.visible(hidden) {
                mode(.grid,"square.grid.2x2",BrowserText.label("图标","Icons"))
                mode(.list,"list.bullet",BrowserText.label("列表","List"))
            }
            if OrbitButton.more.visible(hidden) { Menu {
                if compact && OrbitButton.modes.visible(hidden) {
                    Button(BrowserText.label("图标","Icons")) { model.viewMode = .grid }
                    Button(BrowserText.label("列表","List")) { model.viewMode = .list }
                }
                if model.hasQuery || model.fileQuery != nil || model.filtersActive {
                    FilterItem()
                    Menu(BrowserText.label("排序方式","Sort By")) {
                        Picker("Sort", selection:Binding(get:{model.sortOrder},set:{model.sortOrder=$0})) {
                            ForEach(SortOrder.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                Button(BrowserText.label("共享…","Share…")) { SelectionShare.present(model.selectedURLsOrdered) }
                    .disabled(model.menuSelection.count == 0)
                Button(BrowserText.label("按文件搜索…","Search by File…")) { model.searchByFilePanel() }
                Button(BrowserText.label("文字识别","Transcribe a Document")) { model.ocrMode = true }
                Toggle(BrowserText.label("HTTP 服务","Serve over HTTP"), isOn:Binding(get:{model.serving.isOn},set:{model.serving.enabled=$0}))
                    .disabled(model.serving.pausedForBenchmark)
            } label: {
                Image(systemName:"ellipsis").font(.system(size:16,weight:.medium)).frame(width:31,height:30)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(BrowserText.label("更多操作","More actions")) }
        }.padding(3).glassEffect(.regular,in:Capsule())
    }
}
