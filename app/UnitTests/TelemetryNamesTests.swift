import Foundation

// What usage statistics count a tool call, a counter and a page as (`app/DshIOS/Core/TelemetryNames.swift`),
// and what they send (`app/DshIOS/Core/TelemetryUpload.swift`).
// Run with `scripts/test-swift-units.sh`.

@main
enum TelemetryNamesTests {
    static func main() {
        var failures = 0
        func expect(_ ok: Bool, _ what: String) {
            if ok { print("ok   \(what)") } else { failures += 1; print("FAIL \(what)") }
        }

        expect(TelemetryNames.tool("bash", command: "node -e \"console.log(6*7)\"") == ["tool.bash", "cmd.node"], "a runtime is counted by name")
        expect(TelemetryNames.tool("vault_shell", command: "device calendar list --days 3") == ["tool.bash", "cmd.device.calendar"], "device commands by capability")
        expect(TelemetryNames.tool("bash", command: "device secret-thing") == ["tool.bash", "cmd.device"], "an unknown capability only as device")
        expect(TelemetryNames.tool("bash", command: "/usr/bin/python3 my script.py") == ["tool.bash", "cmd.python3"], "a path is counted by its program")
        expect(TelemetryNames.tool("bash", command: "cat diary-of-my-life.txt") == ["tool.bash"], "other commands are not named")
        expect(TelemetryNames.tool("bash", command: nil) == ["tool.bash"], "no command, just the tool")
        expect(TelemetryNames.tool("mcp__my-company-crm__list_deals", command: nil) == ["tool.mcp"], "a connector's tool hides its name")
        expect(TelemetryNames.tool("dsh__schedule_create", command: nil) == ["tool.schedule_create"], "a namespaced tool by its own name")
        expect(TelemetryNames.tool("Weird Tool!", command: nil) == ["tool.other"], "a name out of shape")

        expect(TelemetryNames.counter("Send.Bot.Typed") == "send.bot.typed", "counters are lowercased")
        expect(TelemetryNames.counter("miniapp.example.fruit-flip") == "miniapp.example.fruit-flip", "hyphens are kept")
        expect(TelemetryNames.counter("turn.failed.用户") == nil, "anything else is dropped")
        expect(TelemetryNames.counter(String(repeating: "a", count: 49)) == nil, "too long is dropped")

        expect(TelemetryNames.counter("send..typed") == nil, "no empty word")
        expect(TelemetryNames.counter("a.b.c.d.e") == nil, "four words at most")
        expect(TelemetryNames.counter("cmd.device.calendar") == "cmd.device.calendar", "three words are fine")

        expect(TelemetryNames.screen("bots") == "bots", "a page by its name")
        expect(TelemetryNames.screen("Bots") == nil, "pages are named in lowercase")
        expect(TelemetryNames.screen("mini/app") == nil, "one word only")

        // What goes to the statistics.
        let client = TelemetryUpload.Client(bundle: "com.example.app", os: "iOS 18.2", model: "iPhone17,1", locale: "zh-Hans")
        let website = "00000000-0000-4000-8000-000000000001"
        let at = Date(timeIntervalSince1970: 1_765_600_000.789)
        let tag = TelemetryUpload.tag(version: "1.2.5", build: "140")
        expect(tag == "1.2.5 (140)", "the tag is the version and build")

        let view = TelemetryUpload.item(TelemetryUpload.event("view", ["screen": .string("bots")], at: at, tag: tag),
                                        website: website, installId: "install-1", client: client)
        let page = view?["payload"] ?? .null
        expect(view?["type"].string == "event", "a batch item is an event")
        expect(page["url"].string == "/bots" && page["name"].isNull, "a page is a page view at its path")
        expect(page["timestamp"].double == 1_765_600_000, "at its own time, in whole seconds")
        expect(page["id"].string == "install-1" && page["website"].string == website, "the install and the app's website")
        expect(page["ip"].string == TelemetryUpload.ip && page["userAgent"].string == TelemetryUpload.userAgent,
               "the same address and user agent for every install")
        expect(page["hostname"].string == "com.example.app" && page["tag"].string == "1.2.5 (140)", "the bundle and the version")
        expect(page["device"].string == "mobile" && page["os"].string == "iOS" && page["browser"].string == "app", "the kind of device")
        expect(page["language"].string == "zh-Hans", "the app's language")

        let sent = TelemetryUpload.item(TelemetryUpload.event("send.bot.typed", at: at, tag: tag),
                                        website: website, installId: "install-1", client: client)?["payload"] ?? .null
        expect(sent["name"].string == "send.bot.typed" && sent["data"].isNull && sent["url"].isNull, "an event by its name, nothing more")

        let counted = TelemetryUpload.item(TelemetryUpload.event("tool.bash", ["count": .number(7)], at: at, tag: tag),
                                           website: website, installId: "install-1", client: client)?["payload"] ?? .null
        expect(counted["data"]["count"].double == 7, "a counter carries its count")

        let config = TelemetryUpload.item(TelemetryUpload.event("config", ["bots": .number(2)], at: at, tag: tag),
                                          website: website, installId: "install-1", client: client)?["payload"] ?? .null
        expect(config["data"]["os"].string == "iOS 18.2" && config["data"]["device_model"].string == "iPhone17,1"
               && config["data"]["bots"].double == 2, "the setup carries the system and the model")

        expect(TelemetryUpload.item(TelemetryUpload.event("view", at: at, tag: tag), website: website, installId: "i", client: client) == nil,
               "a page without its name is dropped")
        expect(TelemetryUpload.item(.object(["name": .string("x")]), website: website, installId: "i", client: client) == nil,
               "an event without its time is dropped")
        expect(TelemetryUpload.device("iPad14,3") == "tablet" && TelemetryUpload.device("Mac14,2") == "desktop", "iPads and Macs")

        expect(TelemetryUpload.counted("tool.browser") && TelemetryUpload.counted("cmd.node") && TelemetryUpload.counted("turn.completed"),
               "what the agent does is counted")
        expect(!TelemetryUpload.counted("send.bot.typed") && !TelemetryUpload.counted("call.bot"), "what the user does goes one by one")

        if failures > 0 { print("\(failures) failed"); exit(1) }
        print("all passed")
    }
}
