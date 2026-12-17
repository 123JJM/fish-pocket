import Foundation
import Network

/// Only the app has an engine log (EngineClient.note).
enum EnginePaths {
    static let shared = ""
    static func real(_ path: String) -> URL { URL(fileURLWithPath: "/dev/null") }
}

/// A real loopback WebSocket. Control exactly when the server answers an open or a ping.
@main
enum StreamMuxTests {
    static func receive(_ socket: NWConnection) async -> JSON {
        await withCheckedContinuation { reply in
            socket.receiveMessage { data, context, _, error in
                precondition(error == nil)
                let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
                if meta?.opcode == .ping {
                    send(socket, data, .pong)
                    reply.resume(returning: ["type": "ping"])
                } else {
                    reply.resume(returning: try! JSON.parse(data!))
                }
            }
        }
    }

    static func send(_ socket: NWConnection, _ frame: JSON) {
        send(socket, try! JSONEncoder().encode(frame), .text)
    }

    static func send(_ socket: NWConnection, _ data: Data?, _ opcode: NWProtocolWebSocket.Opcode) {
        let meta = NWProtocolWebSocket.Metadata(opcode: opcode)
        let context = NWConnection.ContentContext(identifier: "test", metadata: [meta])
        socket.send(content: data, contentContext: context,
                    isComplete: true, completion: .contentProcessed { error in precondition(error == nil) })
    }

    static func expectTimeout(_ stream: AsyncThrowingStream<JSON, Error>) async throws {
        do {
            for try await _ in stream { fatalError("unexpected message") }
            fatalError("expected a timeout")
        } catch let error as URLError where error.code == .timedOut {}
    }

    static func main() async throws {
        Task.detached {
            try? await Task.sleep(for: .seconds(15))
            fatalError("StreamMuxTests: stuck waiting for a socket or frame")
        }
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = false
        params.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        let listener = try NWListener(using: params)
        defer { listener.cancel() }
        let (connections, incoming) = AsyncStream<NWConnection>.makeStream()
        let queue = DispatchQueue(label: "StreamMuxTests")
        listener.newConnectionHandler = { socket in
            socket.start(queue: queue)
            incoming.yield(socket)
        }
        listener.start(queue: queue)
        while (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        let url = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!
        let mux = StreamMux(client: EngineClient(launchURL: url), readyTimeout: .milliseconds(800), pingTimeout: .milliseconds(400))
        var sockets = connections.makeAsyncIterator()

        // All followers share one connection. Missing ready must end them all, including
        // the events stream even if other subscriptions still receive messages.
        let events = mux.open("$events", [:])
        let workspace = mux.open("workspace/follow", [:])
        let first = await sockets.next()!
        let opens = [await receive(first), await receive(first)]
        let other = opens.first { $0["endpoint"].string == "workspace/follow" }!
        send(first, ["type": "item", "streamId": other["streamId"], "value": ["type": "baseline"]])
        var work = workspace.makeAsyncIterator()
        let baseline = try await work.next()
        precondition(baseline?["type"].string == "baseline")
        try await expectTimeout(events)
        try await expectTimeout(workspace)
        first.cancel()

        // A healthy foreground ping and the old ready deadline both leave the new stream up.
        let next = mux.open("$events", [:])
        let second = await sockets.next()!
        let id = await receive(second)["streamId"]
        send(second, ["type": "item", "streamId": id, "value": ["type": "ready"]])
        var iterator = next.makeAsyncIterator()
        let ready = try await iterator.next()
        precondition(ready?["type"].string == "ready")
        mux.checkConnection()
        let ping = await receive(second)
        precondition(ping["type"].string == "ping")
        try await Task.sleep(for: .seconds(1))
        send(second, ["type": "item", "streamId": id, "value": ["type": "emit"]])
        let event = try await iterator.next()
        precondition(event?["type"].string == "emit")

        // A silent socket after suspension: the consumer gets to retry on a fresh socket.
        mux.checkConnection()
        try await expectTimeout(next)
        second.cancel()
        let last = mux.open("$events", [:])
        let third = await sockets.next()!
        let lastId = await receive(third)["streamId"]
        send(third, ["type": "end", "streamId": lastId])
        for try await _ in last { fatalError("unexpected event") }
        third.cancel()
        print("StreamMux: missing ready, healthy ping, missed pong and reconnection passed")
    }
}
