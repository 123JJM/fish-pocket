import SwiftUI

/// A turn that ran out of balance. It is said here in the conversation, never as a popup: someone
/// on their own key did not come to buy anything. Where Fish Pocket credits can be bought (the App
/// Store build, `FishPocketAccount.offeredOnQuota`), the card offers them; a route with a top-up
/// page of its own (the DeepSeek account) links that. With neither, it stays the line it was.
struct QuotaNotice: View {
    let id: String
    let text: String
    let model: SessionModel
    @Environment(AppModel.self) private var app
    /// The route the turn ran on, kept from first sight: switching to Fish Pocket here must not
    /// turn this card into Fish Pocket's own before the message goes out again.
    @State private var route: String?
    @State private var switching = false

    /// A later turn has moved on: this one is only a record, and only the last can be sent again.
    private var isLast: Bool { model.items.last?.id == id && !model.running }

    private var resendText: String? {
        guard isLast else { return nil }
        for item in model.items.reversed() {
            if case .user(_, let text, _, _) = item, !text.isEmpty { return text }
        }
        return nil
    }

    private var current: String? { model.modelCatalog?.selection(model)?.provider }
    private var offer: Bool { app.fishPocket.offeredOnQuota }
    /// The Bot whose chat this is: moving to Fish Pocket moves the Bot, not this one session.
    private var bot: BotInfo? { app.botTeam.bots.first { $0.sessionId == model.sessionId } }
    private var place: String { bot == nil ? "session" : "bot" }

    var body: some View {
        content
            .task(id: current) { if route == nil { route = current } }
            // Counted once per card, while it still asks for something.
            .task(id: isLast ? route : nil) {
                guard isLast, let route else { return }
                FishPocketSwitch.shown(model.sessionId + "/" + id, route: route, place: place, card: carded(route))
            }
    }

    @ViewBuilder
    private var content: some View {
        let route = route ?? current
        if !isLast {
            line
        } else if route == FishPocketAPI.provider {
            if offer {
                ConversationCard("Fish Pocket 额度已用完", "购买额度后，把刚才的消息重新发送一次。", icon: "creditcard") {
                    Button("购买积分") {
                        Haptics.tap()
                        Telemetry.record("quota.fishpocket", ["step": .string("buy"), "place": .string(place)])
                        app.fishPocket.quotaPrompt = true
                    }
                        .buttonStyle(.capsule(.primary, height: 36))
                    resendButton
                }
            } else {
                line
            }
        } else if route == "deepseek-account", app.account.topUpURL != nil || offer {
            ConversationCard("DeepSeek 账号余额不足", offer
                ? "到 DeepSeek 充值后重新发送，或者改用 Fish Pocket 额度继续。"
                : "到 DeepSeek 充值后，把刚才的消息重新发送一次。", icon: "creditcard") {
                if let url = app.account.topUpURL {
                    Button("去 DeepSeek 充值") {
                        Telemetry.record("quota.topup", ["place": .string(place)])
                        InAppSafari.open(url) { Task { await app.account.refreshDetails() } }
                    }
                    .buttonStyle(.capsule(.primary, height: 36))
                }
                resendButton
            } below: {
                if offer { fishPocketButton(primary: false) }
            }
        } else if route != "deepseek-account", offer {
            ConversationCard("API 余额不足", "服务商提示额度已用完。到服务商那里充值后重新发送，或者改用 Fish Pocket 额度继续。", icon: "creditcard") {
                fishPocketButton(primary: true)
                resendButton
            }
        } else {
            line
        }
    }

    /// Whether `content` draws a card for `route`, not just the line.
    private func carded(_ route: String) -> Bool {
        switch route {
        case FishPocketAPI.provider: offer
        case "deepseek-account": app.account.topUpURL != nil || offer
        default: offer
        }
    }

    private var line: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(Palette.removed)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private var resendButton: some View {
        if let resendText {
            Button("重新发送") {
                Haptics.tap()
                Task { await model.send(text: resendText) }
            }
            .buttonStyle(.capsule(.outline, height: 36))
        }
    }

    /// With credits in hand it moves this conversation to Fish Pocket and sends again; before that it
    /// opens Fish Pocket, to sign in or to buy, and leaves the model as it is.
    @ViewBuilder
    private func fishPocketButton(primary: Bool) -> some View {
        let style: CapsuleButtonStyle = .capsule(primary ? .primary : .outline, height: 36)
        if app.fishPocket.signedIn, (app.fishPocket.balance ?? 0) > 0, resendText != nil {
            Button("改用 Fish Pocket 发送") { Task { await switchAndResend() } }
                .buttonStyle(style)
                .disabled(switching)
        } else {
            Button("用 Fish Pocket 继续") {
                Haptics.tap()
                FishPocketSwitch.open(place: place, app: app)
            }
            .buttonStyle(style)
        }
    }

