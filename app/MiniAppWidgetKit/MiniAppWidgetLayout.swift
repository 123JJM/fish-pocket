import SwiftUI

/// How an element takes room along one axis, inside a row or a column (docs/mini-app-widgets.md, 地方怎么分).
enum MiniAppWidgetShare {
    /// So many points, whatever there is.
    case fixed
    /// As much as its content needs, less when there is less.
    case fit
    /// What the others leave, shared equally.
    case fill
    /// What even those leave.
    case spacer
}

/// A row or a column. Not SwiftUI's own stacks: those cut a word short while a Spacer beside it
/// stands empty, and how they share room out is Apple's to change, when a widget made today has to
/// look the same on every later iOS.
struct MiniAppWidgetStack: Layout {
    let axis: Axis
    let spacing: CGFloat
    let alignment: Alignment
    /// A row whose children stand on one line of text.
    var baseline = false
    /// Told what does not fit; nil when nobody asks.
    var room: MiniAppWidgetRoom?
    /// Which element this is, for `room`.
    var path = ""

    struct Shares: LayoutValueKey {
        static let defaultValue = (horizontal: MiniAppWidgetShare.fit, vertical: MiniAppWidgetShare.fit)
    }

    struct Key: Hashable { let main: CGFloat?, cross: CGFloat? }

    struct Part {
        var size = CGSize.zero
        var proposal = ProposedViewSize.zero
    }

    typealias Cache = [Key: [Part]]

