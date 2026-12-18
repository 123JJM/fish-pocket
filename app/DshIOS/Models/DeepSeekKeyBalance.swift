import Foundation

/// Whether DeepSeek answers with an API key just saved. A key made on a new DeepSeek platform
/// account has no balance yet, and the first message fails with 当前请求的额度已用尽; asked at the
/// moment the key is saved, the app can say so before the user writes anything (`KeyBalanceNotice`).
/// DeepSeek's own `GET /user/balance`, sent from this device as a chat would be. Only for DeepSeek's
/// own address: a key for another address (a relay the user set) is not DeepSeek's to judge.
/// Plain Foundation, so `scripts/test-swift-units.sh` checks it.
enum DeepSeekKeyBalance {
    enum Result: String {
        /// DeepSeek answers with it.
        case funded
        /// A valid key whose account has no balance left.
        case empty
        /// DeepSeek does not know the key.
        case invalid
        /// No answer that says (offline, slow, an answer of another shape): nothing is said.
        case unknown
    }

    static let endpoint = URL(string: "https://api.deepseek.com/user/balance")!
    /// Where a DeepSeek platform account is topped up.
    static let topUp = URL(string: "https://platform.deepseek.com/top_up")!

    /// Whether requests to `baseURL` go to DeepSeek itself. Nil or empty: the route's own default,
    /// which is DeepSeek's.
    static func official(_ baseURL: String?) -> Bool {
        guard let text = baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return true }
        return URL(string: text)?.host?.lowercased() == "api.deepseek.com"
    }

    /// What DeepSeek's answer says: 401 is a key it does not know; 200 says whether the balance
    /// is enough (`is_available`). Anything else says nothing.
    static func read(status: Int, body: Data) -> Result {
        if status == 401 { return .invalid }
        guard status == 200,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let available = object["is_available"] as? Bool else { return .unknown }
        return available ? .funded : .empty
    }

    static func check(_ key: String) async -> Result {
        #if DEBUG
        // `-dshKeyBalance empty` (or `invalid`, `funded`): DeepSeek's answer without such a key at hand.
        if let forced = UserDefaults.standard.string(forKey: "dshKeyBalance").flatMap(Result.init(rawValue:)) { return forced }
        #endif
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return .unknown }
        return read(status: http.statusCode, body: data)
    }
}
