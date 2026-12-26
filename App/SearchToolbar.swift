// Modified by Marmot Go contributors from Omni 0.24.3.
import SwiftUI
import AppKit
import OmniKit

/// The window toolbar outside search's OCR mode. A modifier of its own so that SwiftUI re-runs it
/// only when something it shows changes: as part of `ContentView.body` it was rebuilt on every
/// evaluation of the window, and each rebuild made AppKit re-lay out the items.
///
/// EACH ITEM IS A VIEW OF ITS OWN, and this body reads only what adds or removes an item. Every
/// item's content used to be built here, so everything it showed was read here too: a row clicked
/// (the share item's state), a query with a filter (the whole filter menu), a bookmark, a sort -
/// any one of them rebuilt every item, and AppKit laid the toolbar out again. Counted per step,
/// a filtered query rebuilt all six items; now the one whose state changed redraws.
struct SearchToolbar: ViewModifier {
    @Environment(AppModel.self) private var model: AppModel
    @Binding var columns: NavigationSplitViewVisibility
    /// What the detail pane is browsing, decided by `ContentView` (a query always wins).
    let browse: BrowseMode
    let onEdit: (String) -> Void
    let suggest: (String) -> [ContentView.Suggestion]
    @State private var paneWidth: CGFloat = 490

    enum BrowseMode: Equatable { case none, recents, clipboardOff, screenshots, photos, folder }
    private var showsBrowser: Bool { browse == .recents || browse == .photos || browse == .folder }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded(.down) } action: { width in
                if width > 0 { paneWidth = width }
            }
            .toolbar {
                if #available(macOS 26.0, *), model.usesCenteredSearch {
                    ToolbarItem(id: "omni.smartNavigation", placement: .navigation) {
                        SmartNavigation(browse: browse, onEdit: onEdit, suggest: suggest)
                            .padding(.leading, model.sidebarShown ? 9 : 0)
                            .frame(width: max(250, paneWidth - (model.sidebarShown ? 17 : 118)), height: 40)
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    toolbar
                }
            }
    }

    // MARK: - Toolbar

    // On Tahoe, place the filter with sort/view (trailing) so the three result controls share one
    // Liquid Glass pill; on earlier macOS keep it leading so the existing toolbar layout is untouched.
    private var filterPlacement: ToolbarItemPlacement {
        if #available(macOS 26.0, *) { return .primaryAction } else { return .automatic }
    }

    /// Search by a file, and share what is selected - the same pair, in the same order, that OCR
    /// mode puts next to its own search field (`ocr.open`, `ocr.share`). This USED to be a glyph
    /// installed inside the search field itself, which had two problems: it was invisible as an
    /// affordance, and it had to hide whenever the field held text, so it disappeared exactly when
    /// a query was on screen. A toolbar button is always there and always the same size.
    /// Tahoe lays the trailing cluster out after its `ToolbarSpacer`. macOS 14/15 have no spacer
    /// that survives (a SwiftUI `Spacer` item is dropped, an injected `.flexibleSpace` is pruned on
    /// every state change, and a stretched item's width request pushes its neighbours into the
    /// overflow menu), so there the trailing items say `.primaryAction`, which puts them on the
    /// trailing side of the leading group. Verified on macOS 15.7 in a VM.
    private var trailingPlacement: ToolbarItemPlacement {
        if #available(macOS 26.0, *) { return .automatic }
        return .primaryAction
    }

    @ToolbarContentBuilder private var fileActions: some ToolbarContent {
        ToolbarItem(id: "search.open", placement: trailingPlacement) {
            Button { model.searchByFilePanel() } label: {
                // `folder`, the same symbol OCR's Open Document uses. The two are the same verb.
                Label("Search by File\u{2026}", systemImage: "folder")
            }
            .help(BrowserText.ui("Search by File") + "  ⇧⌘O")
            .accessibilityLabel("Search by File")
        }
        ToolbarItem(id: "search.share", placement: trailingPlacement) { ShareItem() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(id: "nav.title", placement: .navigation) { NavTitleItem(browse: browse) }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(id: "nav.title", placement: .navigation) { NavTitleItem(browse: browse) }
            // macOS 14/15: the window title is hidden (the tuner), and the title item was what
            // filled the free space - without it the search field packed against the leading
            // buttons. An empty centre item takes that job: AppKit gives a principal item flexible
            // room on both sides. Checked on 15.7 in search, results and OCR mode; the window keeps
            // its name "Omni" for the Window menu and Mission Control.
            // AppKit keeps a centre item centred by shrinking what is beside it, the search field
            // first; the tuner holds the field at its own width, so the centre item gives way (#31).
            ToolbarItem(id: "center", placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        // Flexible space after back/forward pushes every other control to the trailing edge (chevrons
        // own the left, everything else is right-aligned), and on Tahoe it's also the correct separator
        // between Liquid Glass toolbar groups - the leading chevron pill and the trailing control pills
        // read as distinct glass surfaces.
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible)
        }
        // NO SPACER PRE-TAHOE, AND NONE IS NEEDED ANY MORE. This used to say the tuner inserted an
        // AppKit `.flexibleSpace` item to do the same job; it did once, and 692c238 took that
        // machinery out with the in-field search-by-file button while leaving the claim here - so
        // the comment described code that had not existed for a while. A SwiftUI
        // `ToolbarItem { Spacer() }` is genuinely dropped on macOS 14/15 (verified against the live
        // NSToolbar's item list), which is why the AppKit item was there.
        //
        // Pre-Tahoe the trailing cluster is `.primaryAction` instead - see `trailingPlacement`.
        if !showsBrowser && !model.hasQuery && !model.awaitingNextQuery {
            ToolbarItem(id: "ocr.mode", placement: .primaryAction) { OCRModeItem() }
            ToolbarItem(id: "serve.mode", placement: .primaryAction) { ServeItem() }
        }
        // Progressive disclosure: the filter/sort/view chrome appears with the first results - hidden,
        // not greyed out, during onboarding and in the idle state before any search - and then STAYS
        // while the window searches (AppModel.resultControlsShown: taking it out at every clear and
        // putting it back at the next search was ~185 ms of main thread a time; Han, 2026-11-03).
        // In an empty box it still acts: it sets the next search's filters, order and view.
        // Exception: the filter menu is reachable whenever a filter is active, before any search too.
        // NOT WHILE BROWSING. Entering a folder sets `filterFolder`, which makes `filtersActive`
        // true, so this menu used to appear over a browser whose listing it cannot change - the
        // browser lists indexed children, not filtered results. Inert chrome. (The star stays:
        // bookmarking a browsed folder saves a state you can actually return to.)
        // `resultControlsShown` FIRST: while it holds, `filtersActive` is never read here, so a
        // filter turned on or off redraws the menu's own item and nothing else.
        if model.phase == .ready, !model.ocrMode, !showsBrowser, browse != .clipboardOff, browse != .screenshots,
           model.resultControlsShown || model.filtersActive {
        // Filter joins sort/view in the trailing placement so on Tahoe the three result controls
        // share ONE Liquid Glass pill (search-by-file + bookmark form the other). filterPlacement
        // keeps filter leading on pre-26 so the Sequoia toolbar layout is unchanged.
        ToolbarItem(placement: filterPlacement) { FilterItem() }
        }
        // Result presentation - sort + view.
        //
        // SORT IS SEARCH-ONLY. It orders RESULTS, which are ranked; a browser sorts by clicking a
        // column header (see FolderBrowser) and this menu does nothing there. It used to be shown
        // while browsing, where it was inert chrome.
        //
        // VIEW IS BOTH. A listing is a list of things with a name and a date whichever way you
        // arrived at it, and both browsers draw a gallery - which nothing could switch to while
        // the Photos browser was missing from this condition.
        // A browser is never shown with results; the search's own controls are out while it is.
        if model.phase == .ready, !model.ocrMode, showsBrowser, !model.hasResults {
            ToolbarItem(id: "browse.actions", placement: .primaryAction) {
                BrowserActions(folder: browse == .folder)
            }
        }
        if model.phase == .ready, !model.ocrMode, !showsBrowser, model.sortViewShown {
        ToolbarItem(placement: .primaryAction) { SortViewItem() }
        }
        // LAST, so it sits immediately before the search field - the slot OCR mode puts the same
        // pair in. Not in OCR mode: that mode has its own Open Document and Share, for the
        // document rather than for the index.
        if model.phase == .ready, !model.ocrMode {
            if !showsBrowser { fileActions }
        }
    }
}

