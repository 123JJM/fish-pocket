import Foundation
import JavaScriptCore

/// A JavaScriptCore context with what a Mini App's script has outside a page: timers, `fetch`,
/// `console` and `fishpocket` (SDK/miniapp-background.js, then SDK/miniapp-sdk.js). A background
/// script runs in one as long as Fish Pocket runs (MiniAppBackground.swift); a widget gets a new one
/// each time it is drawn (MiniAppWidgetRuntime.swift). Everything a script does happens on the host's
/// own queue, one thing at a time, as on a page.
final class MiniAppScriptHost: @unchecked Sendable {
    /// Answers one `fishpocket` call with the JSON text the SDK reads. Called on `queue`.
    typealias Post = (_ method: String, _ args: String, _ reply: @escaping @Sendable (String) -> Void) -> Void

    let queue: DispatchQueue
    private let post: Post
    private let log: (_ level: String, _ text: String) -> Void
    /// How much of a response the script may still read, and what it then read; nil: as a page.
    struct Allowance {
        let left: () -> Int
        let used: (Int) throws -> Void
    }

    private let allowance: Allowance?
    // Only touched on `queue`.
    private(set) var context: JSContext?
    private var timers: [Int: DispatchSourceTimer] = [:]
    private(set) var stopped = false
    /// Its own, so that stopping the script cancels what it is fetching (MiniAppNetwork).
    private let session = MiniAppNetwork.session()

    /// Since when the script has been running without a pause; nil while it waits (for a timer, the
    /// network, the next call). Read from any thread.
    var busySince: Date? { busy.withLock { since } }
    private let busy = NSLock()
    private var since: Date?

    /// Everything that enters the script goes through here.
    func enter(_ body: @escaping () -> Void) {
        queue.async { [self] in
            busy.withLock { since = .now }
            body()
            busy.withLock { since = nil }
        }
    }

    /// The shortest wait of a repeating timer: there are no frames to keep up with.
    static let minimumInterval = 1000
    static let minimumTimeout = 10

    init(label: String, qos: DispatchQoS = .utility, post: @escaping Post, log: @escaping (String, String) -> Void,
         allowance: Allowance? = nil) {
        queue = DispatchQueue(label: label, qos: qos, autoreleaseFrequency: .workItem)
        self.post = post
        self.log = log
        self.allowance = allowance
    }

    /// Makes the context; on `queue`. `boot` is what `MiniAppSDK.boot` says the script may call.
    func prepare(name: String, boot: String, exception: @escaping (JSValue?) -> Void) -> JSContext? {
        guard !stopped, let context = JSContext() else { return nil }
        context.name = name
        self.context = context
        context.exceptionHandler = { _, value in exception(value) }
        context.setObject(native(in: context), forKeyedSubscript: "__fishpocketNative" as NSString)
        context.evaluateScript("var __fishpocketBoot = \(boot);")
        context.evaluateScript(Self.prelude, withSourceURL: URL(string: "fishpocket://background-prelude.js"))
        context.evaluateScript(Self.sdk, withSourceURL: URL(string: "fishpocket://miniapp-sdk.js"))
        context.evaluateScript("delete globalThis.webkit; delete globalThis.__fishpocketNative;")
        return context
    }

    /// Ends the script: its timers and requests with it. On `queue`.
    func stop() {
        guard !stopped else { return }
        stopped = true
        timers.values.forEach { $0.cancel() }
        timers = [:]
        context = nil
        session.invalidateAndCancel()
    }

    func call(_ function: String, _ arguments: Any...) {
        guard !stopped, let context else { return }
        context.objectForKeyedSubscript(function)?.call(withArguments: arguments)
    }

    /// An exception as one line, and its stack for the log.
    static func describe(_ exception: JSValue) -> (message: String, stack: String?) {
        var message = exception.toString() ?? "error"
        if let line = exception.objectForKeyedSubscript("line"), line.isNumber { message += " (line \(line.toInt32()))" }
        return (message, exception.objectForKeyedSubscript("stack").flatMap { $0.isString ? $0.toString() : nil })
    }

