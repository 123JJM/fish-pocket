import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// What a widget's script drew (SDK/widget-runtime-1.js), as SwiftUI: elements and props with their
/// defaults filled in, each drawn by a fixed piece of code here. What an element looks like is part of
/// what widgets rely on (docs/mini-app-widgets.md): the code may change, the picture may not.
struct MiniAppWidgetPicture {
    /// As the runtime wrote it, `{tree, problems}`: sixty of them wait in memory to be drawn, one after
    /// another, and opened up each takes twenty times the room.
    let drawn: String
    var tree: JSON { ((try? JSON.parse(Data(drawn.utf8))) ?? .null)["tree"] }
    /// The Mini App, and the widget's id, for its links and buttons.
    let app: String
    let widget: String
    let images: [String: UIImage]
    /// From when to when it shows.
    let from: Date
    var until: Date

    /// Whether it has a ticking text (`Timer`). Read from the text as the runtime wrote it, with
    /// `JSON.stringify`: no need to take it apart.
    var ticks: Bool { drawn.contains(#""e":"Timer""#) }

    /// Whether anything in it can be tapped by itself.
    var taps: Bool {
        func taps(_ node: JSON) -> Bool { ["Button", "Link"].contains(node["e"].string) || node["c"].array.contains(where: taps) }
        return taps(tree)
    }

    /// The widget's own background: the outermost element's, apart from the rest since a tinted or
    /// clear home screen, StandBy and CarPlay take it away. On the usual one, for a colour that lets it through.
    var background: some View {
        var outer = tree
        while ["Button", "Link"].contains(outer["e"].string), let inner = outer["c"].array.first { outer = inner }
        return Rectangle().fill(MiniAppWidgetColor.paper)
            .overlay { if let color = MiniAppWidgetColor(outer["p"]["background"]) { Rectangle().fill(color) } }
    }

    /// Where a tap that hits no button or link goes: the app's page. With all of the widget in one link,
    /// its margins go there too.
    var home: URL {
        let outer = tree
        return (outer["e"].string == "Link" ? outer["p"]["to"].string.flatMap(destination) : nil) ?? DshLink.app(app).url
    }

    /// `#/path`: the app's page at that place. A web page goes through the app too: the system hands
    /// every link of a widget to the app it belongs to.
    func destination(_ to: String) -> URL? {
        if to.hasPrefix("#") { return DshLink.app(app, at: to).url }
        return URL(string: to).map { DshLink.webPage($0).url }
    }

    /// What has too little room in `area` with letters that large.
    @MainActor
    func short(of area: CGSize, _ letters: DynamicTypeSize = .large) -> [MiniAppWidgetRoom.Short: CGFloat] {
        let room = MiniAppWidgetRoom(), tree = tree
        let renderer = ImageRenderer(content: MiniAppWidgetNode(node: tree, picture: self, root: true, room: room)
            .frame(width: area.width, height: area.height).environment(\.dynamicTypeSize, letters))
        renderer.scale = 1
        renderer.render { _, _ in }
        return room.found
    }

    /// The size its letters are drawn in, for someone who has set `wanted`: the largest at which
    /// nothing is cut that is not cut at the usual size too. Never under the usual size, nor over
    /// xxxLarge, where the system's own widgets stop too.
    @MainActor
    func letters(_ wanted: DynamicTypeSize, in area: CGSize) -> DynamicTypeSize {
        guard wanted > .large else { return .large }
        let usual = Set(short(of: area).keys)
        return [.xxxLarge, .xxLarge, .xLarge].first { $0 <= wanted && usual.isSuperset(of: short(of: area, $0).keys) } ?? .large
    }

    /// The element at a path `short` gave, in words: for the agent.
    func words(_ short: MiniAppWidgetRoom.Short, _ points: CGFloat) -> String {
        var node = tree
        for index in short.path.split(separator: ".").compactMap({ Int($0) }) where index < node["c"].array.count { node = node["c"].array[index] }
        let name = node["e"].string ?? "?"
        guard let axis = short.axis else {
            return name == "Text" ? "<Text> \"\(node["t"].string?.prefix(30) ?? "")\" is cut short: fine for a long name, not for a word of yours"
                : "<\(name)\(node["p"]["name"].string.map { " name=\"\($0)\"" } ?? "")> has too little room"
        }
        return "what is in <\(name)> is \(Int(points.rounded(.up))) pt too \(axis == .horizontal ? "wide" : "high"): part of it is squeezed, or outside. Take something out, or make it smaller"
    }
}