    func makeCache(subviews: Subviews) -> Cache { [:] }
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = [:] }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let offered = offer(proposal), parts = parts(subviews, offered, &cache)
        var along = used(parts)
        if let main = offered.main, subviews.contains(where: { [.fill, .spacer].contains(share($0, axis)) }) { along = max(along, main) }
        var across = line(parts, subviews).length
        if let cross = offered.cross, subviews.contains(where: { share($0, other) == .fill }) { across = max(across, cross) }
        return axis == .horizontal ? CGSize(width: along, height: across) : CGSize(width: across, height: along)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let offered = offer(proposal), parts = parts(subviews, offered, &cache)
        if let room {
            // Against what it was given: it is as large as what is in it, however little that was.
            let along = used(parts), broad = line(parts, subviews).length
            let given = offered.main ?? main(bounds.size), wide = offered.cross ?? cross(bounds.size)
            if along > given + 0.5 { room.add(path, axis, along - given) }
            if broad > wide + 0.5 { room.add(path, other, broad - wide) }
        }
        for (index, at) in places(parts, subviews, bounds.size).enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), anchor: .topLeading, proposal: parts[index].proposal)
        }
    }

    /// A row in a row on a line of text stands there by its own first text.
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGFloat? {
        guard guide == .firstTextBaseline else { return nil }
        let parts = parts(subviews, offer(proposal), &cache), places = places(parts, subviews, bounds.size)
        return subviews.indices.lazy.compactMap { index in
            subviews[index].dimensions(in: parts[index].proposal)[explicit: guide].map { places[index].y + $0 }
        }.first
    }

    private func places(_ parts: [Part], _ subviews: Subviews, _ size: CGSize) -> [CGPoint] {
        let line = line(parts, subviews), breadth = cross(size)
        var at = (main(size) - used(parts)) * mainFraction
        return parts.enumerated().map { index, part in
            let side = baseline
                ? (breadth - line.length) / 2 + line.ascent - ascent(subviews[index], part)
                : (breadth - cross(part.size)) * crossFraction
            defer { at += main(part.size) + spacing }
            return axis == .horizontal ? CGPoint(x: at, y: side) : CGPoint(x: side, y: at)
        }
    }

    /// What each child gets: first those with a size of their own, then the ones that fit their
    /// content, the shortest first so that only the long ones are cut; the rest goes to those that
    /// fill, in equal parts, and what they do not use to the spacers.
    private func parts(_ subviews: Subviews, _ offered: Key, _ cache: inout Cache) -> [Part] {
        if let known = cache[offered] { return known }
        var parts = [Part](repeating: Part(), count: subviews.count)
        var left = offered.main.map { max(0, $0 - spacing * CGFloat(max(0, subviews.count - 1))) }

        func measure(_ index: Int, _ length: CGFloat?) -> Part {
            let proposal = axis == .horizontal ? ProposedViewSize(width: length, height: offered.cross) : ProposedViewSize(width: offered.cross, height: length)
            return Part(size: subviews[index].sizeThatFits(proposal), proposal: proposal)
        }
        func take(_ index: Int, _ part: Part) {
            parts[index] = part
            left = left.map { max(0, $0 - main(part.size)) }
        }
        func those(_ share: MiniAppWidgetShare) -> [Int] { subviews.indices.filter { self.share(subviews[$0], axis) == share } }

        for index in those(.fixed) { take(index, measure(index, nil)) }

        let fitting = those(.fit).map { ($0, measure($0, nil)) }.enumerated().sorted { a, b in
            let (one, two) = (main(a.element.1.size), main(b.element.1.size))
            return one != two ? one < two : a.offset < b.offset
        }.map(\.element)
        for (turn, (index, natural)) in fitting.enumerated() {
            let share = left.map { $0 / CGFloat(fitting.count - turn) }
            if let share, main(natural.size) > share + 0.01 { take(index, measure(index, share)) } else { take(index, natural) }
        }

        var filling = those(.fill)
        while !filling.isEmpty {
            let share = left.map { $0 / CGFloat(filling.count) }
            let tried = filling.map { ($0, measure($0, share)) }
            // A ring is no wider than it is high: what it leaves goes to the others.
            let smaller = share == nil ? [] : tried.filter { main($0.1.size) < share! - 0.5 }
            for (index, part) in smaller.isEmpty ? tried : smaller { take(index, part) }
            let done = Set((smaller.isEmpty ? tried : smaller).map(\.0))
            filling.removeAll(where: done.contains)
        }

        let spacers = those(.spacer)
        for index in spacers {
            let length = (left ?? 0) / CGFloat(spacers.count)
            parts[index].size = axis == .horizontal ? CGSize(width: length, height: 0) : CGSize(width: 0, height: length)
        }
        cache[offered] = parts
        return parts
    }

    private var other: Axis { axis == .horizontal ? .vertical : .horizontal }
    private func main(_ size: CGSize) -> CGFloat { axis == .horizontal ? size.width : size.height }
    private func cross(_ size: CGSize) -> CGFloat { axis == .horizontal ? size.height : size.width }
    private func used(_ parts: [Part]) -> CGFloat { parts.reduce(0) { $0 + main($1.size) } + spacing * CGFloat(max(0, parts.count - 1)) }

    private func share(_ subview: LayoutSubview, _ axis: Axis) -> MiniAppWidgetShare {
        axis == .horizontal ? subview[Shares.self].horizontal : subview[Shares.self].vertical
    }

    private func offer(_ proposal: ProposedViewSize) -> Key {
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }, height = proposal.height.flatMap { $0.isFinite ? max(0, $0) : nil }
        return axis == .horizontal ? Key(main: width, cross: height) : Key(main: height, cross: width)
    }

    /// How broad the children are together, and for a row on a line of text, how far that is down.
    private func line(_ parts: [Part], _ subviews: Subviews) -> (length: CGFloat, ascent: CGFloat) {
        guard baseline else { return (parts.map { cross($0.size) }.max() ?? 0, 0) }
        let above = parts.indices.map { ascent(subviews[$0], parts[$0]) }.max() ?? 0
        let below = parts.indices.map { cross(parts[$0].size) - ascent(subviews[$0], parts[$0]) }.max() ?? 0
        return (above + below, above)
    }

    private func ascent(_ subview: LayoutSubview, _ part: Part) -> CGFloat {
        share(subview, axis) == .spacer ? 0 : subview.dimensions(in: part.proposal)[VerticalAlignment.firstTextBaseline]
    }

    private var mainFraction: CGFloat { axis == .horizontal ? alignment.across : alignment.down }
    private var crossFraction: CGFloat { axis == .horizontal ? alignment.down : alignment.across }
}

