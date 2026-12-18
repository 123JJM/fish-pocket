import SwiftUI

/// A Mini App's widgets at work under the reply that links to it: what the home screen would show, on
/// the same data, its buttons included, so what was asked for can be tried before it is placed there.
struct MiniAppWidgetInChat: View {
    let widgets: [MiniAppWidgetInfo]
    let addToHomeScreen: () -> Void
    @State private var key: String?
    @State private var size: String?

    private var widget: MiniAppWidgetInfo { widgets.first { $0.key == key } ?? widgets[0] }

    /// The ones it was made for. The home screen offers the others too, drawn with one of these
    /// (`MiniAppWidgetInfo.layout`), but they are nothing to show off.
    private var sizes: [String] {
        if #available(iOS 27.0, *) { return widget.sizes }
        let placeable = widget.sizes.filter { $0 != "extraLarge" }
        return placeable.isEmpty ? widget.sizes : placeable
    }

    /// The one picked, else the size that fills the chat's width without taking its height.
    private var shown: String {
        if let size, sizes.contains(size) { return size }
        return sizes.contains("medium") ? "medium" : sizes.first ?? "small"
    }

    var body: some View {
        VStack(spacing: 10) {
            if widgets.count > 1 {
                choices(widgets.map { ($0.key, $0.name) }, picked: widget.key) { key = $0 }
            }
            MiniAppWidgetAtWork(live: MiniAppWidgetLive.of(widget, size: shown))
                .id("\(widget.id) \(shown)")
            HStack(spacing: 8) {
                if sizes.count > 1 {
                    choices(sizes.map { ($0, Self.name($0)) }, picked: shown) { size = $0 }
                } else {
                    Spacer(minLength: 0)
                }
                Button {
                    Haptics.tap()
                    addToHomeScreen()
                } label: {
                    Text("添加到主屏幕")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background { Capsule().strokeBorder(Palette.stroke) }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
    }

    private func choices(_ all: [(id: String, name: String)], picked: String, _ pick: @escaping (String) -> Void) -> some View {
        MiniAppWidgetChoices(all: all, picked: picked, pick: pick)
    }

    private static func name(_ size: String) -> String {
        switch size {
        case "small": String(localized: "小号")
        case "medium": String(localized: "中号")
        case "large": String(localized: "大号")
        default: String(localized: "超大号")
        }
    }
}

private struct MiniAppWidgetAtWork: View {
    let live: MiniAppWidgetLive

    /// Where a tap leads on the home screen, without leaving the app for it.
    private func open(_ link: DshLink) {
        switch link {
        case .app(let id, let place, let widget): MiniAppPresenter.open(id, at: place, widget: widget)
        case .webPage(let url): MiniAppPresenter.openWebPage(url)
        default: LinkInbox.shared.request = LinkRequest(link: link)
        }
    }

    var body: some View {
        let size = MiniAppWidgetPreview.size(live.size)
        // Never larger than on the home screen, smaller where the chat is narrower than that.
        MiniAppWidgetFitted(size: size) {
            if let picture = live.picture {
                MiniAppWidgetPreview.card(picture, size: size)
                    // One without anything to tap opens its page, as on the home screen. Beside a button it
                    // does not: 打开 is right below, and on iOS 17 the button's tap would open it too.
                    .modifier(Opens(link: picture.taps ? nil : DshLink(url: picture.home), open: open))
                    .environment(\.openURL, OpenURLAction { url in
                        guard let link = DshLink(url: url) else { return .systemAction }
                        open(link)
                        return .handled
                    })
            } else {
                RoundedRectangle(cornerRadius: MiniAppWidgetPreview.cornerRadius, style: .continuous)
                    .fill(MiniAppWidgetColor.paper)
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        if live.failed {
                            Button { open(.app(live.widget.app, widget: live.widget.key)) } label: {
                                VStack(spacing: 6) {
                                    Text(verbatim: live.widget.icon).font(.title2)
                                    Text("画不出来，点开看看原因").font(.footnote).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            ProgressView()
                        }
                    }
            }
        }
        .task(id: live.widget) { await live.watch() }
    }

    private struct Opens: ViewModifier {
        let link: DshLink?
        let open: (DshLink) -> Void
        func body(content: Content) -> some View {
            if let link { content.onTapGesture { open(link) }.accessibilityAddTraits(.isButton) } else { content }
        }
    }
}

/// Gives a widget of `size` the width there is, and only as much height as it then takes.
private struct MiniAppWidgetFitted<Content: View>: View {
    let size: CGSize
    @ViewBuilder let content: Content
    @State private var width: CGFloat?

    private var scale: CGFloat { min(1, (width ?? size.width) / size.width) }

    var body: some View {
        Color.clear
            .frame(height: size.height * scale)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay {
                // A widget without a background of its own has nearly the card's.
                content
                    .overlay { RoundedRectangle(cornerRadius: MiniAppWidgetPreview.cornerRadius, style: .continuous).strokeBorder(Palette.stroke) }
                    .scaleEffect(scale)
                    .frame(width: size.width * scale, height: size.height * scale)
            }
    }
}

/// One widget at one size, drawn for as long as a chat shows it. Every card of the same app shares
/// it: a long conversation may link to an app ten times, and its script still runs once.
@MainActor @Observable
final class MiniAppWidgetLive {
    let widget: MiniAppWidgetInfo
    let size: String
    private(set) var picture: MiniAppWidgetPicture?
    private(set) var failed = false
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private static var all: [String: MiniAppWidgetLive] = [:]

    private init(widget: MiniAppWidgetInfo, size: String) {
        self.widget = widget
        self.size = size
    }

    /// The one there is, unless the widget has changed since (its script, its name, its sizes).
    static func of(_ widget: MiniAppWidgetInfo, size: String) -> MiniAppWidgetLive {
        let name = "\(widget.id) \(size)"
        if let one = all[name], one.widget == widget { return one }
        let one = MiniAppWidgetLive(widget: widget, size: size)
        // Until the new script has drawn, what the old one showed stays.
        one.picture = all[name]?.picture
        all[name] = one
        return one
    }

    /// The app's data changed: by a tap here or on the home screen, its page, or the agent.
    static func redraw(_ app: String) {
        for one in all.values where one.widget.app == app && one.viewers > 0 { one.start() }
    }

    /// Keeps it drawn until the view that asks goes.
    func watch() async {
        viewers += 1
        if viewers == 1 { start() }
        defer {
            viewers -= 1
            if viewers == 0 {
                work?.cancel()
                work = nil
            }
        }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    private func start() {
        work?.cancel()
        work = Task { [weak self] in
            while !Task.isCancelled, let until = await self?.draw() {
                try? await Task.sleep(for: .seconds(max(1, until.timeIntervalSinceNow)))
            }
        }
    }

    /// As the widget extension draws it (`MiniAppWidgetProvider`), except that its log and its last
    /// state stay the extension's to write. Shows each moment as it comes; the answer is when to draw
    /// again, nil when time alone changes nothing.
    private func draw() async -> Date? {
        let widget = widget, size = size, index = MiniAppWidgetSync.shared.index
        var state = MiniAppWidgetState.read(widget)
        guard !widget.tooNew, !state.halted,
              let code = MiniAppWidgetFiles.code.flatMap({ try? String(contentsOf: $0.appending(path: widget.code + ".js"), encoding: .utf8) }) else {
            failed = true
            return nil
        }
        let drawing = await MiniAppWidgetDrawing.make(widget, code: code, boot: index.boot, storage: MiniAppWidgetSharedData(app: widget.app, quiet: true), size: widget.layout(for: size) ?? size,
                                                      area: MiniAppWidgetPictureView.area(MiniAppWidgetPreview.size(size)), atMost: MiniAppWidgetLimits.momentsAtOnce,
                                                      state: &state, pictures: MiniAppWidgetFiles.pictures(widget.app), log: { _, _ in })
        guard !Task.isCancelled else { return nil }
        failed = drawing.frames.isEmpty
        if failed { picture = nil }
        for frame in drawing.frames {
            if frame.date > .now {
                try? await Task.sleep(for: .seconds(frame.date.timeIntervalSinceNow))
                guard !Task.isCancelled else { return nil }
            }
            picture = frame.picture
        }
        return drawing.until
    }
}

/// A row of names to pick one of, sliding sideways where the chat is too narrow for all of them:
/// four sizes with long names are wider than a small phone or a half-open Duo leaves them. Then its
/// trailing edge fades, so that the ones past it are seen to be there.
private struct MiniAppWidgetChoices: View {
    let all: [(id: String, name: String)]
    let picked: String
    let pick: (String) -> Void
    /// Where the names end, as the row is scrolled, and how wide the row is.
    @State private var end: CGFloat = 0
    @State private var width: CGFloat = 0

    private var more: Bool { end > width + 1 }

    var body: some View {
        ScrollViewReader { row in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(all, id: \.id) { choice in
                        let on = choice.id == picked
                        Button {
                            Haptics.tap()
                            pick(choice.id)
                        } label: {
                            Text(verbatim: choice.name)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(on ? Palette.onInk : Palette.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(on ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(.clear), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).maxX } action: { end = $0 }
            }
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    if more {
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 28)
                    }
                }
            }
            // The one picked in sight, as the chat shows it, after another is picked, and when the row
            // gets narrower than it was (a Duo half-opened under it).
            .onAppear { row.scrollTo(picked) }
            .onChange(of: picked) { withAnimation(.snappy) { row.scrollTo(picked) } }
            .onChange(of: width) { row.scrollTo(picked) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private static let space = "MiniAppWidgetChoices"
}
