import Foundation

/// One home-screen widget of a Mini App, as the widget extension sees it: what `app.json` says under
/// `widgets`, with the app's own name and icon.
struct MiniAppWidgetInfo: Codable, Hashable, Identifiable {
    let app: String
    let key: String
    let name: String
    let appName: String
    /// The app's emoji and `#RRGGBB`, for what is drawn in a widget's place.
    let icon: String
    let color: String
    /// Which generation of widgets it was written for (`"api"`): the runtime that draws it.
    let api: Int
    /// The version of `fishpocket` its app was made for (`"sdk"`): what came later it does not have.
    let sdk: String?
    /// Made for a later Fish Pocket than this one.
    let tooNew: Bool
    /// The sizes it says it is drawn for, by name.
    let sizes: [String]
    /// How often it wants fresh data, in minutes; nil: only when the app's data changes.
    let refresh: Int?
    /// Its compiled script's file in `MiniAppWidgetFiles.code`, named by what is in it.
    let code: String

    /// What the home screen remembers of a placed widget, for good: `<app>/<key>`.
    var id: String { "\(app)/\(key)" }

    /// The sizes of a home screen, smallest first.
    static let allSizes = ["small", "medium", "large", "extraLarge"]

    /// The layout a widget placed at `size` is drawn with: its own, else the next smaller one it has,
    /// given all the room there is. The system offers every size of every widget, whatever it was
    /// drawn for. nil when all it has are larger.
    func layout(for size: String) -> String? {
        guard let placed = Self.allSizes.firstIndex(of: size) else { return nil }
        return Self.allSizes[...placed].last(where: sizes.contains)
    }
}

/// What a widget may take, to stay well inside the 30 MB its process has: the numbers of
/// `widget-api.json` (engine/test/widget-api.test.mjs holds the two together), and the app's own.
enum MiniAppWidgetLimits {
    /// Read in one drawing, storage and network together: reading JSON takes about six times its size.
    static let loadBytes = 512 << 10
    /// Pictures of all the moments drawn ahead, decoded.
    static let imageBytes = 4 << 20
    /// How long the script may run without a pause, and how long one `load` or action may take in all.
    static let computeSeconds = 2.0
    static let waitSeconds = 10.0
    /// How many moments are drawn ahead, now included.
    static let moments = 61
    /// How many of them one script engine draws: what they leave behind goes with it.
    static let momentsAtOnce = 10
    /// All of them together, as the runtime writes them: 60 of an ordinary widget, a third of that of the fullest.
    static let aheadBytes = 1 << 20
    /// The app's own picture files, copied to where a widget can read them.
    static let pictureFileBytes = 2 << 20
    static let pictureFolderBytes = 10 << 20
}

/// What the app and its Mini App widget extension share, in the App Group container. A Mini App's
/// folder is in the app's own container, where the extension cannot reach, so the app copies over
/// what its widgets need, and the extension leaves what it wrote for the app to take back:
///
/// - `index.json`: the widgets there are, and what their scripts may call (the app writes).
/// - `code/<name>.js`: their compiled scripts (the app writes).
/// - `data/<app>/<key>.json`: a copy of the app's `.data`; an empty `<key>.large` for a value larger
///   than a widget may read (the app writes).
/// - `files/<app>/…`: the app's own pictures (the app writes).
/// - `writes/<app>/<time>-<id>.json`: one `storage.set` or `remove` each (a widget writes, the app
///   takes it into `.data` and deletes it).
/// - `state/<app>/<key>.json`: the widget's last data and its last error (the extension writes).
/// - `log/<app>.log`: what widgets printed (the extension writes, the app moves it into the app's folder).
///
/// Each file has one writer and is written whole, so neither side ever locks: a process suspended
/// while it holds a lock in here would be ended by the system.
///
/// After an update the extension may draw before the app has run, from what the version before wrote:
/// a field added to any of these later has to be optional, and `code` of old has to go on running.
enum MiniAppWidgetFiles {
    /// The home screen knows every placed widget by this and by the extension's bundle ID: changing
    /// either leaves all of them showing their last picture for ever (docs/mini-app-widgets.md).
    static let kind = "MiniAppWidget"

    static let root: URL? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DshAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return container.appending(path: "mini-app-widgets", directoryHint: .isDirectory)
    }()

    static var index: URL? { root?.appending(path: "index.json") }
    static var code: URL? { folder("code") }
    static func data(_ app: String) -> URL? { folder("data/\(app)") }
    static func pictures(_ app: String) -> URL? { folder("files/\(app)") }
    static func writes(_ app: String) -> URL? { folder("writes/\(app)") }
    static func state(_ app: String) -> URL? { folder("state/\(app)") }
    static func log(_ app: String) -> URL? { root?.appending(path: "log/\(app).log") }

    private static func folder(_ path: String) -> URL? { root?.appending(path: path, directoryHint: .isDirectory) }

    /// Readable once the phone has been unlocked since it started: widgets are drawn while it is locked.
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Posted by a widget after it wrote something, to the app's data or its log: the app, if it runs, takes it at once.
    static let wrote = "com.wsw.fishpocket.miniapp-widget.wrote"

    static func tellApp() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(wrote as CFString), nil, nil, true)
    }
}