private extension Alignment {
    /// How much of the room left over is before the content.
    var across: CGFloat { horizontal == .leading ? 0 : horizontal == .trailing ? 1 : 0.5 }
    var down: CGFloat { vertical == .top ? 0 : vertical == .bottom ? 1 : 0.5 }
}

/// An element's box: its size, and where its content sits in it, within its padding. SwiftUI's own
/// frame, when what is in it is larger than it, lays that out again in the room it took.
struct MiniAppWidgetFrame: Layout {
    enum Length { case fit, fill, points(CGFloat) }

    let width: Length
    let height: Length
    let horizontal: CGFloat
    let vertical: CGFloat
    let alignment: Alignment

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let content = subviews[0].sizeThatFits(inner(proposal))
        func length(_ length: Length, _ offered: CGFloat?, _ content: CGFloat) -> CGFloat {
            switch length {
            case .points(let points): points
            case .fill: offered.flatMap { $0.isFinite ? $0 : nil } ?? content
            case .fit: content
            }
        }
        return CGSize(width: length(width, proposal.width, content.width + 2 * horizontal), height: length(height, proposal.height, content.height + 2 * vertical))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let proposal = inner(proposal), place = place(subviews[0].sizeThatFits(proposal), in: bounds.size)
        subviews[0].place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), anchor: .topLeading, proposal: proposal)
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
        let content = subviews[0].dimensions(in: inner(proposal))
        return content[explicit: guide].map { place(CGSize(width: content.width, height: content.height), in: bounds.size).y + $0 }
    }

    private func inner(_ proposal: ProposedViewSize) -> ProposedViewSize {
        func length(_ length: Length, _ offered: CGFloat?, _ padding: CGFloat) -> CGFloat? {
            if case .points(let points) = length { return max(0, points - 2 * padding) }
            return offered.map { max(0, $0 - 2 * padding) }
        }
        return ProposedViewSize(width: length(width, proposal.width, horizontal), height: length(height, proposal.height, vertical))
    }

    private func place(_ content: CGSize, in size: CGSize) -> CGPoint {
        CGPoint(x: horizontal + (size.width - 2 * horizontal - content.width) * alignment.across,
                y: vertical + (size.height - 2 * vertical - content.height) * alignment.down)
    }
}

/// Finds what has too little room, by laying a widget out once without showing it: to grow its
/// letters no further than they fit, and to tell the agent that wrote it.
final class MiniAppWidgetRoom: @unchecked Sendable {
    struct Short: Hashable {
        let path: String
        /// What is too long; nil: the text is cut short.
        let axis: Axis?
    }

    /// By how many points.
    private(set) var found: [Short: CGFloat] = [:]

    func add(_ path: String, _ axis: Axis?, _ points: CGFloat) {
        let short = Short(path: path, axis: axis)
        found[short] = max(found[short] ?? 0, points)
    }

    /// Text or a symbol with a second one beside it that is not shown: the same with all the lines
    /// it wants, in its smallest letters. When that one is higher than the room, the first is cut.
    struct Leaf: Layout {
        let room: MiniAppWidgetRoom
        let path: String

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews[0].sizeThatFits(proposal) }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, proposal: proposal)
            subviews[1].place(at: bounds.origin, proposal: .zero)
            let width = max(bounds.width, proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 0)
            let height = max(bounds.height, proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? 0)
            let whole = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
            if whole.height > max(bounds.height, 0) + 1 || whole.width > width + 1 || whole.height > height + 1 { room.add(path, nil, whole.height - bounds.height) }
        }

        func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
            subviews[0].dimensions(in: proposal)[explicit: guide]
        }
    }
}
