import SwiftUI
import WidgetKit

/// A placed widget: what its script drew, or why there is nothing of it to show and what to do.
struct MiniAppWidgetEntryView: View {
    let entry: MiniAppWidgetEntry

    /// Drawn as it is, with nothing animated from the picture before: widgets have no animations
    /// (docs/mini-app-widgets.md). The system's own ones stall here, on iOS 27 at least: with an
    /// emoji in the widget, or a symbol that changes, a tap's new picture stays half drawn over the
    /// old one until the next comes, while its buttons are already where the new one has them.
    var body: some View {
        content
            .contentTransition(.identity)
            .transition(.identity)
            .animation(nil, value: entry.date)
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .picture(let picture):
            MiniAppWidgetPictureView(picture: picture, size: entry.size)
                .widgetURL(picture.home)
                .containerBackground(for: .widget) { picture.background }
        case .choose(let any):
            // Before iOS 18 the system does not ask which one when a widget is placed.
            MiniAppWidgetNote(symbol: "square.grid.2x2", title: "我的小组件",
                              text: any ? "长按这里，选「编辑小组件」，再选要显示哪一个" : "在对话里让 Agent 给你的 Mini App 做一个小组件")
                .widgetURL(DshLink.miniApps.url)
        case .gone:
            MiniAppWidgetNote(symbol: "questionmark.square.dashed", title: "这个小组件已经不在了", text: "长按这里，选「编辑小组件」换一个")
                .widgetURL(DshLink.miniApps.url)
        case .tooNew(let widget):
            MiniAppWidgetNote(widget: widget, text: "更新 Fish Pocket 后才能显示")
        case .size(let widget):
            MiniAppWidgetNote(widget: widget, text: "地方太小了，长按换成\(widget.sizes.first.map(Self.name) ?? "")")
        case .waiting(let widget):
            MiniAppWidgetNote(widget: widget, text: "正在取数据")
        case .empty(let widget):
            MiniAppWidgetNote(widget: widget, text: "没取到数据，点一下打开", failed: true)
        case .failed(let widget):
            MiniAppWidgetNote(widget: widget, text: "画不出来，点开看看原因", failed: true)
        case .halted(let widget):
            MiniAppWidgetNote(widget: widget, text: "运行太久，已停用。点开看看原因", failed: true)
        }
    }

    /// As the system's own widget gallery calls them.
    private static func name(_ size: String) -> String {
        switch size {
        case "small": String(localized: "小号")
        case "medium": String(localized: "中号")
        case "large": String(localized: "大号")
        default: String(localized: "超大号")
        }
    }
}

/// Fish Pocket's own words in a widget's place, with the Mini App it is about.
private struct MiniAppWidgetNote: View {
    var widget: MiniAppWidgetInfo?
    var symbol: String?
    var title: LocalizedStringKey?
    let text: LocalizedStringKey
    var failed = false

    init(symbol: String, title: LocalizedStringKey, text: LocalizedStringKey) {
        self.symbol = symbol
        self.title = title
        self.text = text
    }

    init(widget: MiniAppWidgetInfo, text: LocalizedStringKey, failed: Bool = false) {
        self.widget = widget
        self.text = text
        self.failed = failed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let widget { Text(verbatim: widget.icon).font(.title2) } else if let symbol { Image(systemName: symbol).font(.title3) }
            Spacer(minLength: 0)
            Group {
                if let widget { Text(verbatim: widget.name) } else if let title { Text(title) }
            }
            .font(.headline)
            .lineLimit(2)
            Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(MiniAppWidgetPictureView.margin)
        .containerBackground(for: .widget) { Rectangle().fill(MiniAppWidgetColor.paper) }
        .modifier(Tap(url: widget.map { DshLink.app($0.app, widget: failed ? $0.key : nil).url }))
    }

    private struct Tap: ViewModifier {
        let url: URL?
        func body(content: Content) -> some View {
            if let url { content.widgetURL(url) } else { content }
        }
    }
}