/// A colour with its light and dark values, as the runtime gives every one.
struct MiniAppWidgetColor: ShapeStyle {
    let light: Color
    let dark: Color

    /// What a widget is on when it says nothing.
    static let paper = MiniAppWidgetColor(light: "#FFFFFF", dark: "#1C1C1E")

    init?(_ json: JSON) {
        guard let light = json["light"].string, let dark = json["dark"].string else { return nil }
        self.init(light: light, dark: dark)
    }

    init(light: String, dark: String) {
        self.light = Self.color(light)
        self.dark = Self.color(dark)
    }

    func resolve(in environment: EnvironmentValues) -> Color { environment.colorScheme == .dark ? dark : light }

    private static func color(_ hex: String) -> Color {
        let digits = hex.dropFirst()
        guard let value = UInt64(digits, radix: 16) else { return .clear }
        let rgba = digits.count == 8 ? value : value << 8 | 0xFF
        return Color(.sRGB, red: Double(rgba >> 24 & 0xFF) / 255, green: Double(rgba >> 16 & 0xFF) / 255,
                     blue: Double(rgba >> 8 & 0xFF) / 255, opacity: Double(rgba & 0xFF) / 255)
    }
}

/// The whole widget: the picture within the margins the home screen leaves, on its background.
struct MiniAppWidgetPictureView: View {
    let picture: MiniAppWidgetPicture
    /// The widget's, margins included.
    let size: CGSize
    @Environment(\.dynamicTypeSize) private var wanted

    /// The same at every place a widget is shown, so that the size a script is told is the size it gets.
    static let margin: CGFloat = 16

    /// What a script has to fill, of a widget `size` large.
    static func area(_ size: CGSize) -> CGSize {
        CGSize(width: max(0, size.width - 2 * margin), height: max(0, size.height - 2 * margin))
    }

    var body: some View {
        MiniAppWidgetNode(node: picture.tree, picture: picture, root: true)
            .environment(\.dynamicTypeSize, picture.letters(wanted, in: Self.area(size)))
            .padding(Self.margin)
    }
}

/// One element and what is in it.
private struct MiniAppWidgetNode: View {
    let node: JSON
    let picture: MiniAppWidgetPicture
    /// The outermost: it has all of the widget.
    var root = false
    /// The stack it is in: which way a Divider runs, and whether a Spacer does anything.
    var within: Axis?
    var room: MiniAppWidgetRoom?
    var path = ""

    private var props: JSON { node["p"] }

    var body: some View {
        switch node["e"].string {
        case "VStack":
            stack(.vertical).modifier(box)
        case "HStack":
            stack(.horizontal).modifier(box)
        case "ZStack":
            ZStack(alignment: place) { children(nil) }.modifier(box)
        case "Spacer":
            Color.clear.frame(width: 0, height: 0)
        case "Divider":
            Rectangle().fill(MiniAppWidgetColor(light: "#3C3C434A", dark: "#54545899"))
                .frame(width: within == .horizontal ? 0.5 : nil, height: within == .horizontal ? nil : 0.5)
        case "Text":
            leaf { Text(verbatim: node["t"].string ?? "") }.modifier(MiniAppWidgetEmoji(text: node["t"].string ?? "")).modifier(box)
        case "Timer":
            leaf { timer }.modifier(box)
        case "Icon":
            leaf { Image(systemName: props["name"].string ?? "") }.modifier(box)
        case "Image":
            MiniAppWidgetImage(image: props["src"].string.flatMap { picture.images[$0] }, fill: props["contentMode"].string != "fit").modifier(box)
        case "Rectangle":
            Rectangle().fill(color("color")).modifier(box)
        case "Circle":
            circle
        case "ProgressView":
            MiniAppWidgetProgress(fraction: fraction, ring: props["style"].string == "circular", line: number("lineWidth", 6),
                                  color: color("color"), track: color("trackColor"), width: root ? nil : props["width"].double.map { CGFloat($0) })
                .opacity(number("opacity", 1))
        case "LineChart":
            MiniAppWidgetLine(values: props["values"].array.map(\.double), low: props["min"].double, high: props["max"].double,
                              width: number("lineWidth", 2), color: color("color"), area: MiniAppWidgetColor(props["fillColor"])).modifier(box)
        case "Button":
            // Its box can be tapped all over, where nothing is drawn too.
            Button(intent: action) { inner.contentShape(Rectangle()) }.buttonStyle(.plain)
        case "Link":
            if let url = props["to"].string.flatMap(picture.destination) { Link(destination: url) { inner.contentShape(Rectangle()) } } else { inner }
        default:
            EmptyView()
        }
    }