/// `index.json`.
struct MiniAppWidgetIndex: Codable, Equatable {
    /// What `fishpocket` offers in a widget (`MiniAppSDK.boot`).
    var boot = "{}"
    var widgets: [MiniAppWidgetInfo] = []

    static func read() -> MiniAppWidgetIndex {
        guard let url = MiniAppWidgetFiles.index, let data = try? Data(contentsOf: url) else { return MiniAppWidgetIndex() }
        return (try? JSONDecoder().decode(MiniAppWidgetIndex.self, from: data)) ?? MiniAppWidgetIndex()
    }

    func widget(_ id: String) -> MiniAppWidgetInfo? { widgets.first { $0.id == id } }
}

/// `fishpocket.storage` for one app, wherever its values are.
protocol MiniAppWidgetStorage: Sendable {
    func read(_ key: String) throws -> String?
    func write(_ key: String, json: String) throws
    func remove(_ key: String) throws
    func keys() -> [String]
}

/// One value a widget wrote, until the app has taken it. `json` nil: the key was removed.
struct MiniAppWidgetWrite: Codable {
    let key: String
    let json: String?
    let at: Date
    /// Written while it was being drawn, not by a tap: no reason to draw again, or it would never end.
    let quiet: Bool

    /// What widgets wrote and the app has not taken yet, oldest first.
    static func pending(_ app: String) -> [(file: URL, write: MiniAppWidgetWrite)] {
        guard let folder = MiniAppWidgetFiles.writes(app),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return [] }
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(MiniAppWidgetWrite.self, from: $0) }.map { (file, $0) }
        }
    }
}

/// The app's data as its widgets see it in their extension: the app's copy, with what widgets wrote
/// since on top. Writing only adds a file; the app merges it into `.data`, where the later write of
/// the two wins, key by key.
struct MiniAppWidgetSharedData: MiniAppWidgetStorage {
    let app: String
    /// For drawing, not for an action.
    var quiet = false

    func read(_ key: String) throws -> String? {
        if let write = MiniAppWidgetWrite.pending(app).last(where: { $0.write.key == key })?.write { return write.json }
        guard let folder = MiniAppWidgetFiles.data(app) else { return nil }
        if FileManager.default.fileExists(atPath: folder.appending(path: key + ".large").path) { throw MiniAppSDKError.tooLarge }
        return try? String(contentsOf: folder.appending(path: key + ".json"), encoding: .utf8)
    }

    func write(_ key: String, json: String) throws { try add(MiniAppWidgetWrite(key: key, json: json, at: .now, quiet: quiet)) }

    func remove(_ key: String) throws { try add(MiniAppWidgetWrite(key: key, json: nil, at: .now, quiet: quiet)) }

    func keys() -> [String] {
        let files = MiniAppWidgetFiles.data(app).flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
        var keys = Set(files.map { ($0 as NSString).deletingPathExtension })
        for (_, write) in MiniAppWidgetWrite.pending(app) {
            if write.json == nil { keys.remove(write.key) } else { keys.insert(write.key) }
        }
        return keys.sorted()
    }

    private func add(_ write: MiniAppWidgetWrite) throws {
        guard let folder = MiniAppWidgetFiles.writes(app) else { throw MiniAppSDKError("failed", "The app's data cannot be reached.") }
        let before = MiniAppWidgetWrite.pending(app).filter { $0.write.key == write.key }
        // Named by the time, then by a count, so that they sort in the order they were made.
        let order = Self.count.next()
        let name = String(format: "%015.0f-%06d-%@.json", write.at.timeIntervalSince1970 * 1000, order, UUID().uuidString)
        try MiniAppWidgetFiles.write(try JSONEncoder().encode(write), to: folder.appending(path: name))
        // Only the last one of a key counts: a counter tapped all day with the app closed stays one file.
        for (file, _) in before { try? FileManager.default.removeItem(at: file) }
    }

    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value = (value + 1) % 1_000_000; return value } }
    }

    private static let count = Count()
}

/// What a widget had last: its data, to draw while new data cannot be had, and what went wrong.
struct MiniAppWidgetState: Codable {
    /// The script the rest is about; another one starts over.
    var code = ""
    /// The last `load` that worked, as JSON, and when.
    var data: String?
    var loadedAt: Date?
    /// Why the last drawing or action failed, for the app to show and the agent to fix.
    var error: String?
    /// It ran past its time: not run again until its script changes.
    var halted = false

    static func read(_ widget: MiniAppWidgetInfo) -> MiniAppWidgetState {
        guard let url = file(widget), let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(MiniAppWidgetState.self, from: data), state.code == widget.code else {
            return MiniAppWidgetState(code: widget.code)
        }
        return state
    }

    func save(_ widget: MiniAppWidgetInfo) {
        guard let url = Self.file(widget), let data = try? JSONEncoder().encode(self) else { return }
        try? MiniAppWidgetFiles.write(data, to: url)
    }

    private static func file(_ widget: MiniAppWidgetInfo) -> URL? {
        MiniAppWidgetFiles.state(widget.app)?.appending(path: widget.key + ".json")
    }
}