// MARK: - Items

/// The leading navigation group: back/forward when there is somewhere to go, then the name of
/// whatever is being browsed. 10pt between them - Finder's gap, measured at 11.
struct NavTitleItem: View {
    @Environment(AppModel.self) private var model: AppModel
    @Environment(OCRSession.self) private var ocr
    let browse: SearchToolbar.BrowseMode

    var body: some View {
        HStack(spacing: 0) {
            // A completely empty toolbar item has zero intrinsic size and AppKit logs an
            // "ambiguous width/height" warning for it on every layout pass, so 1pt of clear keeps
            // it measurable while nothing is being browsed.
            Color.clear.frame(width: 1, height: 1)
            if !model.usesCenteredSearch && !model.ocrMode { OrbitNavigation() }
            browseTitle
            Color.clear.frame(width: 1, height: 1)
        }
    }

    /// The name of whatever is being browsed, or nil when nothing is. Nil is what removes the
    /// toolbar item entirely - an always-present item holding an empty `Text` still cost a full
    /// Tahoe inter-group gap, which is the hole the name used to sit behind.
    var browseTitleText: (name: String, help: String)? {
        // The open document, where every other mode puts the thing being looked at. Preview names
        // its document in the same slot; leaving it blank made OCR the one mode whose toolbar did
        // not say what was on screen.
        if model.ocrMode {
            return ocr.documentName.isEmpty ? nil : (ocr.documentName, ocr.documentName)
        }
        if let origin = model.searchSession?.origin, model.usesCenteredSearch {
            return (SpecialFolder.name(for: origin), origin.path)
        }
        if browse == .recents { return (BrowserText.label("最近使用","Recents"), "Recents") }
        if browse == .clipboardOff { return (BrowserText.label("剪贴板","Clipboard"), "Clipboard") }
        if browse == .screenshots { return (BrowserText.label("截屏","Screenshots"), "Screenshots") }
        if browse == .photos, let source = model.browsedPhotoSource {
            return (source.title, source.title)
        }
        if browse == .folder, let folder = model.filterFolder {
            // The folder whose rows are ON SCREEN, falling back to the requested one only before
            // the first listing exists. Reading `filterFolder` directly renamed the toolbar the
            // instant a row was clicked, while the previous folder's files were still listed
            // underneath it - which reads as "I am in the new folder" when you are not.
            let shown = model.browsingFolderShown ?? folder
            return (SpecialFolder.name(for: shown), shown.path)
        }
        if model.hasQuery || model.fileQuery != nil || model.awaitingNextQuery { return (BrowserText.label("搜索","Search"),model.query) }
        return nil
    }

