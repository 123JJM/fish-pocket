import SwiftUI

/// The same invitation, pushed from the account or presented over the drawer.
/// The rules and amounts are the service's: the page shows what GET /v1/invites returns.
struct FishPocketInvitePage: View {
    private enum Detail: Identifiable {
        case rules, redeem
        var id: Self { self }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var detail: Detail?
    @State private var copied = false
    @State private var loading = true
    @State private var entry = ""

    private var account: FishPocketAccount { app.fishPocket }

    var body: some View {
        Group {
            if let invites = account.invites {
                invitation(invites)
            } else if account.invitesOff {
                ContentUnavailableView("邀请活动暂未开放。", systemImage: "gift")
            } else if loading {
                ProgressView()
            } else {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("重试") { Task { await load() } }
                        .buttonStyle(.capsule(height: 44, fill: false))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
        .navigationTitle("邀请好友")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .dismisses(when: !account.signedIn)
    }

    private func load() async {
        loading = true
        await account.loadInvites()
        loading = false
    }

    private func invitation(_ invites: FishPocketInvites) -> some View {
        // With little height left, let the whole page scroll, including the actions.
        let scrollActions = typeSize.isAccessibilitySize || heightClass == .compact
        return GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 28) {
                    ticket(invites)
                    if invites.invited < invites.limit {
                        VStack(spacing: 10) {
                            Text("好友填码立得 \(invites.entryReward.formatted()) 积分")
                                .font(.title2.bold())
                                .foregroundStyle(Palette.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text("好友首次购买积分包或订阅后，\n你得 \(invites.inviterReward.formatted()) 积分，好友再得 \(invites.purchaseBonus.formatted()) 积分。")
                                .font(.subheadline)
                                .lineSpacing(3)
                        }
                    }
                    progress(invites)
                    if scrollActions { actions(invites) }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: 440)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
            .refreshable { await account.loadInvites() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !scrollActions {
                actions(invites)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Palette.background)
            }
        }
        .sheet(item: $detail) { page in
            SheetStack {
                switch page {
                case .rules: rules(invites)
                case .redeem: InviteRedemption(invites: invites, entry: $entry)
                }
            }
            .inkTint()
            .sheetNotices()
            .presentationDetents([.medium, .large])
        }
        .onChange(of: account.inviteDraft, initial: true) { _, draft in
            guard let draft, entry.isEmpty, case .open = invites.redeem, account.canEnterInviteCode else { return }
            entry = draft
            account.inviteDraft = nil
            detail = .redeem
        }
    }

    /// The mascot peeks over the whole tappable code. Keep the code centred even after copying.
    private func ticket(_ invites: FishPocketInvites) -> some View {
        VStack(spacing: -8) {
            ZStack {
                Image(AppStoreApp.isGlobal ? "ShareMascotGlobal" : "ShareMascot")
                    .resizable()
                    .scaledToFit()
                Image(systemName: "sparkle").font(.title2).offset(x: -98, y: -14)
                Image(systemName: "sparkle").font(.caption2).offset(x: -80, y: -38)
                Image(systemName: "sparkle").font(.body).offset(x: 93, y: 10)
            }
            .foregroundStyle(Palette.ink)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: 154)
            .accessibilityHidden(true)
            if invites.invited < invites.limit {
                Button {
                    UIPasteboard.general.string = invites.code
                    Haptics.tap()
                    copied = true
                } label: {
                    Text(verbatim: invites.code)
                        .font(.system(.title, design: .monospaced, weight: .bold))
                        .tracking(5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 48)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .overlay(alignment: .trailing) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.body.weight(.medium))
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 48)
                                .padding(.trailing, 6)
                        }
                        .foregroundStyle(Palette.ink)
                        .background(Palette.field, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "已复制" : "复制邀请码")
                .accessibilityValue(Text(verbatim: invites.code).speechSpellsOutCharacters())
                .task(id: copied) {
                    guard copied else { return }
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    copied = false
                }
            } else {
                Text("这个邀请码的邀请人数已满。")
                    .font(.headline)
                    .padding(.top, 24)
            }
        }
    }

    private func progress(_ invites: FishPocketInvites) -> some View {
        Button { detail = .rules } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Text("已邀请 \(invites.invited) / \(invites.limit) 人")
                    .monospacedDigit()
                if !typeSize.isAccessibilitySize {
                    Circle().frame(width: 3, height: 3).accessibilityHidden(true)
                }
                Text("规则").underline()
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func actions(_ invites: FishPocketInvites) -> some View {
        VStack(spacing: 12) {
            redeemStatus(invites)
            if invites.invited < invites.limit { shareButton(invites) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
    }

    @ViewBuilder
    private func redeemStatus(_ invites: FishPocketInvites) -> some View {
        switch invites.redeem {
        case .open:
            if account.canEnterInviteCode {
                Button { detail = .redeem } label: {
                    HStack(spacing: 4) {
                        Text("填写好友的邀请码，得 \(invites.entryReward.formatted()) 积分")
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("这个版本不能填写邀请码，App Store 版可以。")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondary)
            }
        case .used:
            VStack(spacing: 4) {
                Label("你已经填过好友的邀请码", systemImage: "checkmark.circle")
                if invites.bonusWaiting {
                    Text("第一次买积分后，你还能再得到 \(invites.purchaseBonus.formatted()) 积分。")
                }
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondary)
        case .closed: EmptyView()
        }
    }

    private func shareButton(_ invites: FishPocketInvites) -> some View {
        // This edition's App Store page, not a page of ours: the friend types the code in after signing up.
        ShareButton({ [String(localized: "我在用 Fish Pocket，在 iPhone 上就能和 DeepSeek 对话，还能让它帮我干活。下载后登录 Fish Pocket 账号，在「邀请好友」里填我的邀请码 \(invites.code)，立刻得到 \(invites.entryReward.formatted()) 积分，第一次买积分时再得 \(invites.purchaseBonus.formatted()) 积分。\n\(AppStoreApp.page.absoluteString)")] }) {
            Label("分享邀请", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.capsule())
    }

    private func rules(_ invites: FishPocketInvites) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if invites.invited > 0 {
                    VStack(spacing: 12) {
                        LabeledContent("已邀请") { Text("\(invites.invited) / \(invites.limit) 人") }
                        LabeledContent("奖励已到账") { Text("\(invites.unlocked) 人") }
                        if invites.waiting > 0 {
                            LabeledContent("等好友买积分") { Text("\(invites.waiting) 人") }
                        }
                    }
                    .monospacedDigit()
                    Divider()
                }
                Text("• 好友填了你的邀请码，立刻得到 \(invites.entryReward.formatted()) 积分。")
                Text("• 好友填码之后第一次买积分（积分包或订阅都算），你得到 \(invites.inviterReward.formatted()) 积分，好友再得到 \(invites.purchaseBonus.formatted()) 积分。")
                Text("• 每个邀请码最多邀请 \(invites.limit) 人，满了就不能再用。")
                Text("• 每个账号只能填一次邀请码，只有新注册的账号能在期限内填写；不能和对方互相填写。")
                Text("• 奖励的积分到账后 \(invites.rewardDays) 天内有效，对话时先扣它。")
            }
            .font(.subheadline)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: 520, alignment: .leading)
            .padding(24)
        }
        .navigationTitle("规则")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Keep the keyboard and the deadline together, away from the share button.
private struct InviteRedemption: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let invites: FishPocketInvites
    @Binding var entry: String
    @State private var redeeming = false
    @State private var failure: String?
    @FocusState private var entryFocused: Bool

    private var normalized: String { FishPocketInvites.normalize(entry) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("填写好友的邀请码，得 \(invites.entryReward.formatted()) 积分")
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                HStack(spacing: 10) {
                    TextField("邀请码", text: $entry)
                        .font(.system(.title3, design: .monospaced).weight(.semibold))
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($entryFocused)
                        .onSubmit { Task { await redeem() } }
                        .onChange(of: entry) { failure = nil }
                    Button { Task { await redeem() } } label: {
                        if redeeming { ProgressView().tint(Palette.onInk) } else { Text("领取") }
                    }
                    .buttonStyle(.capsule(height: 40, fill: false))
                    .disabled(normalized.count != 6 || redeeming)
                    .opacity(normalized.count == 6 ? 1 : 0.35)
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .frame(minHeight: 56)
                .cardSurface()
                Group {
                    if let failure {
                        Text(failure).foregroundStyle(Palette.removed)
                    } else if case .open(let deadline?) = invites.redeem {
                        Text("新注册的账号要在 \(deadline.formatted(date: .abbreviated, time: .shortened)) 前填写，每个账号只能填一次。")
                            .foregroundStyle(Palette.secondary)
                    } else {
                        Text("每个账号只能填一次。").foregroundStyle(Palette.secondary)
                    }
                }
                .font(.footnote)
            }
            .frame(maxWidth: 440)
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("邀请码")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { entryFocused = true }
    }

    private func redeem() async {
        guard normalized.count == 6, !redeeming else { return }
        redeeming = true
        failure = nil
        defer { redeeming = false }
        do {
            try await app.fishPocket.redeemInvite(normalized)
            entry = ""
            entryFocused = false
            dismiss()
        } catch {
            entryFocused = false
            failure = error.localizedDescription
            Haptics.error()
        }
    }
}

/// The way into 邀请好友 on the Fish Pocket account page.
struct FishPocketInviteRow: View {
    let invites: FishPocketInvites
    /// Codes can be entered in this version (`FishPocketAccount.canEnterInviteCode`).
    let entersCode: Bool

    var body: some View {
        NavigationLink {
            FishPocketInvitePage()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "gift")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("邀请好友").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                    Group {
                        if case .open = invites.redeem, entersCode {
                            Text("填写好友的邀请码立得 \(invites.entryReward.formatted()) 积分；你邀请的好友第一次买积分时，你得 \(invites.inviterReward.formatted()) 积分。")
                        } else if invites.bonusWaiting {
                            Text("第一次买积分后，你还能再得 \(invites.purchaseBonus.formatted()) 积分；邀请好友也能得积分。")
                        } else {
                            Text("好友填你的邀请码立得 \(invites.entryReward.formatted()) 积分；好友第一次买积分时，你得 \(invites.inviterReward.formatted()) 积分。")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.faint)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
    }
}
