import Foundation

/// The engine's streaming endpoints (`session/follow`, `workspace/follow`, …)
/// share one WebSocket at `/api/remote.mux`. Each logical stream is opened
/// with `{type:"open", streamId, endpoint, payload:{args}}`; the engine
/// answers with `item` frames and finishes with `end` or `error`; the client
/// may `cancel`. One socket per connection, reopened on demand.
final class StreamMux: NSObject, @unchecked Sendable, URLSessionWebSocketDelegate {
    private let client: EngineClient
    private let session = URLSession(configuration: .ephemeral)
    private var task: URLSessionWebSocketTask?
    private var streams: [String: AsyncThrowingStream<JSON, Error>.Continuation] = [:]
    private let lock = NSLock()

    /// A local engine answers these even when there are no events to send. A timeout belongs
    /// to just that request on just that socket, never to a later connection.
    private enum Check: Equatable { case ready(String), pong(UUID) }
    private var pending: Check?
    /// When the current socket last delivered anything: a frame or a pong.
    private var heard = ContinuousClock.now
    /// A check fails once the socket has said nothing at all for this long. A busy engine is
    /// late, not gone: it is one thread, and a long turn, a session read on the phone's slow
    /// JavaScript or the reconnect's own burst of follows can hold it for several seconds.
    /// Cutting the socket then drops every follow at once, and their reopening is more work for
    /// the same busy engine, which then misses the next deadline too.
    private let quiet: Duration
    /// While the socket keeps talking, a check still gives up after this long.
    private let limit: Duration

    init(client: EngineClient, quiet: Duration = .seconds(20), limit: Duration = .seconds(60)) {
        self.client = client
        self.quiet = quiet
        self.limit = limit
    }

    /// Open one logical stream; the sequence ends with the engine's `end`, throws its `error`,
    /// and cancels the stream on the engine when the consumer stops iterating.
    func open(_ endpoint: String, _ args: JSON) -> AsyncThrowingStream<JSON, Error> {
        openDuplex(endpoint, args).items
    }

    /// A stream that also carries the client's items up (e.g. terminal input):
    /// `send` delivers one `item` frame on the same logical stream.
    func openDuplex(_ endpoint: String, _ args: JSON) -> (items: AsyncThrowingStream<JSON, Error>, send: @Sendable (JSON) async throws -> Void) {
        let streamId = UUID().uuidString.lowercased()
        let (items, continuation) = AsyncThrowingStream<JSON, Error>.makeStream()
        let socket = lock.withLock {
            let socket = socketLocked()
            streams[streamId] = continuation
            if endpoint == "$events" { expect(.ready(streamId), on: socket) }
            return socket
        }
        continuation.onTermination = { [weak self] reason in
            guard let self, case .cancelled = reason, self.remove(streamId) != nil else { return }
            self.send(["type": "cancel", "streamId": .string(streamId)], on: socket)
        }
        send(["type": "open", "streamId": .string(streamId), "endpoint": .string(endpoint), "payload": ["args": args]], on: socket)
        let send: @Sendable (JSON) async throws -> Void = { [weak self] value in
            let message = try Self.message(["type": "item", "streamId": .string(streamId), "value": value])
            do { try await socket.send(message) }
            catch {
                if !Task.isCancelled { self?.drop(socket, error) }
                throw error
            }
        }
        return (items, send)
    }

    private func remove(_ streamId: String) -> AsyncThrowingStream<JSON, Error>.Continuation? {
        lock.withLock {
            if pending == .ready(streamId) { pending = nil }
            return streams.removeValue(forKey: streamId)
        }
    }

