import AppIntents
import Foundation

/// One of the Mini Apps' widgets, in a placed widget's settings. The home screen keeps its `id`
/// (`<app>/<key>`) for good.
///
/// On an iOS 26 simulator a widget gets nothing of what was chosen, and asks which to show: the system
/// looks the type up by the team that signed it, and a simulator build has none. Sign it to try one
/// there (`codesign -f -s <development identity> --preserve-metadata=entitlements,identifier`).
struct MiniAppWidgetEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "小组件"
    static var defaultQuery = MiniAppWidgetQuery()

    let id: String
    let name: String
    let appName: String
    let icon: String

    init(_ widget: MiniAppWidgetInfo) {
        id = widget.id
        name = widget.name
        appName = widget.appName
        icon = widget.icon
    }

    /// One that is no longer there.
    init(gone id: String) {
        self.id = id
        name = ""
        appName = ""
        icon = ""
    }

    var displayRepresentation: DisplayRepresentation {
        guard !name.isEmpty else { return DisplayRepresentation(title: "已经不在了") }
        // Names the person's own Agent gave, not phrases to translate.
        return DisplayRepresentation(title: LocalizedStringResource(stringLiteral: "\(icon) \(name)"),
                                     subtitle: name == appName ? nil : LocalizedStringResource(stringLiteral: appName))
    }
}

struct MiniAppWidgetQuery: EntityStringQuery {
    /// One for every id, whether it is there or not: to the system a missing one was never chosen, and
    /// the widget would ask which to show instead of saying that its own is gone.
    func entities(for identifiers: [String]) async throws -> [MiniAppWidgetEntity] {
        let index = MiniAppWidgetIndex.read()
        return identifiers.map { index.widget($0).map(MiniAppWidgetEntity.init) ?? MiniAppWidgetEntity(gone: $0) }
    }

    func entities(matching string: String) async throws -> [MiniAppWidgetEntity] {
        MiniAppWidgetIndex.read().widgets.filter { "\($0.name) \($0.appName)".localizedCaseInsensitiveContains(string) }.map(MiniAppWidgetEntity.init)
    }

    func suggestedEntities() async throws -> [MiniAppWidgetEntity] {
        MiniAppWidgetIndex.read().widgets.map(MiniAppWidgetEntity.init)
    }
}

/// A placed widget's settings: which one it shows. Its name and its parameter's name are kept by the
/// home screen: renaming either loses what the person chose.
struct MiniAppWidgetChoice: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "我的小组件"
    static var description = IntentDescription("选择显示哪个 Mini App 的小组件。")

    @Parameter(title: "显示哪一个")
    var widget: MiniAppWidgetEntity?

    init() {}
}