    private func switchAndResend() async {
        guard let text = resendText, let catalog = model.modelCatalog else { return }
        Haptics.tap()
        switching = true
        defer { switching = false }
        if let bot {
            // The Bot's own model: DS Bot puts it on this session and every later part. This session
            // alone would go back to the Bot's model on its next part, and the engine would keep the
            // pick as the default of every new session.
            guard await FishPocketSwitch.move(bot, app: app) else { return }
        } else {
            func offered() -> ModelChoice? { catalog.catalog.first { $0.id == FishPocketAPI.provider }?.models.first }
            // Signing in just now offers its models only once the catalog is read again.
            if offered() == nil { await catalog.loadCatalog(app: app, force: true) }
            guard let choice = offered() else {
                model.toast(String(localized: "没能切换到 Fish Pocket，请稍后再试。"))
                return
            }
            do {
                try await model.applyModel(provider: choice.provider, model: choice.model, effort: nil)
            } catch {
                model.toast(String(localized: "没能切换到 Fish Pocket，请稍后再试。"))
                return
            }
        }
        Telemetry.record("quota.switch", ["place": .string(place)])
        await model.send(text: text)
    }
}

/// Moving to Fish Pocket credits once a turn ran out of balance: a conversation's card
/// (`QuotaNotice`) and a group member's line (`RoomQuotaAction`).
@MainActor
enum FishPocketSwitch {
    /// A Bot moves as a whole: its own model, which DS Bot puts on every part of its chat and on its
    /// seat in each group. False when it could not (the reason already said).
    static func move(_ bot: BotInfo, app: AppModel) async -> Bool {
        let catalog = ModelCatalog.shared
        func offered() -> ModelChoice? { catalog.groups.first { $0.id == FishPocketAPI.provider }?.models.first }
        // Signing in just now offers its models only once the catalog is read again.
        if offered() == nil { await catalog.load(app: app, force: true) }
        guard let choice = offered() else {
            app.showToast(String(localized: "没能切换到 Fish Pocket，请稍后再试。"), tone: .warning)
            return false
        }
        return await app.botTeam.update(bot, ["model": .string(choice.provider + "/" + choice.model), "effort": .null])
    }

    /// Before there are credits to move with: signing in, or buying.
    static func open(place: String, app: AppModel) {
        Telemetry.record("quota.fishpocket", ["step": .string(app.fishPocket.signedIn ? "buy" : "signin"), "place": .string(place)])
        if app.fishPocket.signedIn { app.fishPocket.quotaPrompt = true } else { app.requestCredentials(.fishPocket) }
    }

    /// The lines as the daily `config` names them; any other service only as `other`.
    static func routeName(_ provider: String?) -> String {
        switch provider {
        case nil: "none"
        case FishPocketAPI.provider, "deepseek-account", "deepseek-official": provider ?? "none"
        default: "other"
        }
    }

    /// The cards counted this run: a card drawn again (scrolled back, the page opened again) is the same one.
    private static var counted: Set<String> = []

    /// `card`: whether it offered a way on, or was only the line saying so.
    static func shown(_ key: String, route: String?, place: String, card: Bool) {
        guard counted.insert(key).inserted else { return }
        Telemetry.record("quota.shown", ["route": .string(routeName(route)), "place": .string(place), "card": .bool(card)])
    }
}

/// A turn on Fish Pocket credits the service held back until the account has a phone number bound:
/// the binding page, then the message again. Once a later turn has moved on, a line.
struct PhoneRequiredNotice: View {
    let id: String
    let model: SessionModel
    @Environment(AppModel.self) private var app

    private var isLast: Bool { model.items.last?.id == id && !model.running }

    private var resendText: String? {
        guard isLast else { return nil }
        for item in model.items.reversed() {
            if case .user(_, let text, _, _) = item, !text.isEmpty { return text }
        }
        return nil
    }

    /// Bound since the turn was held back: only the message is left to send again.
    private var bound: Bool {
        let account = app.fishPocket
        return account.signedIn && !account.phoneRequired && account.user?.phoneMasked != nil
    }

    var body: some View {
        if isLast, bound {
            ConversationCard("已绑定手机号", "把刚才的消息重新发送一次。", icon: "iphone") { resendButton(.primary) }
        } else if isLast, app.fishPocket.signedIn {
            ConversationCard("需要绑定手机号", "按照国家有关规定，使用生成式人工智能服务需要绑定手机号。绑好后把刚才的消息重新发送一次。", icon: "iphone") {
                Button("绑定手机号") { Haptics.tap(); app.fishPocket.phonePrompt = true }
                    .buttonStyle(.capsule(.primary, height: 36))
                resendButton(.outline)
            }
        } else {
            Label("需要绑定手机号", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(Palette.removed)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func resendButton(_ kind: CapsuleButtonStyle.Kind) -> some View {
        if let resendText {
            Button("重新发送") {
                Haptics.tap()
                Task { await model.send(text: resendText) }
            }
            .buttonStyle(.capsule(kind, height: 36))
        }
    }
}