    @ViewBuilder private var browseTitle: some View {
        if let t = browseTitleText {
            Text(t.name)
                .readingFont(15).fontWeight(.semibold).lineLimit(1)
                .padding(.leading, model.usesCenteredSearch ? 0 : 13)
                .truncationMode(.middle).frame(maxWidth: 300, alignment: .leading)
                .foregroundStyle(.primary)
                .help(t.help)
        }
    }
}

private struct OCRModeItem: View {
    @Environment(AppModel.self) private var model: AppModel

    var body: some View {
        // On is a FILLED accent circle with a white glyph, the way Preview draws Markup while
        // it is on. The fill is drawn INSIDE the label rather than by `.borderedProminent`: a
        // prominent button takes a background of its own, which broke this item out of the
        // glass capsule it shares with the sidebar toggle.
        // No `withAnimation` on the change: the two modes are different content, not a moved view,
        // and animating the swap made the whole pane slide in from the window's leading edge.
        ToolbarToggle(isOn: Binding(get: { model.ocrMode }, set: { model.ocrMode = $0 }),
                      symbol: "text.viewfinder",
                      title: model.ocrMode ? "Back to Search" : "Transcribe a Document")
            .help(model.ocrMode ? "Back to search  \u{2325}\u{2318}O" : "Transcribe a document  \u{2325}\u{2318}O")
            .accessibilityLabel(model.ocrMode ? BrowserText.ui("Back to search") : BrowserText.ui("Transcribe a document"))
            .accessibilityIdentifier("ocr.toggle")
    }
}

private struct ServeItem: View {
    @Environment(AppModel.self) private var model: AppModel

    var body: some View {
        ToolbarToggle(isOn: Binding(get: { model.serving.isOn },
                                    set: { model.serving.enabled = $0 }),
                      symbol: "network",
                      title: BrowserText.ui("Serve over HTTP"))
            .disabled(model.serving.pausedForBenchmark)
            .help(servingHelp)
            .accessibilityLabel("Serve over HTTP")
    }

