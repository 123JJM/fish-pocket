import SwiftUI

/// Right after a DeepSeek API key is saved (首次使用's 添加 DeepSeek API Key, 模型设置's DeepSeek
/// API Key, the 模型 page's DeepSeek route): DeepSeek is asked whether it answers with the key
/// (`DeepSeekKeyBalance`). A key it will not answer with is said so at once, before the first message
/// fails: no balance, with the ways on (top up at DeepSeek, or Fish Pocket credits where they can be
/// bought, `offeredOnQuota`); or a key DeepSeek does not know. The key is saved either way.
@MainActor
enum KeyBalanceNotice {
    /// Where the key was saved, as the statistics name it.
    enum Place: String { case onboarding, settings, provider }

    enum Outcome: Equatable {
        /// Nothing to say: the key answers, it is not for DeepSeek's address, or no answer came.
        case fine
        /// No balance; what the user took on the card (nil: swiped it away, or 以后再说).
        case empty(Choice?)
        /// DeepSeek does not know the key; the card has been shown.
        case invalid
    }

    enum Choice: String { case topUp = "topup", fishPocket = "fishpocket" }

    /// `showInvalid`: false where the page says it itself (首次使用 keeps its sheet open to paste again).
    static func check(_ key: String, baseURL: String?, from place: Place, app: AppModel, showInvalid: Bool = true) async -> Outcome {
        guard DeepSeekKeyBalance.official(baseURL) else { return .fine }
        let result = await DeepSeekKeyBalance.check(key)
        Telemetry.record("key.balance", ["result": .string(result.rawValue), "from": .string(place.rawValue)])
        switch result {
        case .funded, .unknown:
            return .fine
        case .invalid:
            if showInvalid { await sayInvalid() }
            return .invalid
        case .empty:
            let choice = await askEmpty(offer: app.fishPocket.offeredOnQuota)
            Telemetry.record("key.balance.choice", ["choice": .string(choice?.rawValue ?? "later"), "from": .string(place.rawValue)])
            return .empty(choice)
        }
    }

    /// What a choice opens, once the card (and the page it came over, if it closes) is out of the way.
    static func follow(_ choice: Choice, app: AppModel) {
        switch choice {
        case .topUp: InAppSafari.open(DeepSeekKeyBalance.topUp)
        case .fishPocket: app.requestCredentials(.fishPocket)
        }
    }

    private static func askEmpty(offer: Bool) async -> Choice? {
        var points: [NoticeCard.Point] = [
            .init(symbol: "creditcard", text: String(localized: "DeepSeek 开放平台的账号要先充值，这个 Key 才能用来对话。现在发消息，会提示额度已用尽。")),
        ]
        if offer {
            points.append(.init(symbol: "sparkles", text: String(localized: "也可以用 Fish Pocket 积分：在 App 里直接购买，按用量扣费。")))
            let index = await NoticeCard.choose(title: String(localized: "这个 Key 里还没有余额"), points: points, actions: [
                .init(label: String(localized: "去 DeepSeek 充值"), kind: .secondary),
                .init(label: String(localized: "用 Fish Pocket 积分"), kind: .primary),
                .init(label: String(localized: "以后再说"), kind: .plain),
            ])
            return index == 0 ? .topUp : index == 1 ? .fishPocket : nil
        }
        let index = await NoticeCard.choose(title: String(localized: "这个 Key 里还没有余额"), points: points, actions: [
            .init(label: String(localized: "以后再说"), kind: .secondary),
            .init(label: String(localized: "去 DeepSeek 充值"), kind: .primary),
        ])
        return index == 1 ? .topUp : nil
    }

    private static func sayInvalid() async {
        _ = await NoticeCard.choose(title: String(localized: "DeepSeek 不认这个 Key"), points: [
            .init(symbol: "key", text: invalidText),
        ], actions: [.init(label: String(localized: "知道了"), kind: .primary)])
    }

    static var invalidText: String {
        String(localized: "可能没有复制完整，或者这个 Key 已经删掉了。可以到 DeepSeek 开放平台重新复制一个。")
    }

    /// The same as one line under a field.
    static var invalidLine: String {
        String(localized: "DeepSeek 不认这个 Key。可能没有复制完整，或者这个 Key 已经删掉了。")
    }
}
