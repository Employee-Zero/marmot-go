import SwiftUI

// The search toolbar hosts one item so its centre stays attached to the content pane.
// Each bit hides a child control, independent of window geometry or index changes.
enum OrbitButton: Int, CaseIterable {
    case back = 1, up = 2, forward = 4, search = 8, modes = 16, more = 32
    static let key = "orbit.toolbar.hidden.v1"
    func visible(_ mask: Int) -> Bool { mask & rawValue == 0 }
    var label: String {
        switch self {
        case .back: BrowserText.label("后退","Back")
        case .up: BrowserText.label("上一级","Enclosing Folder")
        case .forward: BrowserText.label("前进","Forward")
        case .search: BrowserText.label("智能搜索","Smart Search")
        case .modes: BrowserText.label("视图切换","View Switcher")
        case .more: BrowserText.label("更多操作","More Actions")
        }
    }
    static func width(_ mask:Int) -> CGFloat {
        CGFloat([Self.back,.up,.forward].filter { $0.visible(mask) }.count * 32)
    }
}

struct OrbitToolbarMenu: View {
    @AppStorage(OrbitButton.key) private var hidden = 0
    var body: some View {
        Menu(BrowserText.label("工具栏项目","Toolbar Items")) {
            ForEach(OrbitButton.allCases,id:\.rawValue) { item in
                if item == .search { Divider() }
                if #available(macOS 26.0, *) { toggle(item) }
                else if item.rawValue <= 4 { toggle(item) }
            }
            Divider()
            Button(BrowserText.label("恢复默认布局","Restore Default Layout")) { hidden = 0 }
                .disabled(hidden == 0)
        }
    }
    private func toggle(_ item:OrbitButton) -> some View {
        Toggle(item.label,isOn:Binding(get:{ item.visible(hidden) },set:{ visible in
            hidden = visible ? hidden & ~item.rawValue : hidden | item.rawValue
        }))
    }
}

struct OrbitNavigation: View {
    @Environment(AppModel.self) private var model
    @AppStorage(OrbitButton.key) private var hidden = 0
    private func control(_ item:OrbitButton, _ icon:String, _ keys:String, _ enabled:Bool, _ action:@escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:item == .up ? 15 : 14,weight:.semibold))
        }.buttonStyle(UpButtonStyle()).disabled(!enabled)
            .accessibilityLabel(item.label).accessibilityIdentifier("orbit.navigation.\(item.rawValue)")
            .help(item.label + "  " + keys)
    }
    var body: some View {
        HStack(spacing:0) {
            if OrbitButton.back.visible(hidden) { control(.back,"chevron.left","⌘[",model.canGoBack,model.goBack) }
            if OrbitButton.up.visible(hidden) { control(.up,"arrow.up","⌘↑",model.toolbarParent != nil,model.goUpFromToolbar) }
            if OrbitButton.forward.visible(hidden) { control(.forward,"chevron.right","⌘]",model.canGoForward,model.goForward) }
        }
    }
}