    /// Names the port when it is actually listening, because that is what a reader needs next. No
    /// "click to stop": it is a toggle, and its filled state already says which way it is.
    private var servingHelp: String {
        model.serving.pausedForBenchmark ? "Off while the benchmark runs"
            : model.serving.state == .running ? "Serving on port \(model.serving.port)" : "Serve over HTTP"
    }
}

private struct BrowserActions: View {
    @Environment(AppModel.self) private var model
    let folder: Bool
    var body: some View {
        HStack(spacing: 2) {
            action("square.grid.2x2", BrowserText.label("图标","Icons"), model.viewMode == .grid) { model.viewMode = .grid }
            action("list.bullet", BrowserText.label("列表","List"), model.viewMode == .list) { model.viewMode = .list }
            action("square.and.arrow.up", BrowserText.label("共享","Share")) {
                SelectionShare.present(model.selectedURLsOrdered)
            }.disabled(model.menuSelection.count == 0)
            if !model.browserSearchOpen {
                action("magnifyingglass", BrowserText.label("搜索","Find") + "  ⌘F") { SearchFieldFocus.focus() }
            }
        }.fixedSize()
    }
    private func action(_ symbol: String, _ title: String, _ selected: Bool = false,
                        run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName:symbol).font(.system(size:17,weight:.medium))
                .frame(width:36,height:32).contentShape(Rectangle())
                .background(selected ? Color.primary.opacity(0.09) : .clear,in:Capsule())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}

private struct ShareItem: View {
    @Environment(AppModel.self) private var model: AppModel

    var body: some View {
        // The system share sheet, not a menu of our own - same as OCR's. Disabled rather than
        // hidden when nothing is selected, so the group does not change width as you click
        // around; that is how the OCR group behaves too.
        // A button that builds the share list when clicked, not a ShareLink holding it: see
        // the File menu's Share. Holding it re-laid out the toolbar on every arrow press.
        Button { SelectionShare.present(model.selectedURLsOrdered) } label: {
            Label("Share\u{2026}", systemImage: "square.and.arrow.up")
        }
        .help("Share")
        .disabled(model.menuSelection.count == 0)
    }
}

/// Gallery first, then list - Finder's order (icon view, list view, ...), and the order this
/// app's own shortcuts already use: Cmd-1 gallery, Cmd-2 list. The segments used to run the
/// other way round, so the control contradicted both Finder and the View menu above it.
///
/// Shared by the search cluster and the browser's, which is the point: one control, one place
/// to change it, and no way for the two to end up offering different segments.
private struct ViewModePicker: View {
    @Environment(AppModel.self) private var model: AppModel

    var body: some View {
        Picker("View", selection: Binding(get: { model.viewMode }, set: { model.viewMode = $0 })) {
            Image(systemName: "square.grid.2x2").accessibilityLabel("Gallery view").tag(ResultViewMode.grid)
            Image(systemName: "list.bullet").accessibilityLabel("List view").tag(ResultViewMode.list)
        }
        .pickerStyle(.segmented)
        // FIXED WIDTH, the same fix as the OCR view picker: an `NSSegmentedControl` recomputes its
        // intrinsic size through the constraint system whenever the toolbar re-lays out, which is
        // every result set. 38pt a segment is what the live toolbar measures for icon-only ones.
        .frame(width: 2 * 38)
        .fixedSize()
        .help("View")
    }
}

private struct SortViewItem: View {
    @Environment(AppModel.self) private var model: AppModel

    var body: some View {
        if #available(macOS 26.0, *) {
            // Tahoe: the inline sort menu + segmented view toggle render and overflow cleanly.
            ControlGroup {
                Menu {
                    Picker("Sort By", selection: Binding(get: { model.sortOrder }, set: { model.sortOrder = $0 })) {
                        ForEach(SortOrder.allCases) { Text(BrowserText.ui($0.title)).tag($0) }
                    }
                } label: { Image(systemName: "arrow.up.arrow.down") }
                .help(BrowserText.format("Sort by %@", BrowserText.ui(model.sortOrder.title)))
                .accessibilityLabel("Sort results")

                ViewModePicker()
            }
        } else {
            // Sequoia and earlier: a ControlGroup of a menu + segmented picker overflows into an
            // empty, icon-less toolbar dropdown. Use one compact labeled menu instead so it always
            // shows its icon and survives overflow.
            Menu {
                Picker("View", selection: Binding(get: { model.viewMode }, set: { model.viewMode = $0 })) {
                    Label("as Gallery", systemImage: "square.grid.2x2").tag(ResultViewMode.grid)
                    Label("as List", systemImage: "list.bullet").tag(ResultViewMode.list)
                }
                Divider()
                Picker("Sort By", selection: Binding(get: { model.sortOrder }, set: { model.sortOrder = $0 })) {
                    ForEach(SortOrder.allCases) { Text(BrowserText.ui($0.title)).tag($0) }
                }
            } label: {
                Label("View Options", systemImage: "slider.horizontal.3")
            }
            .help("Sort and view")
        }
    }
}

