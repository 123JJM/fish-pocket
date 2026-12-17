import Foundation

/// A widget's script with the files it imports, as one script for JavaScriptCore, which loads no
/// modules: `__widget.define({path: function (module, exports, require) {…}, …}, entry, lines)`. Made when the app is
/// published, beside the rest of its published copy, so drawing a widget never compiles.
enum MiniAppWidgetBundler {
    /// Part of the published copy's fingerprint: a change to how widgets are put together publishes
    /// the apps that have them again.
    static let version = "widget-1"

    /// Where the published copy keeps it; hidden, so nothing serves it as a file of the app's.
    static func file(_ widget: MiniAppWidgetSpec) -> String { ".widgets/\(widget.key).js" }

    /// What fails to compile becomes a script that throws the reason, so the widget reports it as any other error.
    static func bundle(_ folder: URL, entry: String) -> String {
        var modules: [(path: String, code: String)] = []
        var queue = [entry]
        var seen = Set(queue)
        while let path = queue.popLast() {
            let file = folder.appending(path: path)
            guard let source = try? String(contentsOf: file, encoding: .utf8) else {
                modules.append((path, "throw new Error(\(MiniAppServer.jsString("\(path) does not exist")));"))
                continue
            }
            if file.pathExtension == "json" {
                modules.append((path, "module.exports = \(source);"))
                continue
            }
            let code: String
            switch MiniAppCompiler.shared.compile(source, file: path, widget: true) {
            case .success(let compiled): code = compiled
            case .failure(let error): code = "throw new SyntaxError(\(MiniAppServer.jsString("\(path): \(error.message)")));"
            }
            modules.append((path, code))
            for next in imports(code, of: path) where seen.insert(next).inserted { queue.append(next) }
        }
        let body = modules.map { "\(MiniAppServer.jsString($0.path)): function (module, exports, require) {\n\($0.code)\n}" }.joined(separator: ",\n")
        // The line each file's code begins after, for errors to name the file and line the agent wrote.
        var line = 2, lines: [String] = []
        for (path, code) in modules {
            lines.append("\(MiniAppServer.jsString(path)): \(line)")
            line += code.components(separatedBy: "\n").count + 2
        }
        return "__widget.define({\n\(body)\n}, \(MiniAppServer.jsString(entry)), { \(lines.joined(separator: ", ")) });\n"
    }

    /// The app's own files `code` requires, by their path in the folder.
    private static func imports(_ code: String, of path: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\brequire\((["'])(\.{1,2}/[^"']+)\1\)"#) else { return [] }
        return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            Range(match.range(at: 2), in: code).flatMap { resolve(String(code[$0]), from: path) }
        }
    }

    /// `./x` and `../x` from `path`; nil outside the app's folder. The runtime's `require` does the same.
    static func resolve(_ spec: String, from path: String) -> String? {
        var parts = path.split(separator: "/").dropLast().map(String.init)
        for part in spec.split(separator: "/") {
            switch part {
            case ".": continue
            case "..":
                guard !parts.isEmpty else { return nil }
                parts.removeLast()
            default: parts.append(String(part))
            }
        }
        return parts.joined(separator: "/")
    }
}