    private var circle: some View {
        Circle().fill(color("color"))
            .overlay { if let border = box.border { Circle().strokeBorder(border.color, lineWidth: border.width) } }
            .modifier(MiniAppWidgetBox(props, alignment: .center, root: root, borderless: true))
    }

    private var timer: MiniAppWidgetTimer {
        MiniAppWidgetTimer(date: Date(timeIntervalSince1970: (props["date"].double ?? 0) / 1000), down: props["countsDown"].bool ?? true,
                           from: picture.from, until: picture.until, alignment: place.horizontal)
    }

    private var action: MiniAppWidgetAction {
        MiniAppWidgetAction(widget: picture.widget, action: props["action"].string ?? "", args: props["args"].string ?? "{}")
    }

    private func stack(_ axis: Axis) -> some View {
        MiniAppWidgetStack(axis: axis, spacing: number("spacing", 8), alignment: place, baseline: props["alignment"].string == "firstTextBaseline",
                           room: room, path: path) { children(axis) }
    }

    private func children(_ axis: Axis?) -> some View {
        ForEach(Array(node["c"].array.enumerated()), id: \.offset) { index, child in
            MiniAppWidgetNode(node: child, picture: picture, within: axis, room: room, path: "\(path)\(index).")
                .layoutValue(key: MiniAppWidgetStack.Shares.self, value: (Self.share(child, .horizontal, within: axis), Self.share(child, .vertical, within: axis)))
        }
    }

    /// What a button or a link looks like: the one element in it.
    @ViewBuilder
    private var inner: some View {
        if let child = node["c"].array.first { MiniAppWidgetNode(node: child, picture: picture, root: root, within: within, room: room, path: "\(path)0.") }
    }

    @ViewBuilder
    private func leaf(@ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        if let room {
            MiniAppWidgetRoom.Leaf(room: room, path: path) {
                content.modifier(type)
                content.modifier(type.whole)
            }
        } else {
            content.modifier(type)
        }
    }

    /// How an element takes room along `axis` in the stack it is `within`.
    private static func share(_ node: JSON, _ axis: Axis, within: Axis?) -> MiniAppWidgetShare {
        let props = node["p"], name = node["e"].string ?? ""
        switch name {
        case "Spacer":
            return within == axis ? .spacer : .fixed
        case "Divider":
            return (within == .horizontal ? Axis.horizontal : .vertical) == axis ? .fixed : .fill
        case "Button", "Link":
            return node["c"].array.first.map { share($0, axis, within: within) } ?? .fixed
        case "ProgressView":
            if axis == .vertical, props["style"].string != "circular" { return .fixed }
            return props["width"].double == nil ? .fill : .fixed
        default:
            let length = props[axis == .horizontal ? "width" : "height"]
            if length.double != nil { return .fixed }
            if length.string == "fill" { return .fill }
            // A stack around something that fills, fills.
            let own: Axis? = name == "HStack" ? .horizontal : name == "VStack" ? .vertical : nil
            return node["c"].array.contains { [.fill, .spacer].contains(share($0, axis, within: own)) } ? .fill : .fit
        }
    }

