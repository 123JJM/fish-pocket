import SwiftUI
import UIKit

/// A card from the bottom over whatever is on screen: a title, a few points and its buttons, in the
/// look of `OwnServiceNotice`. What the mainland edition asks before going on: switching to a model
/// line that is not Fish Pocket and signing in to DeepSeek (`LineNotice`), signing in to Fish Pocket
/// first (`FishPocketGate`); and what a DeepSeek key just saved means (`KeyBalanceNotice`).
@MainActor
enum NoticeCard {
    struct Point {
        let symbol: String
        let text: String
    }

    /// One of the card's buttons. Capsules (`primary`, `secondary`) stand side by side in their
    /// order; a `plain` one is a line of text under them.
    struct Action {
        enum Kind { case primary, secondary, plain }
        let label: String
        let kind: Kind
    }

    /// The one on screen, which a second ask waits for instead of showing another.
    private static var showing: Task<Int?, Never>?

    /// True when the user takes the second button; false when they cancel or swipe it away. Returns
    /// once the card has gone, so what comes next can be presented from the same place.
    static func ask(title: String, points: [Point], cancel: String = String(localized: "取消"), confirm: String) async -> Bool {
        await choose(title: title, points: points, actions: [.init(label: cancel, kind: .secondary), .init(label: confirm, kind: .primary)]) == 1
    }

    /// The index of the button taken; nil when the card was swiped away. Returns once the card has gone.
    static func choose(title: String, points: [Point], actions: [Action]) async -> Int? {
        if let showing { _ = await showing.value }
        let task = Task { await present(title: title, points: points, actions: actions) }
        showing = task
        let answer = await task.value
        showing = nil
        return answer
    }

    private static func present(title: String, points: [Point], actions: [Action]) async -> Int? {
        guard let top = Wellbeing.topController() else { return nil }
        return await withCheckedContinuation { continuation in
            let fit = OwnServiceNotice.Fit()
            let box = ControllerBox()
            func give(_ value: Int?) {
                guard !box.decided else { return }
                box.decided = true
                continuation.resume(returning: value)
            }
            let sheet = NoticeCardSheet(title: title, points: points, actions: actions, fit: fit) { index in
                guard !box.decided, !box.dismissing else { return }
                // The answer once the card is down: a sheet presented in its place is not refused.
                guard let controller = box.controller, controller.presentingViewController != nil else { return give(index) }
                box.dismissing = true
                controller.dismiss(animated: true) { give(index) }
            } swiped: {
                guard !box.dismissing else { return }
                give(nil)
            }
            let controller = UIHostingController(rootView: sheet)
            box.controller = controller
            controller.view.backgroundColor = UIColor(Palette.background)
            controller.modalPresentationStyle = .formSheet
            if let presentation = controller.sheetPresentationController {
                presentation.detents = [.custom(identifier: .init("fit")) { context in min(fit.height, context.maximumDetentValue) }]
                presentation.preferredCornerRadius = 36
                presentation.prefersGrabberVisible = false
            }
            fit.changed = { [weak controller] in
                controller?.sheetPresentationController?.animateChanges {
                    controller?.sheetPresentationController?.invalidateDetents()
                }
            }
            top.present(controller, animated: true)
        }
    }

    private final class ControllerBox {
        weak var controller: UIViewController?
        /// Answered: later calls change nothing.
        var decided = false
        /// A button took the card down; its going is not a swipe.
        var dismissing = false
    }
}

private struct NoticeCardSheet: View {
    let title: String
    let points: [NoticeCard.Point]
    let actions: [NoticeCard.Action]
    let fit: OwnServiceNotice.Fit
    let finish: (Int) -> Void
    let swiped: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(points.indices, id: \.self) { index in point(points[index]) }
                }
                VStack(spacing: 14) {
                    EvenRow(spacing: 10) {
                        ForEach(actions.indices.filter { actions[$0].kind != .plain }, id: \.self) { index in
                            let action = actions[index]
                            Button {
                                if action.kind == .primary { Haptics.success() } else { Haptics.tap() }
                                finish(index)
                            } label: { Text(verbatim: action.label) }
                            .buttonStyle(.capsule(action.kind == .primary ? .primary : .secondary))
                        }
                    }
                    ForEach(actions.indices.filter { actions[$0].kind == .plain }, id: \.self) { index in
                        Button {
                            Haptics.tap()
                            finish(index)
                        } label: {
                            Text(verbatim: actions[index].label)
                                .font(.subheadline)
                                .foregroundStyle(Palette.secondary)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(EdgeInsets(top: 28, leading: 22, bottom: 22, trailing: 22))
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                guard abs(height - fit.height) > 0.5 else { return }
                fit.height = height
                fit.changed?()
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        // Swiped away: no button (a no-op once a button has answered).
        .onDisappear(perform: swiped)
    }

    private func point(_ point: NoticeCard.Point) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: point.symbol)
                .font(.title3)
                .foregroundStyle(Palette.ink)
                .frame(width: 28)
            Text(verbatim: point.text)
                .font(.subheadline)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Buttons of one width side by side while the widest label fits its share; otherwise one above
/// another at full width, the last on top (the card puts its primary button last). A label never
/// wraps inside a half-width capsule, in Chinese or in a longer language.
private struct EvenRow: Layout {
    var spacing: CGFloat

    private func share(_ width: CGFloat, _ count: Int) -> CGFloat {
        count == 0 ? width : (width - spacing * CGFloat(count - 1)) / CGFloat(count)
    }

    private func inRow(_ width: CGFloat, _ subviews: Subviews) -> Bool {
        let each = share(width, subviews.count)
        return subviews.allSatisfy { $0.sizeThatFits(.unspecified).width <= each }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
        if inRow(width, subviews) {
            let each = share(width, subviews.count)
            return CGSize(width: width, height: subviews.map { $0.sizeThatFits(.init(width: each, height: nil)).height }.max() ?? 0)
        }
        let heights = subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if inRow(bounds.width, subviews) {
            let each = share(bounds.width, subviews.count)
            var x = bounds.minX
            for subview in subviews {
                subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: each, height: bounds.height))
                x += each + spacing
            }
            return
        }
        var y = bounds.minY
        for subview in subviews.reversed() {
            let height = subview.sizeThatFits(.init(width: bounds.width, height: nil)).height
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: .init(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
