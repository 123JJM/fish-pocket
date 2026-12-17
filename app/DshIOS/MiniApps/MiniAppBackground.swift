import Foundation
import JavaScriptCore
import Observation

/// Mini Apps' background scripts. A web view's scripts stop the moment Fish Pocket leaves the
/// screen, even while the app is kept running, so an app that has work to do with its page closed
/// (refresh a site every hour, check something and leave a note) names a script for it in app.json
/// (`"background": "background.js"`). The script runs here, in JavaScriptCore, as long as Fish
/// Pocket runs: on screen, kept alive off screen, and again after a relaunch. It has `fishpocket`
/// (the methods sdk.json marks `inBackground`), timers, `fetch` and `console`; no page, so nothing
/// that asks the user. Its page starts it (`fishpocket.background.start()`, after the user allows it
/// on the app's card); it runs until the page, the script itself or the user stops it.
///
/// Each running one keeps the app alive off screen and is listed on the 活动 tab
/// (BackgroundWork.swift, ActivityPage.swift). What it prints goes to `.background.log` in the
/// app's folder, where the agent that wrote it reads it.
@MainActor @Observable
final class MiniAppBackground {
    static let shared = MiniAppBackground()

    struct Entry: Codable, Equatable {
        /// When the user's app first started it.
        var since: Date
    }

    /// The apps whose script the user let run, by id: kept across launches.
    private(set) var entries: [String: Entry]
    /// Those running now. One in `entries` but not here failed to load: listed with its error, it
    /// does not keep the app alive.
    private(set) var active: Set<String> = []
    /// Each one's last error, as `background.status` and the 活动 tab say it.
    private(set) var errors: [String: String] = [:]

    @ObservationIgnored private var runners: [String: MiniAppBackgroundRunner] = [:]
    @ObservationIgnored private static let file = EnginePaths.data.appending(path: "mini-app-background.json")
    @ObservationIgnored private var resumed = false

    private init() {
        entries = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// Something keeps running off screen: counted by the background keeper.
    var keepsAppAlive: Bool { !active.isEmpty }

    /// The apps listed, the longest running first; ones deleted meanwhile left out.
    var apps: [(app: MiniApp, entry: Entry)] {
        entries.compactMap { id, entry in MiniAppStore.shared.app(id).map { ($0, entry) } }
            .sorted { $0.entry.since != $1.entry.since ? $0.entry.since < $1.entry.since : $0.app.id < $1.app.id }
    }

    /// At launch: the scripts that ran before go on, unless their app, its script or the user's
    /// leave has gone meanwhile.
    func resume() {
        guard !resumed else { return }
        resumed = true
        for id in entries.keys.sorted() {
            guard let app = MiniAppStore.shared.app(id), Self.allowed(app) else {
                entries[id] = nil
                continue
            }
            launch(app)
        }
        save()
    }

    /// `fishpocket.background.start()`: from the user's app, after the card. Running already is fine.
    func start(_ app: MiniApp) throws {
        guard !app.imported else { throw MiniAppSDKError.restricted("background.start") }
        guard let name = app.background else {
            throw MiniAppSDKError("not-declared", "Name the background script in app.json: \"background\": \"background.js\".")
        }
        guard Self.source(of: app) != nil else {
            throw MiniAppSDKError("unavailable", "\(name) is not in the app's published copy yet; it is published when the agent's turn ends.")
        }
        if entries[app.id] == nil {
            entries[app.id] = Entry(since: .now)
            save()
        }
        if runners[app.id] == nil { launch(app) }
    }

    /// Stops it and forgets it: by the page, the script itself, the user (活动 tab, the app's
    /// permissions), or the app's deletion.
    func stop(_ appId: String) {
        runners.removeValue(forKey: appId)?.stop()
        active.remove(appId)
        errors[appId] = nil
        guard entries.removeValue(forKey: appId) != nil else { return }
        save()
    }

    /// `fishpocket.background.status()`.
    func status(_ appId: String) -> JSON {
        var status: [String: JSON] = ["running": .bool(active.contains(appId))]
        if let entry = entries[appId] { status["since"] = .number((entry.since.timeIntervalSince1970 * 1000).rounded()) }
        if let error = errors[appId] { status["error"] = .string(error) }
        return .object(status)
    }

    /// A new published copy of `app` (MiniAppPublisher): a changed script starts over on the new
    /// one, a failed one is tried again, and one no longer declared stops.
    func republished(_ appId: String) {
        guard entries[appId] != nil else { return }
        guard let app = MiniAppStore.shared.app(appId), Self.allowed(app) else {
            stop(appId)
            return
        }
        if let runner = runners[appId], runner.source == Self.source(of: app) { return }
        launch(app)
    }

    // MARK: Running

    private func launch(_ app: MiniApp) {
        runners.removeValue(forKey: app.id)?.stop()
        errors[app.id] = nil
        guard let source = Self.source(of: app) else {
            active.remove(app.id)
            errors[app.id] = String(localized: "找不到后台脚本 \(app.background ?? "")")
            return
        }
        let runner = MiniAppBackgroundRunner(app: app, source: source, bridge: MiniAppBridge(.background(app))) { [weak self] message, fatal in
            guard let self, self.runners[app.id]?.source == source else { return }
            self.errors[app.id] = message
            if fatal {
                self.runners.removeValue(forKey: app.id)?.stop()
                self.active.remove(app.id)
            }
        }
        runners[app.id] = runner
        active.insert(app.id)
        runner.start()
    }

    /// The script as published: what the user's copy of the app runs.
    private static func source(of app: MiniApp) -> String? {
        guard let name = app.background, let build = MiniAppPublisher.served(app.folder) else { return nil }
        return try? String(contentsOf: build.appending(path: name), encoding: .utf8)
    }

    /// The app still declares a script and asks for `background`, and the user still allows it.
    /// Never for an imported app: it runs restricted (`MiniApp.imported`), and a background script is
    /// not something a web page has.
    private static func allowed(_ app: MiniApp) -> Bool {
        !app.imported && app.background != nil && app.permissions[MiniAppPermission.background.rawValue] != nil
            && MiniAppGrants.shared.answer(app.id, .background) == .allowed
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.file, options: .atomic)
    }
}