    private var place: Alignment {
        switch props["alignment"].string {
        case "topLeading": .topLeading
        case "top": .top
        case "topTrailing": .topTrailing
        case "leading": .leading
        case "trailing": .trailing
        case "bottomLeading": .bottomLeading
        case "bottom": .bottom
        case "bottomTrailing": .bottomTrailing
        default: .center
        }
    }

    private var box: MiniAppWidgetBox {
        MiniAppWidgetBox(props, alignment: place, root: root)
    }

    private var type: MiniAppWidgetType {
        MiniAppWidgetType(style: props["font"].string, points: props["font"].double, weight: props["weight"].string, color: color("color"),
                          lines: props["lineLimit"].int ?? 1, scale: number("minimumScaleFactor", 1), alignment: place.horizontal)
    }

    private var fraction: Double {
        let total = props["total"].double ?? 1
        return total > 0 ? min(max((props["value"].double ?? 0) / total, 0), 1) : 0
    }

    private func number(_ name: String, _ fallback: Double) -> Double { props[name].double ?? fallback }
    private func color(_ name: String) -> MiniAppWidgetColor { MiniAppWidgetColor(props[name]) ?? MiniAppWidgetColor(light: "#000000", dark: "#FFFFFF") }
}

/// Letters: size, weight, colour and how they give way. A style's size is a number of our own that
/// grows with the phone's text size, so that a new iOS does not move what people have laid out.
private struct MiniAppWidgetType: ViewModifier {
    let points: Double
    let weight: Font.Weight
    let color: MiniAppWidgetColor
    var lines: Int?
    var scale: Double
    /// Drawn this much smaller than asked.
    var shrunk = 1.0
    let alignment: TextAlignment
    @ScaledMetric private var size: Double

    /// The same, with all the lines it wants, in the smallest letters it may have.
    var whole: MiniAppWidgetType {
        var whole = self
        whole.lines = nil
        whole.shrunk = scale
        whole.scale = 1
        return whole
    }

    init(style: String?, points: Double?, weight: String?, color: MiniAppWidgetColor, lines: Int, scale: Double, alignment: HorizontalAlignment) {
        let (named, relative) = Self.styles[style ?? ""] ?? (17, .body)
        self.points = points ?? 0
        _size = ScaledMetric(wrappedValue: named, relativeTo: relative)
        self.weight = switch weight {
        case "medium": .medium
        case "semibold": .semibold
        case "bold": .bold
        default: .regular
        }
        self.color = color
        self.lines = lines
        self.scale = scale
        self.alignment = switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        default: .center
        }
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: (points > 0 ? points : size) * shrunk, weight: weight))
            .foregroundStyle(color)
            .lineLimit(lines)
            .minimumScaleFactor(scale)
            .multilineTextAlignment(alignment)
    }

    private static let styles: [String: (Double, Font.TextStyle)] = [
        "largeTitle": (34, .largeTitle), "title": (28, .title), "title2": (22, .title2), "title3": (20, .title3), "headline": (17, .headline),
        "body": (17, .body), "callout": (16, .callout), "subheadline": (15, .subheadline), "footnote": (13, .footnote), "caption": (12, .caption), "caption2": (11, .caption2),
    ]
}

/// Emoji on a tinted or clear home screen, which keeps only how opaque things are: letters of one
/// colour stay letters, but a bowl of salad becomes a white disc. Drawn as a picture there, it keeps
/// its light and dark. The text stays underneath for its size and its baseline.
private struct MiniAppWidgetEmoji: ViewModifier {
    let text: String
    @Environment(\.widgetRenderingMode) private var mode

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), mode != .fullColor, let image = Self.image(text) {
            content.opacity(0).overlay { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.desaturated).scaledToFit() }
        } else {
            content
        }
    }

    /// nil when there is anything but emoji in it.
    private static func image(_ text: String) -> UIImage? {
        guard (1...8).contains(text.count), text.allSatisfy({ character in
            let scalars = character.unicodeScalars
            return scalars.first?.properties.isEmojiPresentation == true || scalars.contains { $0.value == 0xFE0F }
        }) else { return nil }
        let string = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 48)])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: string.size(), format: format).image { _ in string.draw(at: .zero) }
    }
}

