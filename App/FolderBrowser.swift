// Modified by Marmot Go contributors from Omni 0.24.3.
import AppKit
import OmniKit
import SwiftUI

/// Browsing a folder, the way Finder does it. Selecting a folder in the drawer used to draw an
/// embedding map of it, which says nothing about what is IN the folder; this lists its contents,
/// folders first, and double-clicking a folder descends into it.
///
/// The browsed folder IS `AppModel.filterFolder`, deliberately, because that one property already
/// does everything this feature needs and had no UI reaching it:
///   - the store filter takes `folderPrefix`, so a search is already scoped to the subtree;
///   - `syncBoxFromFilters` already writes `in:"<path>"` into the search box;
///   - a `NavEntry` carries that box string, so back/forward already walks folders.
/// Introducing a second "current directory" would have meant keeping two things in step for no
/// gain - the dots were already there.
struct FolderBrowser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.controlActiveState) private var controlActive
    let folder: URL

    struct Entry: Identifiable, Hashable {
        let url: URL
        let isDirectory: Bool
        let modified: Date
        /// Modality as the index filed it (image/video/audio/text/scan) - the same vocabulary the
        /// filter menu uses. Empty for a folder.
        var kind: String = ""
        /// When Omni LAST indexed this file; for a folder, the newest stamp beneath it. 0 means the
        /// row predates the `indexed_at` column.
        var indexedAt: Date? = nil
        /// When Omni FIRST indexed it; for a folder, the oldest stamp beneath it. Differs from
        /// `indexedAt` exactly for files edited since they entered the index.
        var firstIndexedAt: Date? = nil
        /// Indexed files beneath a folder. 0 for a file.
        var fileCount: Int = 0
        var tags: [String] = []
        /// Bytes, or nil for a folder. Finder shows "--" rather than a size for a directory,
        /// because computing one means walking the whole subtree - it does not do that here and
        /// neither do we.
        let size: Int?
        var added: Date? = nil
        var id: URL { url }
        var applicationName: String? = nil
        var name: String { applicationName ?? (isDirectory ? SpecialFolder.name(for: url) : url.lastPathComponent) }
    }

    @State private var entries: [Entry] = []
    @State private var loading = true
    @State private var listingError: String?
    @State private var request = UUID()

    // Resolve display-only metadata off the main thread once per listing. A single-language
    // host may otherwise get English names from Launch Services on a Chinese desktop.
    nonisolated static func applicationLabel(_ url: URL) -> String? {
        guard url.pathExtension.lowercased() == "app",
              let metadata = try? url.resourceValues(forKeys: [.isDirectoryKey, .isApplicationKey]),
              metadata.isDirectory == true, metadata.isApplication == true else { return nil }
        var label = FileManager.default.displayName(atPath: url.path)
        if #available(macOS 15.4, *), let bundle = Bundle(url: url) {
            let languages = Locale.preferredLanguages.map { Locale.Language(identifier: $0) }
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                let value = bundle.localizedString(forKey: key, value: nil, table: "InfoPlist", localizations: languages)
                guard value != key, !value.isEmpty else { continue }
                label = value
                break
            }
        }
        if label.lowercased().hasSuffix(".app") { label.removeLast(4) }
        return label.isEmpty ? url.deletingPathExtension().lastPathComponent : label
    }

    // Read only this directory. The index supplies extra column values, never membership.
    nonisolated static func contents(_ folder: URL) throws -> [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey, .addedToDirectoryDateKey, .creationDateKey, .fileSizeKey]
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        return urls.map { url in
            let info = try? url.resourceValues(forKeys: keys)
            let dir = (info?.isDirectory ?? url.hasDirectoryPath) && info?.isPackage != true
            return Entry(url: url, isDirectory: dir, modified: info?.contentModificationDate ?? .distantPast,
                         kind: dir ? "" : url.pathExtension.lowercased(), size: dir ? nil : info?.fileSize, added: info?.addedToDirectoryDate ?? info?.creationDate ?? info?.contentModificationDate, applicationName: applicationLabel(url))
        }
    }
    /// Sampled twice a second by `followProgress`, never read from the model in a row.
    @State private var rowProgress: [String: AppModel.BrowseProgress] = [:]
    /// Indexed-file count per child folder as of the previous listing, and until when each folder
    /// that GREW should keep its ring. See `followProgress`.
    @State private var lastCounts: [String: Int] = [:]
    @State private var growingUntil: [String: Date] = [:]
    /// Which folder `lastCounts` describes. Without it the counts survived a navigation and every
    /// row of the folder you just opened looked like a brand-new one that had grown - a listing of
    /// rings, on a folder where nothing was happening at all.
    @State private var countsFolder: URL?
    @ObservedObject private var columns = BrowserColumnSettings.shared
    /// Sort lives HERE, not in the toolbar's Sort menu: that menu governs search RESULTS, which
    /// are ranked by relevance and have no header to click. A Finder window sorts by its columns.
    @AppStorage("local.directorySort") private var orders = Data()
    @State private var sort: BrowserSort = .name
    @State private var ascending = true
    /// The folder the sort was last set up for. The clipboard history opens newest first, which
    /// for its time-stamped names is Name descending; leaving it puts Finder's default back.
    @State private var sortFolder: URL?
    @State private var selected: URL?

    /// The listing in display order. STORED, and rebuilt only when the entries or the sort change:
    /// it was a computed property read from `body` (twice for an arrow key), so every render of a
    /// 1,158-entry folder - a selection, a progress tick, a view-mode switch - sorted it again with
    /// `localizedStandardCompare`.
    @State private var sorted: [Entry] = []
    /// Where the rows' last column ends, in window coordinates, for `BrowserHeader`'s padding.
    @State private var rowCellsMaxX: CGFloat = 0
    /// The width the gallery's grid is laid out in; see `GridColumns`.
    @State private var gridWidth: CGFloat = 0
    private static let gridMin: CGFloat = 88, gridSpacing: CGFloat = 8

    private var keyNav: KeyNav? {
        let rows = sorted
        guard !rows.isEmpty else { return nil }
        return KeyNav(
            count: rows.count,
            active: selected.flatMap { url in rows.firstIndex { $0.url == url } },
            columns: model.viewMode == .grid
                ? GridColumns.count(width: gridWidth, minimum: Self.gridMin, spacing: Self.gridSpacing) : 1,
            name: { rows[$0].name },
            select: { i, _ in select(rows[i]) },
            open: { if let url = selected, let e = rows.first(where: { $0.url == url }) { activate(e) } },
            quickLook: { model.toggleQuickLook() })
    }

    private func setEntries(_ next: [Entry]) {
        entries = next
        if omniPerfEnabled { model.browserListingForPerf = (folder.path, next.map(\.url.path)) }
        sorted = Self.order(next, by: sort, ascending: ascending)
    }

    /// Folders before files, then the column's order. `.relevance` has no meaning for a directory
    /// listing, so it reads as Name - which is also Finder's default.
    private static func order(_ entries: [Entry], by sort: BrowserSort, ascending: Bool) -> [Entry] {
        entries.sorted { a,b in
            if (sort == .name || sort == .column(.kind)) && a.isDirectory != b.isDirectory { return a.isDirectory }
            func compare<T: Comparable>(_ x:T,_ y:T) -> Int { x == y ? 0 : (x < y ? -1 : 1) }
            var cmp = 0
            switch sort {
            case .column(.kind): cmp = compare(a.url.pathExtension.lowercased(),b.url.pathExtension.lowercased())
            case .column(.dateModified): cmp = compare(a.modified,b.modified)
            case .column(.dateAdded): cmp = compare(a.added ?? .distantPast,b.added ?? .distantPast)
            case .column(.dateIndexed): cmp = compare(a.indexedAt ?? .distantPast,b.indexedAt ?? .distantPast)
            case .column(.size): cmp = compare(a.size ?? -1,b.size ?? -1)
            case .column(.filesIndexed): cmp = compare(a.fileCount,b.fileCount)
            case .column(.tags): cmp = compare(a.tags.joined(),b.tags.joined())
            default: break
            }
            if cmp == 0 { cmp = a.name.localizedStandardCompare(b.name).rawValue }
            return ascending ? cmp < 0 : cmp > 0
        }
    }

    private func restoreSort() {
        let value = DirectorySortMenu.read(orders,folder)
        sort = BrowserColumn(rawValue:String(value.dropFirst())).map { .column($0) } ?? .name
        ascending = value.hasPrefix("+")
        sorted = Self.order(entries,by:sort,ascending:ascending)
    }

    var body: some View {
        VStack(spacing: 0) {
            if loading && entries.isEmpty {
                Spacer(); ProgressView().controlSize(.small); Spacer()
            } else if entries.isEmpty {
                Spacer()
                CenteredStatus(symbol: CenteredStatus.moleEmpty, title: listingError == nil ? BrowserText.ui("Empty folder") : BrowserText.ui("Folder unavailable"), subtitle: listingError ?? "")
                if listingError != nil { Button("Retry") { Task { await reload() } } }
                Spacer()
            } else if model.viewMode == .grid {
                gridBody
            } else {
                listBody
            }
        }
        // QUICK LOOK, which this view never had. `.quickLookPreview` and the Space monitor were
        // attached only in the results list, so in the browser Space did nothing and Cmd-Y set
        // `previewURL` with nothing on screen to present it - the feature looked broken because
        // half of it was missing here, not because the selection was wrong.
        .quickLookPreview(Binding(get: { model.previewURL },
                                  set: { if $0 != model.previewURL { model.previewURL = $0 } }))
        // Finder's content-view keys, in both layouts: see ContentKeyMonitor.
        .background(ContentKeyMonitor(nav: { keyNav }, isPreviewOpen: { model.previewURL != nil }))
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .contentShape(Rectangle())
        .contextMenu { if model.liveDirectory == folder { DirectoryMenu(folder:folder) } }
        .onChange(of: orders) { restoreSort() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("local.selectDirectory"))) { _ in
            if model.activeDirectory == folder { model.selectPaths(sorted.map { $0.url.path }); selected = sorted.first?.url }
        }
        .task(id: folder) { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !loading { Task { await reload(quiet: true) } }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            if listingError != nil { Task { await reload() } }
        }
        // Tags and the indexed figures are fetched only while a column shows them, so switching one
        // on has to load it: only Tags did, and folders read 0 until the next reload.
        .onChange(of: columns.visible) { old, now in
            let fetched: [BrowserColumn] = [.tags, .filesIndexed, .dateIndexed, .dateAdded]
            if fetched.contains(where: { now.contains($0) && !old.contains($0) }) { Task { await reload(quiet: true) } }
        }
        // The model drops its selection when the folder changes. A row left lit here looked selected
        // with Space and Share dead until the next click.
        .background(SelectionPruneWatcher { selected = nil })
        // Something removed files behind our back (a trash, an ignore rule): re-list rather than
        // leave a row pointing at a file that is gone.
        .onChange(of: model.browserReloadTick) { _, _ in Task { await reload(quiet: true) } }
        .task(id: folder) { await followIndexing() }
        .task(id: folder) { await followProgress() }
        // PerfScript's `bsort:` step, as a header click. Nothing else posts it.
        .onReceive(NotificationCenter.default.publisher(for: .omniPerfBrowseSort)) { note in
            guard let key = note.object as? String else { return }
            clickHeader(key == "name" ? .name : BrowserColumn(rawValue: key).map { .column($0) } ?? .name)
        }
    }

    // MARK: - Bodies

    /// The list under the shared column header (`BrowserHeader`, as a safe-area bar).
    private var listBody: some View {
        listCore.columnHeader {
            BrowserHeader(columns: columns.visible, sort: sort, ascending: ascending, rowCellsMaxX: rowCellsMaxX,
                          click: clickHeader) { columnMenu }
        }
    }

    private var listCore: some View {
        ScrollViewReader { proxy in
            // INSET, and with a real `selection:` binding. Both halves matter and both were wrong
            // before. `.plain` maps to NSTableView's full-width style, whose selection is
            // full-bleed and square, so a binding drew that square underneath our inset rounded
            // fill and showed as blue past the corner radius - which is why the binding had been
            // dropped. `.inset` is the style Finder uses: AppKit then draws the selection rounded
            // and inset itself, at the same geometry we draw, so the two coincide.
            //
            // The payoff is the RIGHT-CLICK highlight, which SwiftUI gives no way to shape on
            // macOS - `.contentShape(.contextMenuPreview, _)` is iOS-only. AppKit draws it in the
            // table's own style, so under `.plain` it was a 22pt square full-bleed band against
            // the selection's rounded 20pt, and under `.inset` it is 20pt with the same 5,3,2,1
            // corner profile the selection has. Measured against Finder on the same display:
            // identical.
            //
            // A tap gesture used to swallow the click a binding needs, which is the other reason
            // it was dropped; the single tap is a `simultaneousGesture` now and does not.
            List(sorted, selection: $selected) { entry in
                let isSelected = model.selectedPaths.contains(entry.url.path)
                let lit = isSelected && controlActive == .key
                HStack(spacing: 0) {
                    // 16pt, Finder's list-view icon size. 18 was a touch larger and, with the row
                    // insets below, was what made our rows a 26pt pitch against Finder's 20.
                    // A file's row icon is the one the search list draws (a picture's own image, a
                    // document as QuickLook's icon mode draws it), not its type's: a folder of
                    // photos listed as a column of identical PNG icons (full test 2026-11-03).
                    // Folders keep their own icons.
                    Group {
                        if entry.isDirectory {
                            Image(nsImage: icon(entry)).resizable()
                        } else {
                            Thumbnail(path: entry.url.path, side: BrowserMetrics.icon, corner: 3)
                        }
                    }
                    .frame(width: BrowserMetrics.icon, height: BrowserMetrics.icon)
                    .padding(.trailing, BrowserMetrics.iconGap)
                    Text(entry.name).readingFont().lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(lit ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    Spacer(minLength: 8)
                    // Finder's iCloud status, at the trailing edge of the name column.
                    if !entry.isDirectory {
                        CloudBadge(path: entry.url.path,
                                   tint: lit ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                            .padding(.trailing, 4)
                    }
                    // THE TRAILING EDGE OF THE NAME COLUMN, where the sidebar puts the same pie at
                    // the trailing edge of its row. Between the name and the first fixed column, so
                    // it never overlaps a value and never moves when columns are turned on or off.
                    // `p.wedge != nil`: while a folder is still being counted there is no k of n,
                    // and the padding below would otherwise reserve a column for a ring that is
                    // not drawn. See CloudSyncPie.
                    if entry.isDirectory, let p = rowProgress[entry.url.path], p.wedge != nil {
                        CloudSyncPie(fraction: p.wedge, tint: lit ? .white : .secondary)
                            .help(p.help)
                            .padding(.trailing, 6)
                    }
                    ForEach(columns.visible) { col in
                        cell(col, entry)
                            .readingFont(12).monospacedDigit()
                            .foregroundStyle(lit ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                            .lineLimit(1).truncationMode(.middle)
                            .modifier(ColumnSlot(col: col, alignment: col.alignment))
                    }
                }
                .padding(.leading, BrowserMetrics.rowLead)
                .padding(.trailing, BrowserMetrics.rowTrail)
                .reportsCellsMaxX($rowCellsMaxX)
                // Hit shape only. It does NOT govern the right-click highlight on macOS: that is
                // drawn by AppKit as a square, full-bleed rect, measured as a 22pt band with an
                // all-zero corner profile against the selection's rounded 20pt. SwiftUI's
                // `.contentShape(.contextMenuPreview, _)` would shape it, and is iOS-only.
                .contentShape(RoundedRectangle(cornerRadius: BrowserMetrics.selectionRadius))
                // Finder's right-click highlight is a ROUNDED rect, the same shape as the row's
                // selection. Without this the context-menu highlight is a hard rectangle with
                // square corners sitting inside a list whose every other highlight is rounded.
                // Both taps are ours. A tap gesture of ANY kind on a row swallows the click
                // `List(selection:)` needs - verified with a double-tap alone, which also selected
                // nothing - so the selection is set and drawn here. Finder's treatment exactly:
                // the whole row filled with the accent colour and every label turned white.
                // Drags the file or folder out of Omni, Finder-style (see FileDrag). The browser
                // selects one row, so a drag carries the row it starts on.
                .fileDragSource { select(entry); return [entry.url.path] }
                .onTapGesture(count: 2) { activate(entry) }
                .simultaneousGesture(TapGesture().onEnded { clicked(entry) })
                .contextMenu { menu(entry) }
                .tag(entry.url)
                // Finder's list draws no rules between rows, and a folder listing is not a table.
                .listRowSeparator(.hidden)
                // NOT full-bleed. Measured off Finder: the fill is the full row HEIGHT but inset
                // ~8pt at each end with a ~4pt corner radius - at the row's first and last scanline
                // it is 4px narrower on each side than at its middle, which is a rounded rect.
                // (The alternating bands behind it ARE full-bleed; only the selection is inset.)
                .listRowBackground(
                    RoundedRectangle(cornerRadius: BrowserMetrics.selectionRadius)
                        .fill(BrowserMetrics.selectionFill(isSelected, key: controlActive == .key))
                        .padding(.horizontal, BrowserMetrics.selectionInset)
                )
                // Horizontal insets ZEROED, with the padding applied inside the row instead (see
                // the HStack above): List's own horizontal inset is not a number you can read back,
                // and leaving any of it in place is what left the header and the rows 9pt apart.
                .listRowInsets(EdgeInsets())
            }
            // Finder's rows repeat every 20pt. Ours came out at 24 because that is SwiftUI's
            // default minimum row height on macOS, not because of anything in the row - a 16pt
            // icon with no padding still measured 24. Negative row insets did not move it; this is
            // the knob that does.
            // Keys: ContentKeyMonitor. The List does not own the selection, so it does not scroll
            // to it either.
            .onChange(of: selected) { _, url in if let url { proxy.scrollTo(url) } }
            .environment(\.defaultMinListRowHeight, BrowserMetrics.rowHeight)
            .modifier(ClearBrowserBlank(table:true) { selected = nil })
            .modifier(SoftTopScrollEdge(underHeader: true))
            .alternatingRowBackgrounds()
            // INSET, for the right-click highlight - see the note on `listCore` above, which is
            // where that trade is argued.
            //
            // THIS COMMENT USED TO SAY "PLAIN, not `.inset`" AND DESCRIBE THIS BUG. The style
            // changed for the highlight and the comment stayed, so the file simultaneously said
            // the inset style walks the values out of line with the titles and used it - and it
            // did, by 7pt, until somebody looked at the screen. `BrowserMetrics.listInset` is
            // what compensates and it has to match whichever style is set here.
            .listStyle(.inset)
        }
    }

    /// A header click, as Finder does it: sort by that column, or reverse it if it already is.
    /// Right-click on the header chooses the columns (`columnMenu`).
    private func clickHeader(_ target: BrowserSort) {
        if sort == target { ascending.toggle() } else { sort = target; ascending = target == .name || target == .column(.kind) }
        orders = DirectorySortMenu.write(orders,folder,sort,ascending)
        sorted = Self.order(entries, by: sort, ascending: ascending)
    }

    /// The header's right-click menu. Name is absent on purpose - Finder will not let you turn it
    /// off either, because a row with no name is not a row.
    @ViewBuilder private var columnMenu: some View {
        // A Toggle, which a menu draws as Finder's own checkmark column. A checkmark ICON on the
        // "on" rows and plain text on the rest read as a half-iconed menu on Tahoe.
        ForEach(BrowserColumn.folderBrowserChoices) { col in
            Toggle(col.title, isOn: Binding(
                get: { columns.isOn(col) },
                set: { _ in
                    columns.toggle(col)
                }))
        }
    }

    /// One cell. A folder has no size or kind and a file has no file count, and both say so with
    /// Finder's "--" rather than a blank that reads as missing data.
    @ViewBuilder private func cell(_ col: BrowserColumn, _ e: Entry) -> some View {
        switch col {
        case .kind:
            Text(e.isDirectory ? BrowserText.ui("Folder") : (FileKind(rawValue: e.kind)?.singular ?? e.url.pathExtension.uppercased()))
        case .dateModified:
            Text(e.modified == .distantPast ? "--" : e.modified.formatted(date: .abbreviated, time: .shortened))
        case .dateAdded:
            Text(e.added.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "--")
        case .dateIndexed:
            Text(e.indexedAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "--")
        case .size:
            Text(e.size.map(ByteSize.file) ?? "--")
        case .filesIndexed:
            Text(e.isDirectory ? e.fileCount.formatted() : "--")
        case .tags:
            Text(e.tags.isEmpty ? "--" : e.tags.joined(separator: ", "))
        case .folder:
            Text(folder.lastPathComponent)
        case .match, .excerpt, .dimensions, .duration, .relevance:   // search-only, never offered here
            Text("--")
        }
    }

    private var gridBody: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.gridMin), spacing: Self.gridSpacing)],
                      spacing: Self.gridSpacing) {
                ForEach(sorted) { entry in
                    let isSelected = model.selectedPaths.contains(entry.url.path)
                    VStack(spacing: 6) {
                        galleryIcon(entry)
                            // Same indicator as the list, badged on the icon's trailing corner -
                            // a grid cell has no name column to hang it off.
                            .overlay(alignment: .bottomTrailing) {
                                // Same `wedge != nil` test as the list: without it the badge's
                                // own backing circle is drawn around nothing.
                                if entry.isDirectory, let p = rowProgress[entry.url.path], p.wedge != nil {
                                    CloudSyncPie(fraction: p.wedge)
                                        .background(Circle().fill(.background))
                                        .help(p.help)
                                }
                            }
                            .galleryTile(isSelected)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(entry.name).readingFont().lineLimit(2).truncationMode(.middle).help(entry.name)
                                .multilineTextAlignment(.center)
                            if !entry.isDirectory { CloudBadge(path: entry.url.path) }
                        }
                            .galleryName(isSelected)
                    }
                    // TOP, NOT CENTRE. A name wraps to one line or two, so cells in a row are
                    // different heights, and LazyVGrid centres the shorter ones - which puts their
                    // icons lower than their neighbours' and reads as a ragged grid. Finder keeps
                    // every icon on one line by reserving the name's space; pinning the cell to the
                    // top of its row is the same result without guessing a fixed name height.
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(6)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .fileDragSource { select(entry); return [entry.url.path] }
                    .reportResultFrame(entry.url.path, in:"orbit.viewport",view:"grid")
                    .onTapGesture(count: 2) { activate(entry) }
                    .simultaneousGesture(TapGesture().onEnded { clicked(entry) })
                    .contextMenu { menu(entry) }
                    .id(entry.url)
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { w in
                if abs(w - gridWidth) > 0.5 { gridWidth = w }
            }
            .padding(14)
        }
        .modifier(ClearBrowserBlank(table:false) { selected = nil })
        .onChange(of: selected) { _, url in
            if let url { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(url) } }
        }
        }
    }

    /// A FILE here offers exactly what the same file offers in the search results - one builder,
    /// `FileMenuItems`, so the two lists cannot drift apart. This menu used to carry two items
    /// against the results' twelve, which made the browser feel like a lesser view of the same
    /// files. A FOLDER keeps its own menu: folders never appear in search results, and descending,
    /// scoping a search and visualizing an embedding subtree have no counterpart there.
    @ViewBuilder private func menu(_ entry: Entry) -> some View {
        if model.liveDirectory == folder {
            DirectoryMenu(folder:folder,item:entry.url,directory:entry.isDirectory)
            Divider()
            Menu(BrowserText.label("索引","Index")) {
                if entry.isDirectory { FolderMenuItems(url:entry.url) }
                else { FileMenuItems(path:entry.url.path,kind:entry.kind) }
            }
        } else if entry.isDirectory { FolderMenuItems(url:entry.url) }
        else { FileMenuItems(path:entry.url.path,kind:entry.kind) }
    }

    /// Selection is BOTH local and in the model. Local drives this list's own highlight; the model
    /// is what every selection-driven action in the app already reads - Share in the toolbar, the
    /// File menu, Quick Look - so without this half of it a browsed file could be clicked but not
    /// acted on from anywhere outside this view.
    private func clicked(_ entry: Entry) {
        let flags = NSEvent.modifierFlags
        ContentKeyMonitor.takeKeyboard()
        if flags.contains(.command) {
            model.toggleSelection(entry.url.path)
            selected = sorted.first { $0.url.path == model.selection }?.url
        } else if flags.contains(.shift), let anchor = selected, let a = sorted.firstIndex(where: { $0.url == anchor }), let b = sorted.firstIndex(where: { $0.url == entry.url }) {
            model.selectPaths(sorted[min(a,b)...max(a,b)].map { $0.url.path })
        } else { select(entry) }
    }

    private func select(_ entry: Entry) {
        ContentKeyMonitor.takeKeyboard()
        selected = entry.url
        model.selectSingle(entry.url.path)
    }

    /// Double-click: a folder descends, a file opens. Exactly Finder's contract, and the one
    /// people already have in their hands.
    private func activate(_ entry: Entry) {
        if entry.isDirectory { model.enterFolder(entry.url) } else { PhotoActions.open(entry.url.path) }
    }

    /// The list's row icon, per PATH so a folder's own icon (Downloads, Desktop, an app bundle)
    /// survives. Fetched once: it asked the icon services daemon for every visible row on every
    /// render, and resized the image it was handed each time.
    private func icon(_ entry: Entry) -> NSImage {
        let key = entry.url.path as NSString
        if let hit = Self.rowIcons.object(forKey: key) { return hit }
        let image = NSWorkspace.shared.icon(forFile: entry.url.path)
        image.size = NSSize(width: 48, height: 48)
        Self.rowIcons.setObject(image, forKey: key)
        return image
    }

    private static let rowIcons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 4096
        return cache
    }()

    /// One icon for every folder, fetched once. `NSWorkspace.icon(forFile:)` hits the icon
    /// services daemon per call, and a gallery of a few hundred directories asks it a few hundred
    /// times for the same picture.
    private static let folderIcon: NSImage = {
        let image = NSWorkspace.shared.icon(for: .folder)
        image.size = NSSize(width: 64, height: 64)
        return image
    }()

    /// A gallery of type icons is not a gallery. Files get the app's real thumbnail view - the
    /// same QuickLook-backed, memory-bounded cache the results list uses, which already falls
    /// back to the type icon when QuickLook has nothing. Folders keep the folder icon, as Finder
    /// does, and skip the well and border so they do not read as boxed files.
    @ViewBuilder private func galleryIcon(_ entry: Entry) -> some View {
        if entry.isDirectory {
            Image(nsImage: Self.folderIcon)
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)
        } else {
            Thumbnail(path: entry.url.path, side: 52, corner: 5)
        }
    }

    // MARK: - Loading

    /// The pies, sampled on a timer into `@State` rather than read from the model inside a row.
    ///
    /// `AppModel.progress` is ONE observable property that changes on every indexed file - hundreds
    /// a second - so a row that reads it makes the whole listing re-render at that rate. Two
    /// samples a second is faster than the eye needs from a progress indicator and costs a dict
    /// build over the visible rows; the dict is only assigned when it actually changed, so a
    /// listing with nothing indexing under it re-renders not at all.
    private func followProgress() async {
        while !Task.isCancelled {
            let now = Date()
            // Nothing indexing, nothing queued, no folder still marked as growing: no row can have
            // a ring, so skip the walk over every subfolder.
            if !model.mayHaveBrowseProgress, !growingUntil.values.contains(where: { $0 > now }) {
                if !rowProgress.isEmpty { rowProgress = [:] }
                try? await Task.sleep(for: .milliseconds(500))
                continue
            }
            let next = Dictionary(uniqueKeysWithValues: entries.lazy
                .filter(\.isDirectory)
                .compactMap { e -> (String, AppModel.BrowseProgress)? in
                    // A real clock wins: a row that IS an indexed root has a true percentage.
                    if let p = model.browseProgress(forFolder: e.url.path) { return (e.url.path, p) }
                    // Otherwise: is this folder's own count climbing? If so it shows the clock of
                    // the pass filling it - an empty ring that never fills is not progress, and a
                    // per-subfolder percentage would need a denominator the index does not have.
                    guard let until = growingUntil[e.url.path], until > now else { return nil }
                    guard let encl = model.enclosingRootProgress(forFolder: e.url.path) else {
                        return (e.url.path, .indeterminate)
                    }
                    guard let f = encl.fraction else { return (e.url.path, .indeterminate) }
                    return (e.url.path, .borrowed(root: encl.root, fraction: f))
                })
            if next != rowProgress { rowProgress = next }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Re-runs the listing while an index pass is working at or under the folder on screen, so the
    /// Files Indexed counts and any new rows appear as they land rather than only on a revisit.
    ///
    /// PACED BY WHAT THE QUERY COSTS, not by a fixed interval. `indexedChildrenDetailed` walks the
    /// whole subtree of the browsed folder, and measured idle it runs 0.7 ms on a 105-file folder,
    /// 66 ms on 65k, 417 ms on 23k with many files at the top level, and 2.4 SECONDS on a 2.4M-file
    /// root. A 2 s poll would have spent most of that root's wall clock re-listing it. So each round
    /// sleeps for 20x the time the last one took (floor 1.5 s, ceiling 30 s), holding the duty cycle
    /// at about 5% whatever the folder: 1.5 s on a small one, ~8 s on Downloads, ~48 s on a
    /// 2.4M-file backup. It self-corrects as the store gets busier, too, because it measures the
    /// real elapsed time rather than a number baked in here.
    ///
    /// It no longer has to protect the INDEXER from this poll - the browse runs on the store's
    /// read-only connection now, not on the serial queue the indexer writes on. What is left to
    /// ration is CPU, which is why the backoff stays.
    private func followIndexing() async {
        var lastCost: TimeInterval = 0
        while !Task.isCancelled {
            let delay = min(30, max(1.5, lastCost * 20))
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, model.isIndexingUnder(folder: folder.path) else {
                lastCost = 0            // idle: come back at the floor as soon as work starts
                continue
            }
            let t0 = Date()
            await reload(quiet: true)
            lastCost = Date().timeIntervalSince(t0)
        }
    }

    /// `quiet` skips the loading flag: a background refresh must not flash the spinner over a
    /// listing that is already on screen.
    private func reload(quiet: Bool = false) async {
        guard folder == model.filterFolder else { return }
        let token = UUID()
        request = token
        if !quiet { loading = true; setEntries([]) }
        if sortFolder != folder {
            let clip = AppModel.clipboardDirectory
            if folder == clip { sort = .name; ascending = false }
            else { restoreSort() }
            sortFolder = folder
        }
        let url = folder
        let listing = await Task.detached(priority: .userInitiated) { Result { try Self.contents(url) } }.value
        guard request == token, url == model.filterFolder else { return }
        guard case .success(var live) = listing else {
            if case .failure(let error) = listing { listingError = error.localizedDescription }
            setEntries([]); loading = false; model.browsingFolderShown = url
            return
        }
        listingError = nil
        let meta = await model.indexedChildrenDetailed(of: url, aggregates: false)
        let indexed = Dictionary(meta.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let tags = columns.isOn(.tags) ? await model.tags(inFolder: url) : [:]
        guard request == token, url == model.filterFolder else { return }
        for i in live.indices {
            let path = live[i].url.path
            live[i].tags = tags[path] ?? []
            guard let c = indexed[path] else { continue }
            live[i].kind = c.kind
            if c.indexedAt > 0 { live[i].indexedAt = Date(timeIntervalSince1970: c.indexedAt) }
            if c.firstIndexedAt > 0 { live[i].firstIndexedAt = Date(timeIntervalSince1970: c.firstIndexedAt) }
            live[i].fileCount = c.fileCount
        }
        if !model.selectedPaths.isEmpty {
            let retained = live.map { $0.url.path }.filter { model.selectedPaths.contains($0) }
            if retained.count < model.selectedPaths.count {
                if retained.isEmpty { model.applyMarqueeSelection([]); selected = nil } else { model.selectPaths(retained) }
            }
        }
        let reveal = model.pendingReveal
        model.pendingReveal = []
        setEntries(live)
        // NOT noteGrowth() HERE. This pass carries fileCount 0 for every folder - the counts are
        // the expensive half, fetched below - so comparing it against the previous listing's real
        // numbers makes every folder look like it grew the moment they arrive, and the whole
        // listing sprouts progress rings. The growth signal is only meaningful once the counts are
        // real, so it runs at the end of phase two.
        // The rows for THIS folder are now the ones on screen, so the toolbar may rename itself.
        model.browsingFolderShown = url
        loading = false
        if !reveal.isEmpty {
            let byPath = Dictionary(live.map { ($0.url.path, $0.url) }, uniquingKeysWith: { first, _ in first })
            let targets = reveal.compactMap { byPath[$0] }
            selected = nil
            // Wait until the list/grid and its scroll reader have mounted.
            DispatchQueue.main.async {
                guard request == token, model.liveDirectory == url || model.filterFolder == url else { return }
                if let first = targets.first {
                    model.selectPaths(targets.map { $0.path })
                    selected = first
                } else { NSSound.beep() }
            }
        }

        // Now the expensive half, only if the column that shows it is actually on. A superseded
        // folder drops out here as well: the walk still runs (it is already on the store queue),
        // but its answer is not applied to a listing that has moved on.
        guard columns.isOn(.filesIndexed) || columns.isOn(.dateIndexed)
                || columns.isOn(.dateAdded) else {
            // No counts will arrive, so rebase here instead - otherwise the next folder's listing
            // would be compared against whatever counts this one last held.
            countsFolder = folder
            lastCounts = [:]
            growingUntil = [:]
            return
        }
        let counts = await model.folderCounts(under: url)
        guard request == token, url == model.filterFolder, !counts.isEmpty else { return }
        // On a copy, assigned once. Writing `entries[i]` on the @State array copied the whole
        // listing for every folder in it.
        var next = entries
        for i in next.indices where next[i].isDirectory {
            if let a = counts[next[i].url.lastPathComponent] {
                next[i].fileCount = a.count
                if a.newest > 0 { next[i].indexedAt = Date(timeIntervalSince1970: a.newest) }
                if a.oldest > 0 { next[i].firstIndexedAt = Date(timeIntervalSince1970: a.oldest) }
            }
        }
        setEntries(next)
        noteGrowth()
    }

    /// Which child folders gained indexed files since the last listing. THIS is the ring's signal.
    ///
    /// `progress.currentPath` was tried first and is too narrow to be useful: a pass interleaves
    /// roots and moves through a tree far faster than anyone can open a folder, so by the time a
    /// listing is on screen the one current file is almost always somewhere else - instrumented
    /// over several minutes it never once landed inside the folder being browsed. Marking every
    /// descendant of a working root instead was the other extreme: 25 identical rings that never
    /// move. A count that WENT UP is neither - it is the same number the user is watching, so the
    /// ring appears on exactly the rows whose figures are climbing, and nowhere else.
    ///
    /// `HOLD` outlives one refresh on purpose: consecutive listings can be tens of seconds apart on
    /// a large folder (see `followIndexing`), and a ring that blinked out between them would read
    /// as stopped. A folder that is still filling re-arms it on the next listing.
    private func noteGrowth() {
        let now = Date()
        if countsFolder != folder {
            countsFolder = folder
            lastCounts = Dictionary(uniqueKeysWithValues:
                entries.lazy.filter(\.isDirectory).map { ($0.url.path, $0.fileCount) })
            growingUntil = [:]
            return                      // the first listing is a baseline, not a change
        }
        var counts: [String: Int] = [:]
        for e in entries where e.isDirectory {
            counts[e.url.path] = e.fileCount
            let before = lastCounts[e.url.path]
            // Grew, or turned up for the first time already holding files - a folder that appears
            // mid-pass is the clearest case of one being filled right now.
            if e.fileCount > (before ?? 0) {
                growingUntil[e.url.path] = now.addingTimeInterval(Self.growthHold)
            }
        }
        lastCounts = counts
        growingUntil = growingUntil.filter { $0.value > now }
    }

    private static let growthHold: TimeInterval = 45

}

/// In a view of its own, so the browser's body does not depend on the model's selection.
private struct SelectionPruneWatcher: View {
    @Environment(AppModel.self) private var model
    let pruned: () -> Void
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: model.selection) { _, now in if now == nil { pruned() } }
    }
}
