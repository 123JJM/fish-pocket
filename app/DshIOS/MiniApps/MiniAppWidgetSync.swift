import CryptoKit
import Foundation
import UIKit
import WidgetKit

/// Keeps what the Mini App widgets draw from in the App Group (MiniAppWidgetFiles): their scripts,
/// a copy of each app's data, and its pictures. The other way, what a widget's button wrote is taken
/// into the app's `.data` before anything here reads it, so the page, the background script, the
/// agent and the widgets all see one set of data.
@MainActor @Observable
final class MiniAppWidgetSync {
    static let shared = MiniAppWidgetSync()

    /// The widgets there are, as the home screen has them.
    private(set) var index: MiniAppWidgetIndex

    /// The apps that have widgets, by id: the only ones whose data is copied.
    @ObservationIgnored private var widgets: [String: [MiniAppWidgetSpec]] = [:]
    /// The next drawing, whether it is the quick one of an app on screen, and when the last was.
    @ObservationIgnored private var reload: Task<Void, Never>?
    @ObservationIgnored private var hurried = false
    @ObservationIgnored private var reloaded: Date?

    private init() {
        index = MiniAppWidgetIndex.read()
        for widget in index.widgets { widgets[widget.app, default: []] = [] }
    }

    /// At launch, before anything reads an app's data.
    func start() {
        takeWrites()
        // Free while the app is on screen: whatever left one stale or empty is over with the next launch.
        if !widgets.isEmpty { reloadSoon() }
        // Posted by a widget in its own process. It carries nothing; what was written is in the files.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in MiniAppWidgetSync.shared.takeWrites() }
        }, MiniAppWidgetFiles.wrote as CFString, nil, .deliverImmediately)
        // None arrive while the app is suspended.
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MiniAppWidgetSync.shared.takeWrites() }
        }
    }

    // MARK: From the widgets

    /// Merges what widgets wrote into the apps' data: for each key the later write wins, as between
    /// a page and the agent.
    func takeWrites(_ only: String? = nil) {
        for app in widgets.keys where only == nil || only == app {
            if only == nil { takeLog(app) }
            let writes = MiniAppWidgetWrite.pending(app)
            // Of an app deleted meanwhile, they go with the rest of it (`tidy`), and do not bring its folder back.
            guard !writes.isEmpty, FileManager.default.fileExists(atPath: MiniAppStore.folder(of: app).path) else { continue }
            let data = MiniAppData.of(app)
            for (file, write) in writes {
                let changed = (try? FileManager.default.attributesOfItem(atPath: data.file(write.key).path))?[.modificationDate] as? Date
                if changed.map({ $0 <= write.at }) ?? true {
                    if let json = write.json { try? data.write(write.key, json: json) } else { try? data.remove(write.key) }
                }
                // The copy first, then the write goes: a widget drawn in between sees the value either way.
                copy(write.key, of: data, app)
                try? FileManager.default.removeItem(at: file)
            }
            NotificationCenter.default.post(name: .miniAppDataTaken, object: nil, userInfo: ["app": app])
            // The app's other widgets show what a button changed too.
            if writes.contains(where: { !$0.write.quiet }) {
                MiniAppWidgetLive.redraw(app)
                reloadSoon()
            }
        }
    }

    /// What widgets printed goes where the agent that wrote them looks for it.
    private func takeLog(_ app: String) {
        guard let url = MiniAppWidgetFiles.log(app), let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: url)
        MiniAppScriptLog(MiniAppStore.folder(of: app).appending(path: MiniAppScriptLog.widget)).append(text)
    }

    /// The last error of one of `app`'s widgets, if its last drawing or action failed.
    func error(_ app: String, _ key: String) -> String? {
        MiniAppWidgetIndex.read().widget("\(app)/\(key)").flatMap { MiniAppWidgetState.read($0).error }
    }

    // MARK: To the widgets

    /// Someone here wrote to `app`'s data: its page, its background script, the agent.
    func dataChanged(_ app: String) {
        guard widgets[app] != nil else { return }
        guard copyData(app) else { return }
        MiniAppWidgetLive.redraw(app)
        reloadSoon()
    }

    /// After the apps were read and published: what the widgets draw from follows them. Before the
    /// user has agreed to what Mini Apps are (`MiniAppNotice`) no widget runs either. An imported app
    /// brings none until it is made the user's own.
    func update(_ apps: [MiniApp]) async {
        let apps = MiniAppNotice.shared.accepted ? apps.filter { !$0.imported && !$0.widgets.isEmpty } : []
        let before = MiniAppWidgetIndex.read()
        guard !apps.isEmpty || !before.widgets.isEmpty else { return }
        takeWrites()
        widgets = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.widgets) })
        let boot = MiniAppSDK.boot(for: nil, context: .widget)
        let (index, changed) = await Task.detached(priority: .utility) { () -> (MiniAppWidgetIndex, Bool) in
            var index = MiniAppWidgetIndex(boot: boot), changed = false
            for app in apps {
                guard let build = MiniAppPublisher.served(app.folder) else { continue }
                for widget in app.widgets {
                    guard let code = try? Data(contentsOf: build.appending(path: MiniAppWidgetBundler.file(widget))),
                          let folder = MiniAppWidgetFiles.code else { continue }
                    let name = SHA256.hash(data: code).prefix(12).map { String(format: "%02x", $0) }.joined()
                    let target = folder.appending(path: name + ".js")
                    if !FileManager.default.fileExists(atPath: target.path) { try? MiniAppWidgetFiles.write(code, to: target) }
                    index.widgets.append(MiniAppWidgetInfo(app: app.id, key: widget.key, name: widget.name, appName: app.name, icon: app.icon, color: app.color,
                                                           api: widget.api, sdk: app.sdk, tooNew: widget.api > MiniAppWidgetRuntime.api || !MiniAppSDK.supports(app.sdk), sizes: widget.sizes, refresh: widget.refresh, code: name))
                }
                if Self.copyPictures(app, from: build) { changed = true }
            }
            return (index, changed)
        }.value
        var dirty = changed
        for app in apps where copyData(app.id) {
            MiniAppWidgetLive.redraw(app.id)
            dirty = true
        }
        if index != before, let url = MiniAppWidgetFiles.index, let data = try? JSONEncoder().encode(index) {
            try? MiniAppWidgetFiles.write(data, to: url)
            dirty = true
            Self.tidy(index)
            self.index = index
        }
        if dirty { reloadSoon() }
    }

    /// A reply links to `app`, whose widgets are not here yet. Apps are published once no agent works,
    /// which may be long after this one is done: a Bot or another conversation goes on. What was just
    /// made is shown now.
    func bring(_ app: MiniApp) async {
        guard MiniAppNotice.shared.accepted, !app.imported, app.widgets.contains(where: { index.widget("\(app.id)/\($0.key)") == nil }) else { return }
        await MiniAppPublisher.shared.publish(app)
        await update(MiniAppStore.shared.apps.filter { $0.id != app.id } + [app])
    }

    /// The app's copy of `.data` made to match; whether anything in it changed.
    private func copyData(_ app: String) -> Bool {
        guard let folder = MiniAppWidgetFiles.data(app) else { return false }
        let data = MiniAppData.of(app), stamps = data.stamps()
        var changed = false
        for (key, stamp) in stamps {
            let copied = (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: key + ".json").path))?[.modificationDate] as? Date
                ?? (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: key + ".large").path))?[.modificationDate] as? Date
            if let copied, abs(copied.timeIntervalSince(stamp.modified)) < 0.001 { continue }
            copy(key, of: data, app)
            changed = true
        }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where stamps[(name as NSString).deletingPathExtension] == nil {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
            changed = true
        }
        return changed
    }

    /// One value, with the time it was written, which says whether the copy is current. One larger
    /// than a widget may read leaves only a mark that it is there.
    private func copy(_ key: String, of data: MiniAppData, _ app: String) {
        guard let folder = MiniAppWidgetFiles.data(app) else { return }
        let files = FileManager.default, value = folder.appending(path: key + ".json"), mark = folder.appending(path: key + ".large")
        guard let attributes = try? files.attributesOfItem(atPath: data.file(key).path) else {
            try? files.removeItem(at: value)
            try? files.removeItem(at: mark)
            return
        }
        let large = (attributes[.size] as? Int ?? 0) > MiniAppWidgetLimits.loadBytes
        guard let content = large ? Data() : try? Data(contentsOf: data.file(key)) else { return }
        let (target, other) = large ? (mark, value) : (value, mark)
        try? MiniAppWidgetFiles.write(content, to: target)
        if let modified = attributes[.modificationDate] as? Date { try? files.setAttributes([.modificationDate: modified], ofItemAtPath: target.path) }
        try? files.removeItem(at: other)
    }

    /// The app's own picture files, for `<Image src="…">`: whether any changed.
    private nonisolated static func copyPictures(_ app: MiniApp, from build: URL) -> Bool {
        guard let folder = MiniAppWidgetFiles.pictures(app.id) else { return false }
        let files = FileManager.default, base = build.resolvingSymlinksInPath().standardizedFileURL
        var wanted: [String: URL] = [:], total = 0
        let found = files.enumerator(at: base, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)
        while let file = found?.nextObject() as? URL {
            guard ["png", "jpg", "jpeg", "webp", "heic", "gif"].contains(file.pathExtension.lowercased()),
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= MiniAppWidgetLimits.pictureFileBytes, total + size <= MiniAppWidgetLimits.pictureFolderBytes else { continue }
            total += size
            wanted[String(file.resolvingSymlinksInPath().standardizedFileURL.path.dropFirst(base.path.count + 1))] = file
        }
        // Named by the published copy they are from: a new one copies them again, once.
        let stamp = folder.appending(path: ".from"), from = (try? String(contentsOf: build.appending(path: "build.json"), encoding: .utf8)) ?? ""
        if (try? String(contentsOf: stamp, encoding: .utf8)) == from { return false }
        let had = files.fileExists(atPath: folder.path)
        try? files.removeItem(at: folder)
        guard !wanted.isEmpty else { return had }
        for (path, file) in wanted { if let data = try? Data(contentsOf: file) { try? MiniAppWidgetFiles.write(data, to: folder.appending(path: path)) } }
        try? MiniAppWidgetFiles.write(Data(from.utf8), to: stamp)
        return true
    }

    /// What no widget needs any more: scripts replaced since, and the folders of apps that are gone.
    private nonisolated static func tidy(_ index: MiniAppWidgetIndex) {
        guard let root = MiniAppWidgetFiles.root else { return }
        let files = FileManager.default, apps = Set(index.widgets.map(\.app)), code = Set(index.widgets.map { $0.code + ".js" })
        func clear(_ folder: String, keeping keep: Set<String>) {
            let url = root.appending(path: folder)
            for name in (try? files.contentsOfDirectory(atPath: url.path)) ?? [] where !keep.contains(name) { try? files.removeItem(at: url.appending(path: name)) }
        }
        clear("code", keeping: code)
        for folder in ["data", "files", "writes", "state"] { clear(folder, keeping: apps) }
        clear("log", keeping: Set(apps.map { $0 + ".log" }))
    }

    /// Changes soon after one another draw the widgets once; changes that never stop still get drawn.
    /// Off screen each drawing counts against what the system allows a day, so a background script
    /// that writes all the time draws them every five minutes.
    private func reloadSoon() {
        let active = UIApplication.shared.applicationState == .active
        if let reload, !reload.isCancelled {
            guard active, !hurried else { return }
            reload.cancel()
        }
        hurried = active
        let wait = active ? 0.4 : max(20, 300 + (reloaded?.timeIntervalSinceNow ?? -.infinity))
        reload = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            reload = nil
            reloaded = .now
            WidgetCenter.shared.reloadTimelines(ofKind: MiniAppWidgetFiles.kind)
        }
    }
}

extension Notification.Name {
    /// An app's data took what a widget wrote; `app` in the user info.
    static let miniAppDataTaken = Notification.Name("DshMiniAppDataTaken")
}
