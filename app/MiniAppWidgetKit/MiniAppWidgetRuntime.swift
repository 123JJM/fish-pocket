import Foundation
import JavaScriptCore

/// Why a widget could not be drawn.
enum MiniAppWidgetFailure: Error {
    /// Its script failed, with its own message.
    case script(String)
    /// It ran on and on. JavaScriptCore has no public way to stop a script, so its thread is left to
    /// itself and the app goes on without it. Ending the process instead would leave the widget's
    /// buttons dead until the system next draws it.
    case stuck(String)

    var message: String {
        switch self {
        case .script(let message), .stuck(let message): message
        }
    }
}

/// Runs a widget's script: its data, its actions, and what it draws. One per drawing: a new context
/// each time, gone with it, so nothing a script leaves behind reaches the next one.
///
/// What a widget may be written with is fixed for good for each `api` generation, so each has a
/// runtime script of its own in the bundle (`widget-runtime-1.js`), which stays there unchanged in
/// what it means. What it hands to `MiniAppWidgetPicture` is between the two of them, in one version
/// of the app, and may change.
final class MiniAppWidgetRuntime: @unchecked Sendable {
    /// The newest generation this Fish Pocket draws. A widget for a later one is not run.
    static let api = 1

    /// How much it has read so far, from storage and the network.
    var read: Int { MiniAppWidgetLimits.loadBytes - budget.left }
    private let budget = Budget()
    private let host: MiniAppScriptHost
    private let name: String
    private let code: String
    private let boot: String
    private let generation: Int
    private let sdk: String?
    // Only touched on the host's queue.
    private var waiting: [Int: (Result<String, MiniAppWidgetFailure>) -> Void] = [:]
    private var next = 0
    private var failure: String?
    private var ready = false

    /// - Parameters:
    ///   - log: what the script prints and its errors.
    init(_ widget: MiniAppWidgetInfo, code: String, boot: String, storage: MiniAppWidgetStorage, log: @escaping (String, String) -> Void) {
        name = widget.id
        self.code = code
        self.boot = boot
        generation = widget.api
        sdk = widget.sdk
        let budget = budget
        host = MiniAppScriptHost(label: "fishpocket.miniapp.widget", qos: .userInitiated, post: { method, args, reply in
            reply(Self.answer(method, args, storage, budget))
        }, log: log, allowance: MiniAppScriptHost.Allowance(left: { budget.left }, used: { try budget.take($0) }))
    }

    deinit {
        // Its queue may be stuck in the script: then this waits there with it, holding only the context.
        let host = host
        host.queue.async { host.stop() }
    }

    /// The widget's data, as JSON: what its `load` returned, or `null` when it has none.
    func load(now: Date) async throws -> String {
        try await run("load", [now.milliseconds])
    }

    /// One of its `actions`, with the button's `args` as JSON.
    func act(_ action: String, args: String, now: Date) async throws {
        _ = try await run("act", [action, args, now.milliseconds])
    }

    /// The later moments at which it looks different with the same data, soonest first; and what was
    /// wrong with its `redrawAt`, which is then as if it were not there.
    func moments(data: String, now: Date, atMost: Int) async throws -> (dates: [Date], problem: String?) {
        let answer = (try? JSON.parse(Data(try await run("moments", [data, now.milliseconds, atMost]).utf8))) ?? .null
        return (answer["times"].array.compactMap(\.double).map { Date(timeIntervalSince1970: $0 / 1000) }, answer["problem"].string)
    }

    /// What it draws, for `MiniAppWidgetPicture`.
    func draw(data: String, size: String, width: Double, height: Double, now: Date) async throws -> String {
        try await run("draw", [data, size, width, height, now.milliseconds])
    }

    // MARK: Running

    /// Calls `__widget.<function>(id, …)` and waits for the script to settle it: not past
    /// `computeSeconds` without a pause, nor `waitSeconds` in all, the network included.
    private func run(_ function: String, _ arguments: [Any]) async throws -> String {
        let once = Once()
        return try await withCheckedThrowingContinuation { continuation in
            let started = Date.now
            let watch = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
            watch.schedule(deadline: .now() + 0.25, repeating: 0.25)
            watch.setEventHandler { [host] in
                let failure: MiniAppWidgetFailure
                if let busy = host.busySince, Date.now.timeIntervalSince(busy) > MiniAppWidgetLimits.computeSeconds {
                    failure = .stuck("\(function) ran for more than \(Int(MiniAppWidgetLimits.computeSeconds)) seconds without a pause: is there a loop that never ends?")
                } else if Date.now.timeIntervalSince(started) > MiniAppWidgetLimits.waitSeconds {
                    failure = .script("\(function) took longer than \(Int(MiniAppWidgetLimits.waitSeconds)) seconds")
                } else { return }
                once.run { watch.cancel(); continuation.resume(throwing: failure) }
            }
            watch.resume()
            func settle(_ result: Result<String, MiniAppWidgetFailure>) {
                once.run { watch.cancel(); continuation.resume(with: result) }
            }
            host.enter { [self] in
                if !ready { prepare() }
                if let failure { return settle(.failure(.script(failure))) }
                next += 1
                let id = next
                waiting[id] = settle
                host.context?.objectForKeyedSubscript("__widget")?.objectForKeyedSubscript(function)?.call(withArguments: [id] + arguments)
                // A throw outside any promise: the call will not settle.
                if let failure, let done = waiting.removeValue(forKey: id) { done(.failure(.script(failure))) }
            }
        }
    }