    /// Called under the same lock as stream registration. URLSession queues reads and writes
    /// through the handshake, so concurrent subscribers need neither extra sockets nor waiters.
    private func socketLocked() -> URLSessionWebSocketTask {
        if let task { return task }
        var components = URLComponents(url: client.origin, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = "/api/remote.mux"
        let socket = session.webSocketTask(with: client.request(components.url!))
        socket.delegate = self
        socket.maximumMessageSize = 64 * 1024 * 1024
        task = socket
        heard = .now
        socket.resume()
        receive(on: socket)
        return socket
    }

    private static func message(_ frame: JSON) throws -> URLSessionWebSocketTask.Message {
        .string(String(decoding: try JSONEncoder().encode(frame), as: UTF8.self))
    }

    private func send(_ frame: JSON, on socket: URLSessionWebSocketTask) {
        do {
            socket.send(try Self.message(frame)) { [weak self] error in
                if let error { self?.drop(socket, error) }
            }
        } catch {
            if let id = frame["streamId"].string { remove(id)?.finish(throwing: error) }
        }
    }

    /// On return from suspension the old receive may still be waiting on a dead socket.
    /// Keep a working one (and all its subscriptions) intact. An opening $events already
    /// has a deadline that covers both the handshake and the first ready frame.
    func checkConnection() {
        let check = Check.pong(UUID())
        let socket = lock.withLock { () -> URLSessionWebSocketTask? in
            guard let task, pending == nil else { return nil }
            expect(check, on: task)
            return task
        }
        socket?.sendPing { [weak self, weak socket] error in
            guard let self, let socket else { return }
            if let error { self.drop(socket, error, ifPending: check) }
            else {
                self.lock.withLock {
                    guard self.task === socket else { return }
                    self.heard = .now
                    if self.pending == check { self.pending = nil }
                }
            }
        }
    }

    /// Called under the lock. The reply and timeout race under that same lock in dispatch/drop.
    /// A dead socket fails at once (a write or read errors); this deadline is for one that never
    /// answers. Anything the socket delivers in the meantime shows it alive, and the wait goes on.
    private func expect(_ check: Check, on socket: URLSessionWebSocketTask) {
        pending = check
        let start = ContinuousClock.now
        Task { [weak self, weak socket, quiet = self.quiet, limit = self.limit] in
            var wait = quiet
            while true {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self, let socket else { return }
                // nil: give up on the socket; zero: answered or no longer this socket's.
                let next = self.lock.withLock { () -> Duration? in
                    guard self.task === socket, self.pending == check else { return .zero }
                    let now = ContinuousClock.now
                    let silent = now - max(self.heard, start)
                    if silent >= quiet || now - start >= limit { return nil }
                    return min(quiet - silent, limit - (now - start))
                }
                guard let next else {
                    let waited = (ContinuousClock.now - start).components.seconds
                    EngineClient.note("engine connection: no answer in \(waited) s; reconnecting")
                    self.drop(socket, URLError(.timedOut), ifPending: check)
                    return
                }
                if next == .zero { return }
                wait = next
            }
        }
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: data = Data()
                }
                self.lock.withLock { if self.task === task { self.heard = .now } }
                if let frame = try? JSON.parse(data) { self.dispatch(frame) }
                if self.lock.withLock({ self.task === task }) { self.receive(on: task) }
            case .failure(let error):
                self.drop(task, error)
            }
        }
    }

    private func dispatch(_ frame: JSON) {
        guard let streamId = frame["streamId"].string else { return }
        switch frame["type"].string {
        case "item":
            let value = frame["value"]
            let continuation = lock.withLock {
                if pending == .ready(streamId), value["type"].string == "ready" { pending = nil }
                return streams[streamId]
            }
            continuation?.yield(value)
        case "end":
            remove(streamId)?.finish()
        case "error":
            let error = frame["error"]
            remove(streamId)?.finish(throwing: EngineError(code: error["code"].string, message: error["message"].string ?? "stream failed", detail: error))
        default:
            break
        }
    }

    /// The socket closed: every stream on it ends with the failure, and the next open reconnects.
    private func drop(_ task: URLSessionWebSocketTask, _ error: Error, ifPending check: Check? = nil) {
        let continuations = lock.withLock { () -> [AsyncThrowingStream<JSON, Error>.Continuation]? in
            guard self.task === task, check == nil || pending == check else { return nil }
            self.task = nil
            pending = nil
            let all = Array(streams.values)
            streams.removeAll()
            return all
        }
        guard let continuations else { return }
        task.cancel()
        continuations.forEach { $0.finish(throwing: error) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let socket = task as? URLSessionWebSocketTask { drop(socket, error ?? URLError(.networkConnectionLost)) }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        drop(webSocketTask, URLError(.networkConnectionLost))
    }
}