    // MARK: What the prelude calls

    private func native(in context: JSContext) -> JSValue {
        let native = JSValue(newObjectIn: context)!
        let post: @convention(block) (String, String, Int) -> Void = { [weak self] method, args, id in
            guard let self else { return }
            self.post(method, args) { [weak self] reply in
                self?.enter { self?.call("__fishpocketReply", id, reply) }
            }
        }
        let timer: @convention(block) (Int, Double, Bool) -> Void = { [weak self] id, ms, repeats in self?.addTimer(id, ms, repeats) }
        let clear: @convention(block) (Int) -> Void = { [weak self] id in self?.timers.removeValue(forKey: id)?.cancel() }
        let print: @convention(block) (String, String) -> Void = { [weak self] level, text in self?.log(level, text) }
        let fetch: @convention(block) (Int, String, String, String, JSValue) -> Void = { [weak self] id, url, method, headers, body in
            self?.fetch(id, url, method, headers, body.isString ? body.toString() : nil)
        }
        native.setObject(post, forKeyedSubscript: "post" as NSString)
        native.setObject(timer, forKeyedSubscript: "timer" as NSString)
        native.setObject(clear, forKeyedSubscript: "clear" as NSString)
        native.setObject(print, forKeyedSubscript: "log" as NSString)
        native.setObject(fetch, forKeyedSubscript: "fetch" as NSString)
        native.setObject(Bundle.main.preferredLocalizations.first ?? "en", forKeyedSubscript: "language" as NSString)
        return native
    }

    private func addTimer(_ id: Int, _ ms: Double, _ repeats: Bool) {
        guard !stopped else { return }
        let wait = max(Int(ms.isFinite ? ms : 0), repeats ? Self.minimumInterval : Self.minimumTimeout)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // Some leeway lets the system wake the phone for several things at once.
        timer.schedule(deadline: .now() + .milliseconds(wait), repeating: repeats ? .milliseconds(wait) : .never,
                       leeway: .milliseconds(max(10, wait / 10)))
        timer.setEventHandler { [weak self] in
            guard let self, !self.stopped else { return }
            if !repeats { self.timers.removeValue(forKey: id)?.cancel() }
            self.busy.withLock { self.since = .now }
            self.call("__fishpocketFire", id)
            self.busy.withLock { self.since = nil }
        }
        timers.removeValue(forKey: id)?.cancel()
        timers[id] = timer
        timer.resume()
    }

    /// The script's `fetch`: sent by MiniAppNetwork, as `fishpocket.net.fetch` from a page, with
    /// text going out and coming back.
    private func fetch(_ id: Int, _ address: String, _ method: String, _ headers: String, _ body: String?) {
        let fields = (try? JSONSerialization.jsonObject(with: Data(headers.utf8))) as? [String: String] ?? [:]
        let session = session, allowance = allowance
        Task {
            let result: [String: Any]
            do {
                let reply = try await MiniAppNetwork.send(address, method: method, headers: fields, body: body.map { Data($0.utf8) }, limit: allowance?.left(), in: session)
                try allowance?.used(reply.body.count)
                result = ["status": reply.status, "statusText": reply.statusText, "url": reply.url, "redirected": reply.redirected,
                          "headers": reply.headers, "body": String(decoding: reply.body, as: UTF8.self)]
            } catch let error as MiniAppSDKError {
                result = ["error": error.message]
            } catch {
                result = ["error": error.localizedDescription]
            }
            self.enter { self.call("__fishpocketFetched", id, Self.text(result)) }
        }
    }

    private static func text(_ object: [String: Any]) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8), as: UTF8.self)
    }

    /// `window`, timers, `console`, `fetch` and the SDK's message handler.
    private static let prelude = resource("miniapp-background")
    /// `window.fishpocket`, the same script every page gets.
    static let sdk = resource("miniapp-sdk")

    static func resource(_ name: String, _ ext: String = "js") -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("\(name).\(ext) is missing from the bundle")
            return ""
        }
        return text
    }
}