struct FilterItem: View {
    @Environment(AppModel.self) private var model: AppModel

    var body: some View {
        filterMenu.disabled(!model.hasIndexedFiles)
    }

    private var filterKinds: [FileKind] {
        // Show indexed kinds, plus any kind currently being filtered on - otherwise a filter for a
        // kind that is not (yet) in the index would be invisible and impossible to untoggle.
        let present = FileKind.indexable.filter { model.indexedKinds.contains($0.rawValue) || model.filterKinds.contains($0) }
        // Scanned is ALWAYS offered (unlike the four detection kinds): it is an extraction-time
        // sub-kind users may not know they have until they filter for it.
        return (present.isEmpty ? [.image, .video, .audio] : present) + [.scan]
    }

    private var filterMenu: some View {
        Menu {
            // Only when the box actually SPELLS a qualifier. On a plain query the two modes
            // produce the same search, so the control offered a choice with no consequence at the
            // top of every menu. Gated on the raw text, not on the parse, so it stays reachable
            // once literal mode has emptied the qualifier list.
            if model.rawQueryHasQualifiers {
                Section {
                    Toggle(isOn: Binding(get: { model.literalQuery },
                                         set: { _ in model.toggleLiteralQuery() })) {
                        // Quotation marks, not "Aa": the question is whether `type:image` is a
                        // filter or four literal characters, which is quoting, not formatting.
                        Label("As Plain Query", systemImage: "quote.opening")
                    }
                }
            }
            Section("Show") {
                ForEach(filterKinds, id: \.self) { kind in
                    Toggle(isOn: Binding(
                        get: { model.filterKinds.contains(kind) },
                        // Text carries its sub-kind along (scanned PDFs are documents too), so
                        // toggling Text never silently drops scans from the results. The Scanned
                        // PDFs toggle stays independent for narrowing within text.
                        set: { on in
                            if on {
                                model.filterKinds.insert(kind)
                                if kind == .text { model.filterKinds.insert(.scan) }
                            } else {
                                model.filterKinds.remove(kind)
                                if kind == .text { model.filterKinds.remove(.scan) }
                            }
                        }
                    )) { Label(kind.title, systemImage: kind.symbol) }
                }
            }
            Picker("Folder", selection: Binding(
                get: { model.filterFolder?.path ?? "" },
                set: { model.filterFolder = $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            )) {
                Text("All Folders").tag("")
                ForEach(model.roots, id: \.self) { Text(SpecialFolder.name(for: $0)).tag($0.path) }
            }
            Picker("Extension", selection: Binding(get: { model.filterExt }, set: { model.filterExt = $0 })) {
                Text("Any Extension").tag("")
                ForEach(model.indexedExts, id: \.self) { Text(".\($0)").tag($0) }
            }
            Picker("Date", selection: Binding(get: { model.dateRange }, set: { model.dateRange = $0 })) {
                ForEach(DateRange.presets) { Text(BrowserText.ui($0.title)).tag($0) }
                // The range typed in the box, so the menu shows what is on.
                if !DateRange.presets.contains(model.dateRange) { Text(model.dateRange.title).tag(model.dateRange) }
            }
            // Two options, on the SCORE; All is the default (see AppModel.defaultMinScore: 50% hid
            // 27 of 115 known answers on the eval). 50% is the floor 0.60 was measured down from,
            // scaled per kind on the way through. `score:` in the query language sets any other.
            Picker("Relevance", selection: Binding(get: { model.minScore }, set: { model.minScore = $0 })) {
                Text("Only Strong Matches").tag(0.5)
                Text("All").tag(0.0)
            }
            Divider()
            Button("Clear Filters") { model.clearFilters() }.disabled(!model.filtersActive)
        } label: {
            Label("Filter", systemImage: model.filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .help("Filter results")
        .accessibilityLabel("Filter results")
    }
}
