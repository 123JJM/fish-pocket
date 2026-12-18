import Foundation

// What DeepSeek's balance answer says about a key just saved (`app/DshIOS/Models/DeepSeekKeyBalance.swift`).
// Run with `scripts/test-swift-units.sh`.

@main
enum DeepSeekKeyBalanceTests {
    static func main() {
        var failures = 0
        func expect(_ ok: Bool, _ what: String) {
            if ok { print("ok   \(what)") } else { failures += 1; print("FAIL \(what)") }
        }
        func body(_ text: String) -> Data { Data(text.utf8) }

        // The answer's shape, as DeepSeek gives it.
        let funded = #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"12.30","granted_balance":"0.00","topped_up_balance":"12.30"}]}"#
        let empty = #"{"is_available":false,"balance_infos":[{"currency":"CNY","total_balance":"0.00","granted_balance":"0.00","topped_up_balance":"0.00"}]}"#
        expect(DeepSeekKeyBalance.read(status: 200, body: body(funded)) == .funded, "a balance to answer with")
        expect(DeepSeekKeyBalance.read(status: 200, body: body(empty)) == .empty, "no balance")
        let refused = #"{"error":{"message":"Authentication Fails, Your api key: ****0000 is invalid","type":"authentication_error","code":"authentication_error"}}"#
        expect(DeepSeekKeyBalance.read(status: 401, body: body(refused)) == .invalid, "a key DeepSeek does not know")
        expect(DeepSeekKeyBalance.read(status: 200, body: body(#"{"balance_infos":[]}"#)) == .unknown, "no is_available says nothing")
        expect(DeepSeekKeyBalance.read(status: 200, body: body("<html>")) == .unknown, "not JSON says nothing")
        expect(DeepSeekKeyBalance.read(status: 503, body: body(empty)) == .unknown, "a server in trouble says nothing")
        expect(DeepSeekKeyBalance.read(status: 429, body: Data()) == .unknown, "too many requests says nothing")

        // Only DeepSeek's own address is asked.
        expect(DeepSeekKeyBalance.official(nil), "the route's default address")
        expect(DeepSeekKeyBalance.official("  "), "an empty address is the default")
        expect(DeepSeekKeyBalance.official("https://api.deepseek.com/anthropic"), "DeepSeek's Anthropic-style address")
        expect(DeepSeekKeyBalance.official("https://API.DeepSeek.com/v1"), "the host in any case")
        expect(!DeepSeekKeyBalance.official("https://relay.example.com/v1"), "a relay is not asked")
        expect(!DeepSeekKeyBalance.official("https://api.deepseek.com.example.com"), "a look-alike host is not asked")
        expect(!DeepSeekKeyBalance.official("not a url"), "an address that is not one is not asked")

        if failures > 0 { print("\(failures) failed"); exit(1) }
    }
}
