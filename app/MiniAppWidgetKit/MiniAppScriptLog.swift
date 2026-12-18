import Foundation

/// What a script with no page prints, and its errors: `.background.log` in the app's folder for a
/// background script, `.widget.log` for its widgets. Hidden, so publishing leaves it out, and the
/// agent reads it to see how its script does. Kept short.
final class MiniAppScriptLog: @unchecked Sendable {
    static let background = ".background.log"
    static let widget = ".widget.log"
    private static let maxBytes = 200 << 10
    private let file: URL
    private let lock = NSLock()

    init(_ file: URL) {
        self.file = file
    }

    func write(_ level: String, _ text: String) { append(Self.line(level, text)) }

    static func line(_ level: String, _ text: String) -> String {
        "\(Date.now.ISO8601Format()) [\(level)] \(text.prefix(4000))\n"
    }

    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = try? FileHandle(forWritingTo: file) else {
            try? Data(line.utf8).write(to: file)
            return
        }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        if end > Self.maxBytes, let data = try? Data(contentsOf: file) {
            // The newer half, from a line's start.
            var tail = data.suffix(Self.maxBytes / 2)
            if let newline = tail.firstIndex(of: 0x0A) { tail = tail[(newline + 1)...] }
            try? handle.truncate(atOffset: 0)
            try? handle.write(contentsOf: tail)
        }
        try? handle.write(contentsOf: Data(line.utf8))
    }
}

/// What the script prints, left for the app to move into the Mini App's folder.
enum MiniAppWidgetLog {
    static func writer(_ widget: MiniAppWidgetInfo) -> (String, String) -> Void {
        guard let url = MiniAppWidgetFiles.log(widget.app) else { return { _, _ in } }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let log = MiniAppScriptLog(url)
        return { level, text in log.append(MiniAppScriptLog.line(level, "\(widget.key): \(text)")) }
    }
}