/// What every element with a box shares, always in this order whatever order the props were written
/// in: padding, size, background, corner radius, border, opacity.
private struct MiniAppWidgetBox: ViewModifier {
    let horizontal: CGFloat
    let vertical: CGFloat
    let width: MiniAppWidgetFrame.Length
    let height: MiniAppWidgetFrame.Length
    let alignment: Alignment
    let background: MiniAppWidgetColor?
    let radius: CGFloat
    let border: (color: MiniAppWidgetColor, width: CGFloat)?
    let opacity: Double
    @Environment(\.widgetRenderingMode) private var mode

    /// `root`: it fills the widget, and its background is the widget's, drawn behind everything.
    init(_ props: JSON, alignment: Alignment, root: Bool = false, borderless: Bool = false) {
        horizontal = props["padding"].double ?? props["padding"]["horizontal"].double ?? 0
        vertical = props["padding"].double ?? props["padding"]["vertical"].double ?? 0
        func length(_ json: JSON) -> MiniAppWidgetFrame.Length { root || json.string == "fill" ? .fill : json.double.map { .points($0) } ?? .fit }
        width = length(props["width"])
        height = length(props["height"])
        self.alignment = alignment
        background = root ? nil : MiniAppWidgetColor(props["background"])
        radius = props["cornerRadius"].double ?? 0
        border = borderless ? nil : MiniAppWidgetColor(props["border"]["color"]).map { ($0, props["border"]["width"].double ?? 1) }
        opacity = props["opacity"].double ?? 1
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        MiniAppWidgetFrame(width: width, height: height, horizontal: horizontal, vertical: vertical, alignment: alignment) { content }
            .background { fill }
            .modifier(Cut(shape: radius > 0 ? shape : nil))
            .overlay { if let border { shape.strokeBorder(border.color, lineWidth: border.width) } }
            .opacity(opacity)
    }

    /// A tinted or clear home screen keeps only how opaque things are: a solid box would swallow the
    /// words on it, so there it is a wash, with a darker box still the darker one.
    @ViewBuilder
    private var fill: some View {
        if let background {
            if mode == .fullColor { Rectangle().fill(background) } else { Rectangle().fill(background).opacity(0.3) }
        }
    }

    private struct Cut: ViewModifier {
        let shape: RoundedRectangle?
        func body(content: Content) -> some View {
            if let shape { content.clipShape(shape) } else { content }
        }
    }
}

/// Whether a picture's ticking texts tick. On the home screen the system draws them, and nothing
/// sets this. In the app a ticking text lays itself out again on the main thread every second for as
/// long as its view exists, seen or not: a conversation sets this to false for a widget that is off
/// screen or being scrolled, and the text stands still at the time it had.
private struct MiniAppWidgetTicksKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var miniAppWidgetTicks: Bool {
        get { self[MiniAppWidgetTicksKey.self] }
        set { self[MiniAppWidgetTicksKey.self] = newValue }
    }
}

/// Counts by itself: `4:59`, `1:04:59`, hours without end. The system gives a ticking text all the
/// width there is, so it is drawn over the widest it gets while this picture shows.
private struct MiniAppWidgetTimer: View {
    let date: Date
    let down: Bool
    let from: Date
    let until: Date
    let alignment: HorizontalAlignment
    @Environment(\.miniAppWidgetTicks) private var ticks

    var body: some View {
        Text(verbatim: widest).monospacedDigit().hidden()
            .overlay(alignment: Alignment(horizontal: alignment, vertical: .center)) {
                // Paused, it shows the same digits in the same place, as of now.
                Text(timerInterval: range, pauseTime: ticks ? nil : .now, countsDown: down).monospacedDigit()
            }
    }

    private var range: ClosedRange<Date> {
        down ? min(from, date)...date : date...date.addingTimeInterval(366 * 86400)
    }

