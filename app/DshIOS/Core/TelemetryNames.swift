import Foundation

/// The names usage statistics count things by (`Telemetry`): what a tool call becomes, and which
/// counter and page names are kept: the shapes the service takes. Names only,
/// never what was written: a tool's name, and for shell commands the command when it is one of the
/// app's own or a common runtime. Plain Foundation, so `scripts/test-swift-units.sh` checks it.
enum TelemetryNames {
    /// A counter's name in the form the service takes (`send.bot.typed`): up to four lowercase words
    /// joined by dots, 48 characters at most; or nil.
    static func counter(_ name: String) -> String? {
        let key = name.lowercased()
        return key.count <= 48 && key.range(of: #"^[a-z][a-z0-9_-]{0,31}(\.[a-z0-9_-]{1,32}){0,3}$"#, options: .regularExpression) != nil ? key : nil
    }

    /// A page's name in the form the service takes (`bots`, `sessions`): one lowercase word; or nil.
    static func screen(_ name: String) -> String? {
        name.range(of: #"^[a-z][a-z0-9_-]{0,31}$"#, options: .regularExpression) != nil ? name : nil
    }

    /// The counters a tool call adds: `tool.<name>` (a connector's tools as `tool.mcp`, a name out of
    /// shape as `tool.other`), and for `bash` the command run: `cmd.<command>`, `cmd.device.<capability>`.
    static func tool(_ name: String, command: String?) -> [String] {
        if name.hasPrefix("mcp__") { return ["tool.mcp"] }
        let base = name.components(separatedBy: "__").last ?? name
        let tool = base == "vault_shell" ? "bash" : base
        guard tool.range(of: #"^[a-z][a-z0-9_]{0,31}$"#, options: .regularExpression) != nil else { return ["tool.other"] }
        var keys = ["tool.\(tool)"]
        guard tool == "bash", let command else { return keys }
        let words = command.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        guard let first = words.first.map({ ($0 as NSString).lastPathComponent }) else { return keys }
        if first == "device", words.count > 1, capabilities.contains(words[1]) {
            keys.append("cmd.device.\(words[1])")
        } else if commands.contains(first) {
            keys.append("cmd.\(first)")
        }
        return keys
    }

    /// The app's own commands and the common runtimes, counted by name; any other command is not.
    static let commands: Set<String> = [
        "device", "browser", "mini-app", "connectors", "end-call", "desk-pet", "open", "xdg-open",
        "python", "python3", "pip", "pip3", "node", "pnpm", "pnpx", "git", "ffmpeg", "ffprobe", "curl",
    ]
    /// `device <capability>`: the capabilities of the `device` command (engine/skills/device/SKILL.md).
    static let capabilities: Set<String> = [
        "calendar", "reminders", "contacts", "photos", "location", "maps", "weather", "music", "health",
        "homekit", "alarm", "files", "compose", "clipboard",
    ]
}