    /// The context, the runtime for the widget's generation, and the widget's own script. On the queue.
    private func prepare() {
        ready = true
        guard let context = host.prepare(name: "Widget · \(name)", boot: boot, exception: { [weak self] in self?.failed($0) }) else {
            failure = "The script could not be started."
            return
        }
        let settle: @convention(block) (Int, Bool, String) -> Void = { [weak self] id, ok, text in
            guard let self, let done = self.waiting.removeValue(forKey: id) else { return }
            done(ok ? .success(text) : .failure(.script(text)))
        }
        context.setObject(settle, forKeyedSubscript: "__widgetSettle" as NSString)
        context.evaluateScript("var __widgetApi = \(Self.contract(generation));")
        context.setObject(sdk, forKeyedSubscript: "__widgetSdk" as NSString)
        context.evaluateScript(Self.script(generation), withSourceURL: URL(string: "fishpocket://widget-runtime-\(generation).js"))
        context.evaluateScript(code, withSourceURL: URL(string: "fishapp://\(name).js"))
    }

    private func failed(_ exception: JSValue?) {
        guard let exception else { return }
        failure = failure ?? MiniAppScriptHost.describe(exception).message
    }

    private static func script(_ generation: Int) -> String { MiniAppScriptHost.resource("widget-runtime-\(generation)") }
    /// The elements and props of the generation, as the runtime checks them and fills in defaults.
    static func contract(_ generation: Int) -> String {
        MiniAppScriptHost.resource(generation == api ? "widget-api" : "widget-api-\(generation)", "json")
    }

    // MARK: fishpocket.storage

    /// What one drawing has read so far.
    private final class Budget: @unchecked Sendable {
        private let lock = NSLock()
        private var read = 0
        var left: Int { lock.withLock { max(0, MiniAppWidgetLimits.loadBytes - read) } }
        func take(_ bytes: Int) throws {
            try lock.withLock {
                guard read + bytes <= MiniAppWidgetLimits.loadBytes else { throw MiniAppSDKError.tooLarge }
                read += bytes
            }
        }
    }

    private static func answer(_ method: String, _ args: String, _ storage: MiniAppWidgetStorage, _ budget: Budget) -> String {
        func encoded(_ value: JSON) -> String { (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
        do {
            if method == "storage.keys" { return encoded(["value": .array(storage.keys().map(JSON.string))]) }
            let parsed = (try? JSON.parse(Data(args.utf8))) ?? .null
            guard let key = parsed["key"].string, MiniAppWidgetKey.valid(key) else {
                throw MiniAppSDKError("invalid-argument", "A key is 1–128 letters, digits, '_', '-' or '.', and does not start with '.' or '-'.")
            }
            switch method {
            case "storage.get":
                guard let json = try storage.read(key) else { return "{\"value\":null}" }
                try budget.take(json.utf8.count)
                return "{\"value\":\(json)}"
            case "storage.set":
                guard let json = parsed["json"].string else { throw MiniAppSDKError("invalid-argument", "storage.set needs a value.") }
                guard json.utf8.count <= MiniAppWidgetLimits.loadBytes else { throw MiniAppSDKError.tooLarge }
                try storage.write(key, json: json)
                return "{\"value\":null}"
            case "storage.remove":
                try storage.remove(key)
                return "{\"value\":null}"
            default:
                throw MiniAppSDKError("unavailable", "fishpocket.\(method) does not work in a widget: it has fishpocket.storage and fetch.")
            }
        } catch let error as MiniAppSDKError {
            return encoded(["error": ["code": .string(error.code), "message": .string(error.message)]])
        } catch {
            return encoded(["error": ["code": "failed", "message": .string(error.localizedDescription)]])
        }
    }

    /// Runs one of several: the script settling, or its time running out.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func run(_ body: () -> Void) {
            let first = lock.withLock { () -> Bool in
                defer { done = true }
                return !done
            }
            if first { body() }
        }
    }
}

/// A storage key is a file's name: nothing hidden, nothing outside the folder, nothing a shell needs quoted.
enum MiniAppWidgetKey {
    static func valid(_ key: String) -> Bool {
        guard (1...128).contains(key.count), let first = key.unicodeScalars.first, first != "." && first != "-" else { return false }
        return key.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "_-.".unicodeScalars.contains($0) }
    }
}

extension Date {
    /// As JavaScript counts time.
    var milliseconds: Double { (timeIntervalSince1970 * 1000).rounded() }
}