/// One app's script, in a JavaScriptCore context of its own on a queue of its own (MiniAppScriptHost).
final class MiniAppBackgroundRunner: @unchecked Sendable {
    let source: String
    private let app: MiniApp
    private let bridge: MiniAppBridge
    private let failed: @MainActor (String, Bool) -> Void
    private let log: MiniAppScriptLog
    private var host: MiniAppScriptHost!

    init(app: MiniApp, source: String, bridge: MiniAppBridge, failed: @escaping @MainActor (String, Bool) -> Void) {
        self.app = app
        self.source = source
        self.bridge = bridge
        self.failed = failed
        let log = MiniAppScriptLog(app.folder.appending(path: MiniAppScriptLog.background))
        self.log = log
        let appId = app.id
        // A `fishpocket` call: answered by the same bridge a page uses, as the app's background.
        host = MiniAppScriptHost(label: "fishpocket.miniapp.background.\(app.id)", post: { method, args, reply in
            let parsed = (try? JSON.parse(Data(args.utf8))) ?? .null
            Task { @MainActor in reply(await bridge.answer(method, parsed, appId: appId)) }
        }, log: { level, text in log.write(level, text) })
    }

    func start() {
        let boot = MiniAppSDK.boot(for: app, context: .background)
        host.queue.async { [self] in
            guard let context = host.prepare(name: "Mini App · \(app.name)", boot: boot, exception: { [weak self] in self?.report($0, fatal: false) }) else { return }
            log.write("info", "started")
            // Errors while the script loads stop it: it would run half set up.
            context.exceptionHandler = { [weak self] _, exception in self?.report(exception, fatal: true) }
            context.evaluateScript(source, withSourceURL: URL(string: "fishapp://\(app.id)/\(app.background ?? "background.js")"))
            context.exceptionHandler = { [weak self] _, exception in self?.report(exception, fatal: false) }
        }
    }

    func stop() {
        host.queue.async { [self] in
            guard !host.stopped else { return }
            host.stop()
            log.write("info", "stopped")
        }
    }

    private func report(_ exception: JSValue?, fatal: Bool) {
        guard let exception, !host.stopped else { return }
        let (message, stack) = MiniAppScriptHost.describe(exception)
        log.write("error", stack.map { "\(message)\n\($0)" } ?? message)
        let failed = failed
        Task { @MainActor in failed(message, fatal) }
    }
}
