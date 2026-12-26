import SwiftUI
import UniformTypeIdentifiers

struct SiteImage: View {
    let site: Website
    var body: some View {
        if !site.icon.isEmpty, let icon = NSImage(contentsOfFile: site.icon) {
            Image(nsImage: icon).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Image(systemName: "globe").resizable().scaledToFit().foregroundStyle(.tint).padding(3)
        }
    }
}

struct LaunchSettings: View {
    @ObservedObject var store = Launcher.shared
    @State private var editing: Website?
    @State private var tab = 0
    @State private var filter = ""
    @State private var notice = ""
    var body: some View {
        VStack {
            Picker("", selection: $tab) {
                Text("Websites").tag(0)
                Text("Applications").tag(1)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 260)
            if !store.warning.isEmpty { Text(store.warning).foregroundStyle(.red) }
            if !notice.isEmpty { Text(notice).foregroundStyle(.red) }
            if tab == 0 {
                List(store.config.sites) { site in
                    HStack {
                        SiteImage(site: site).frame(width: 23, height: 23)
                        Text(site.name).lineLimit(1)
                        if site.fallback { Image(systemName: "star.fill").foregroundStyle(.orange).help("Default search") }
                        Spacer()
                        Text(site.alias).foregroundStyle(.secondary)
                        Button("Edit") { editing = site }.buttonStyle(.borderless)
                        Toggle("", isOn: Binding(get: { site.enabled }, set: { on in
                            var next = site; next.enabled = on; notice = store.save(next) ?? ""
                        })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }.padding(.vertical, 2)
                }
                HStack {
                    Text("★  Default search engines").foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Website…") { editing = Website() }
                }
            } else {
                TextField("Filter applications", text: $filter)
                List(store.apps.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }) { app in
                    AliasRow(app: app, aliases: store.config.aliases[app.id] ?? "")
                }
                Text("Separate aliases with commas. Press Return to save.").foregroundStyle(.secondary)
            }
        }.padding(16).frame(height: 390).onAppear { store.refresh() }
        .sheet(item: $editing) { site in WebsiteEditor(site: site) }
    }
}
private struct AliasRow: View {
    let app: LaunchApp
    @State var aliases: String
    var body: some View {
        HStack {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 24, height: 24)
            Text(app.name).lineLimit(1).help(app.id)
            Spacer()
            TextField("Aliases", text: $aliases).frame(width: 180).textFieldStyle(.roundedBorder)
                .onSubmit { Launcher.shared.alias(app, value: aliases) }
        }
    }
}

private struct WebsiteEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var site: Website
    @State private var recording = false
    @State private var error = ""
    @State private var confirm = false
    @State private var browsers: [URL] = []
    var body: some View {
        VStack {
            Form {
                TextField("Name", text: $site.name)
                TextField("Alias", text: $site.alias)
                TextField("Address", text: $site.home)
                TextField("Search URL", text: $site.search, prompt: Text("Optional, e.g. https://example.com/?q={query}"))
                Toggle(BrowserText.ui("Offer as a default search engine"), isOn: $site.fallback)
                Toggle("Enabled", isOn: $site.enabled)
                Picker("Browser", selection: $site.browser) {
                    Text("System default").tag("")
                    ForEach(browsers, id: \.self) { url in
                        if let id = Bundle(url: url)?.bundleIdentifier {
                            Text(url.deletingPathExtension().lastPathComponent).tag(id)
                        }
                    }
                }
                LabeledContent("Icon") {
                    SiteImage(site: site).frame(width: 24, height: 24)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.image]
                        if panel.runModal() == .OK, let url = panel.url { site.icon = url.path }
                    }
                    Button("Reset") { site.icon = "" }
                }
                LabeledContent("Shortcut") {
                    Button(recording ? BrowserText.ui("Press shortcut…") : site.shortcut?.title ?? BrowserText.ui("Record…")) { recording = true }
                        .background(ShortcutRecorder(recording: $recording, receive: { event in
                            if let key = Chord.read(event) { site.shortcut = key; error = "" }
                            else { error = BrowserText.ui("Use Command, Control or Option with a key.") }
                        }))
                    Button("Clear") { site.shortcut = nil }
                }
            }.textFieldStyle(.roundedBorder)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            HStack {
                if Launcher.shared.config.sites.contains(where: { $0.id == site.id }) {
                    Button("Delete…", role: .destructive) { confirm = true }
                        .confirmationDialog("Delete this website?", isPresented: $confirm) {
                            Button("Delete", role: .destructive) { save(true) }
                        }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(false) }.keyboardShortcut(.defaultAction)
            }.padding(.top, 14)
        }.padding(22).frame(width: 520)
        .onAppear { browsers = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!) }
    }
    private func save(_ remove: Bool) {
        if let reason = Launcher.shared.save(site, remove: remove) { error = reason }
        else { dismiss() }
    }
}
