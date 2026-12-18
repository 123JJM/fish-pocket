import SwiftUI
import UIKit

/// Puts an icon on the home screen through Safari. Offered nowhere for now: 添加到主屏幕 gives the
/// widget and the shortcut only, which go straight into the app. The icons people already added
/// keep working (`DshLink` takes both schemes, the website's page stays).
///
/// iOS lets no app place an icon there itself, but Safari's 添加到主屏幕 does for a web page: the website's page (AppLinks.addToHomeScreen) takes the
/// name and icon from what follows its `#`, and when opened from the home screen goes on to one of
/// the app's links: `fishpocket://app/<id>` for an app of 我的应用 (`id=`), `fishpocket://web` for the 网页版
/// (`to=web`). The fragment never reaches the server. The icon is drawn here: Safari's canvas does
/// not draw emoji.
@MainActor
enum HomeScreenShortcut {
    static func add(name: String, items: [URLQueryItem], icon: some View) {
        var fragment = URLComponents()
        fragment.queryItems = items + [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "scheme", value: DshLink.scheme),
        ] + [png(icon).map { URLQueryItem(name: "img", value: $0) }].compactMap { $0 }
        // The page reads it with URLSearchParams, where a bare + is a space.
        let encoded = (fragment.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        guard var components = URLComponents(url: AppLinks.addToHomeScreen, resolvingAgainstBaseURL: false) else { return }
        components.percentEncodedFragment = encoded
        guard let url = components.url else { return }
        Haptics.tap()
        UIApplication.shared.open(url)
    }

    /// The 网页版: tapping the icon opens the app straight on it.
    static func addWeb() {
        add(name: String(localized: "DeepSeek 官方网页"), items: [URLQueryItem(name: "to", value: "web")], icon: WebIcon())
    }

    /// The icon, 180 points square and edge to edge (iOS rounds the corners), as base64url PNG.
    private static func png(_ icon: some View) -> String? {
        let renderer = ImageRenderer(content: icon.frame(width: 180, height: 180).clipped())
        renderer.scale = 1
        guard let data = renderer.uiImage?.pngData() else { return nil }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// 添加到主屏幕: the ways onto the home screen, side by side: a widget and a Shortcuts icon
/// (`DshShortcuts`), both straight into the app. No app may add either itself, so they are told,
/// not done. Safari's icon (`HomeScreenShortcut`), which loads the website's page each time, is not
/// offered any more.
struct AddToHomeScreenSheet: View {
    enum Target: Identifiable {
        case miniApp(MiniApp)
        case web

        var id: String {
            switch self {
            case .miniApp(let app): "app:" + app.id
            case .web: "web"
            }
        }
    }

    /// The two ways to have just an icon, folded away under what most people came for.
    private enum Way: Hashable { case widget, shortcut }

    let target: Target
    @State private var open: Way?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(target: Target) {
        self.target = target
        // With nothing of its own to place, the icon is what there is.
        if case .miniApp(let app) = target, !app.widgets.isEmpty, !app.imported { return }
        _open = State(initialValue: .widget)
    }

    var body: some View {
        NavigationStack {
            List {
                if case .miniApp(let app) = target, !app.imported { ownWidgets(app) }
                Section {
                    way(.widget, "用小组件") {
                        step(1, "长按主屏幕空白处")
                        step(2, "点左上角，添加小组件")
                        switch target {
                        case .miniApp(let app):
                            step(3, "搜「\(appName)」，加小号的「Mini Apps」")
                            step(4, "长按它，编辑小组件，选「\(app.name)」")
                        case .web:
                            step(3, "搜「\(appName)」，加「DeepSeek 官方网页」")
                        }
                    }
                    way(.shortcut, "用快捷指令") {
                        HStack(spacing: 12) {
                            number(1)
                            // Straight into a new shortcut's editor.
                            Button("新建快捷指令") { if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) } }
                                .buttonStyle(.bordered)
                        }
                        switch target {
                        case .miniApp(let app): step(2, "添加「打开 Mini App」，选「\(app.name)」")
                        case .web: step(2, "添加「打开 DeepSeek 官方网页」")
                        }
                        step(3, "点顶部的名称，选「添加到主屏幕」")
                    }
                } header: {
                    // In the grey of a header wherever it opens from: from a reply it would take the
                    // reply's ink (`MarkdownView`).
                    Text("只放一个打开它的图标").foregroundStyle(Color(uiColor: .secondaryLabel))
                }
            }
            .navigationTitle("添加到主屏幕")
            .navigationBarTitleDisplayMode(.inline)
            .closeButton(dismiss)
        }
        // Opened from a reply's card it has the reply's letters (`MarkdownView`): the system's, as from anywhere else.
        .font(nil)
        .lineSpacing(0)
        .settingsStyle()
    }

    /// What the app itself puts on the home screen (docs/mini-app-widgets.md), or a way to have it made.
    @ViewBuilder
    private func ownWidgets(_ app: MiniApp) -> some View {
        if !app.widgets.isEmpty {
            Section {
                MiniAppWidgetShowcase(app: app)
                steps {
                    step(1, "长按主屏幕空白处")
                    step(2, "点左上角，添加小组件")
                    step(3, "搜「\(appName)」，加「我的小组件」")
                    // From iOS 18 on the system asks which one as soon as it is placed.
                    if #available(iOS 18.0, *) {
                        if app.widgets.count == 1 { step(4, "选「\(app.widgets[0].name)」") } else { step(4, "选要放的那个") }
                    } else {
                        step(4, "长按它，编辑小组件，选「\(app.widgets[0].name)」")
                    }
                }
            }
            .listRowSeparator(.hidden)
        } else if !MiniAppExamples.ids.contains(app.id) {
            Section {
                Button {
                    dismiss()
                    MiniAppPresenter.askAgent(MiniAppPresenter.widgetDraft(app))
                } label: {
                    Label("让 Agent 给它做个小组件", systemImage: "square.text.square").foregroundStyle(Palette.ink)
                }
            }
        }
    }

    private func way(_ way: Way, _ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        let content = content()
        return DisclosureGroup(isExpanded: Binding(get: { open == way }, set: { open = $0 ? way : nil })) {
            steps { content }.listRowSeparator(.hidden)
        } label: {
            Text(title)
        }
    }

    private func steps(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content).padding(.vertical, 4)
    }

    /// What the widget gallery lists this edition's widgets under: its name on the home screen.
    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Fish Pocket"
    }

    private func step(_ index: Int, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            number(index)
            Text(text).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }

    private func number(_ index: Int) -> some View {
        Text(verbatim: "\(index)")
            .font(.footnote.weight(.semibold)).monospacedDigit()
            .foregroundStyle(Palette.secondary)
            .frame(width: 24, height: 24)
            .background(Palette.field, in: Circle())
    }
}

/// The app's icon as the user picked it, with a globe: the same app, opened on its 网页版. The
/// badge sits clear of the corners the home screen rounds off.
private struct WebIcon: View {
    var body: some View {
        Image(AppIconChoice.current.preview)
            .resizable()
            .scaledToFill()
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "globe")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .background(Circle().fill(Color(red: 0.04, green: 0.52, blue: 1)))
                    .overlay(Circle().stroke(.white, lineWidth: 4))
                    .padding(14)
            }
    }
}