    private var widest: String {
        let seconds = Int(max(0, down ? date.timeIntervalSince(from) : until.timeIntervalSince(date)))
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        // All its digits are as wide as one another.
        return String((hours > 0 ? "\(hours):00:00" : "\(minutes):00").map { $0.isNumber ? "0" : $0 })
    }
}

private struct MiniAppWidgetImage: View {
    /// nil: it could not be had; its place stays, grey.
    let image: UIImage?
    let fill: Bool

    var body: some View {
        if let image {
            Color.clear
                .overlay { picture(image).aspectRatio(contentMode: fill ? .fill : .fit) }
                .clipped()
        } else {
            Rectangle().fill(MiniAppWidgetColor(light: "#7676801F", dark: "#7676803D"))
        }
    }

    /// On a tinted home screen in shades of one colour, where it would be one white patch.
    @ViewBuilder
    private func picture(_ image: UIImage) -> some View {
        if #available(iOS 18.0, *) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.desaturated)
        } else {
            Image(uiImage: image).resizable()
        }
    }
}

private struct MiniAppWidgetProgress: View {
    let fraction: Double
    let ring: Bool
    let line: CGFloat
    let color: MiniAppWidgetColor
    let track: MiniAppWidgetColor
    /// nil: all there is.
    let width: CGFloat?

    var body: some View {
        if ring {
            ZStack {
                Circle().strokeBorder(track, lineWidth: line)
                // Rounded ends draw a dot for nothing at all.
                if fraction > 0 {
                    Circle().inset(by: line / 2).trim(from: 0, to: fraction).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(width: width, height: width)
            // Clockwise in every language: shapes are mirrored where one reads from the right.
            .environment(\.layoutDirection, .leftToRight)
        } else {
            Capsule().fill(track)
                .overlay(alignment: .leading) {
                    GeometryReader { space in
                        Capsule().fill(color).frame(width: fraction > 0 ? max(line, space.size.width * fraction) : 0)
                    }
                }
                .frame(width: width, height: line)
        }
    }
}

/// A line through values spaced evenly. Straight from one to the next: what it shows between two of
/// them is not made up.
private struct MiniAppWidgetLine: View {
    /// nil leaves a gap.
    let values: [Double?]
    let low: Double?
    let high: Double?
    let width: CGFloat
    let color: MiniAppWidgetColor
    let area: MiniAppWidgetColor?

    var body: some View {
        GeometryReader { space in
            let runs = runs(in: space.size)
            ZStack {
                if let area {
                    Path { path in
                        for run in runs where run.count > 1 {
                            path.addLines([CGPoint(x: run[0].x, y: space.size.height)] + run + [CGPoint(x: run[run.count - 1].x, y: space.size.height)])
                            path.closeSubpath()
                        }
                    }
                    .fill(area)
                }
                Path { path in for run in runs where run.count > 1 { path.addLines(run) } }
                    .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                // One value with nothing beside it.
                Path { path in
                    for run in runs where run.count == 1 { path.addEllipse(in: CGRect(x: run[0].x - width, y: run[0].y - width, width: width * 2, height: width * 2)) }
                }
                .fill(color)
            }
        }
        // Time runs to the right in every language: shapes are mirrored where one reads from the right.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The points between the gaps, all of the line inside the box.
    private func runs(in size: CGSize) -> [[CGPoint]] {
        let known = values.compactMap { $0 }
        guard let least = known.min(), let most = known.max() else { return [] }
        var bottom = low ?? least, top = high ?? most
        if bottom > top { (bottom, top) = (least, most) }
        let inset = width, across = max(0, size.width - 2 * inset), down = max(0, size.height - 2 * inset)
        var runs: [[CGPoint]] = [[]]
        for (index, value) in values.enumerated() {
            guard let value else {
                if runs.last?.isEmpty == false { runs.append([]) }
                continue
            }
            let x = values.count > 1 ? CGFloat(index) / CGFloat(values.count - 1) : 0.5
            let y = top > bottom ? (min(max(value, bottom), top) - bottom) / (top - bottom) : 0.5
            runs[runs.count - 1].append(CGPoint(x: inset + x * across, y: size.height - inset - y * down))
        }
        return runs.filter { !$0.isEmpty }
    }
}
