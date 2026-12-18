import AppIntents
import Foundation

/// A tap on a widget's `<Button>`: runs the action its script names, in the widget's own process. The
/// system draws the widget again when this returns, and then its `load` runs with what the action
/// wrote. A picture drawn by one version of the app may be tapped after an update, so its name and
/// parameters stay as they are.
struct MiniAppWidgetAction: AppIntent {
    static var title: LocalizedStringResource = "小组件里的按钮"
    static var isDiscoverable = false

    @Parameter(title: "小组件") var widget: String
    @Parameter(title: "按钮") var action: String
    /// JSON.
    @Parameter(title: "参数") var args: String

    init() {}

    init(widget: String, action: String, args: String) {
        self.widget = widget
        self.action = action
        self.args = args
    }

    func perform() async throws -> some IntentResult {
        let index = MiniAppWidgetIndex.read()
        guard let info = index.widget(widget), !info.tooNew,
              let code = MiniAppWidgetFiles.code.flatMap({ try? String(contentsOf: $0.appending(path: info.code + ".js"), encoding: .utf8) }) else { return .result() }
        var state = MiniAppWidgetState.read(info)
        guard !state.halted else { return .result() }
        let log = MiniAppWidgetLog.writer(info)
        do {
            let runtime = MiniAppWidgetRuntime(info, code: code, boot: index.boot, storage: MiniAppWidgetSharedData(app: info.app), log: log)
            try await runtime.act(action, args: args, now: .now)
        } catch {
            let failure = error as? MiniAppWidgetFailure
            log("error", "\(action): \(failure?.message ?? error.localizedDescription)")
            if case .stuck(let message)? = failure {
                state.error = "\(action): \(message)"
                state.halted = true
                state.save(info)
            }
        }
        // The app, if it runs, takes what was written: an open page shows it at once.
        MiniAppWidgetFiles.tellApp()
        return .result()
    }
}
