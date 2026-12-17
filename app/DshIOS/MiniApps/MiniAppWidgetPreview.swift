import SwiftUI

/// A Mini App's widgets drawn inside the app, by the same code the home screen's are: for the person,
/// before they place one (添加到主屏幕), and for the agent that wrote it, at
/// `fishapp://<id>/__fishapp/widgets` in its browser.
@MainActor
enum MiniAppWidgetPreview {
    /// How large each size is on a phone in the middle of the range.
    static func size(_ name: String) -> CGSize {
        switch name {
        case "medium": CGSize(width: 338, height: 158)
        case "large": CGSize(width: 338, height: 354)
        case "extraLarge": CGSize(width: 338, height: 550)
        default: CGSize(width: 158, height: 158)
        }
    }

    /// On the smallest one, where what fits elsewhere may not (widget-api.json's `smallest`).
    private static func smallest(_ name: String) -> CGSize {
        let margins = 2 * MiniAppWidgetPictureView.margin
        return switch name {
        case "medium": CGSize(width: 273 + margins, height: 109 + margins)
        case "large": CGSize(width: 273 + margins, height: 273 + margins)
        case "extraLarge": CGSize(width: 273 + margins, height: 468 + margins)
        default: CGSize(width: 109 + margins, height: 109 + margins)
        }
    }

    static let cornerRadius: CGFloat = 24

    /// - Parameter working: the agent's working copy, on a copy of the user's data; else the published
    ///   one on the data itself. Either way what the script writes while it is drawn is the user's to see.
    static func draw(_ app: MiniApp, _ widget: MiniAppWidgetSpec, size: String, on box: CGSize? = nil, working: Bool, atMost: Int = 1, log: @escaping (String, String) -> Void = { _, _ in }) async -> MiniAppWidgetDrawing {
        let code = await Task.detached(priority: .userInitiated) { () -> String? in
            if working { return MiniAppWidgetBundler.bundle(app.folder, entry: widget.file) }
            return MiniAppPublisher.served(app.folder).flatMap { try? String(contentsOf: $0.appending(path: MiniAppWidgetBundler.file(widget)), encoding: .utf8) }
        }.value
        guard let code else { return MiniAppWidgetDrawing(error: "not published yet") }
        let info = MiniAppWidgetInfo(app: app.id, key: widget.key, name: widget.name, appName: app.name, icon: app.icon, color: app.color,
                                     api: widget.api, sdk: app.sdk, tooNew: false, sizes: widget.sizes, refresh: widget.refresh, code: "")
        guard info.api <= MiniAppWidgetRuntime.api else { return MiniAppWidgetDrawing(error: "\"api\": \(info.api) is newer than this Fish Pocket") }
        var state = MiniAppWidgetState()
        return await MiniAppWidgetDrawing.make(info, code: code, boot: MiniAppSDK.boot(for: nil, context: .widget),
                                               storage: working ? MiniAppData.preview(app.id) : MiniAppData.of(app.id), size: size,
                                               area: MiniAppWidgetPictureView.area(box ?? Self.size(size)), atMost: atMost, state: &state, pictures: app.folder, log: log)
    }

    /// The page the agent looks at: every widget at every size it declares, light and dark, with what
    /// is wrong. A picture of each rather than the views: the browser shows a web page.
    static func page(_ app: MiniApp) async -> String {
        MiniAppData.refreshPreview(app.id)
        var body = ""
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        for widget in app.widgets {
            body += "<h2>\(escaped(widget.name)) · \(escaped(widget.key)) · \(escaped(widget.file))</h2>"
            var problems: [String] = []
            func add(_ problem: String) { if !problems.contains(problem) { problems.append(problem) } }
            for size in widget.sizes {
                let drawing = await draw(app, widget, size: size, working: true, atMost: 2)
                if let error = drawing.error { add("\(size): \(error)") }
                for problem in drawing.problems { add("\(size): \(problem)") }
                guard let picture = drawing.frames.first?.picture else { continue }
                let box = Self.size(size)
                for (short, points) in picture.short(of: MiniAppWidgetPictureView.area(box)).sorted(by: { $0.key.path < $1.key.path }) { add("\(size): \(picture.words(short, points))") }
                let least = smallest(size)
                let room = MiniAppWidgetPictureView.area(least)
                if let tight = await draw(app, widget, size: size, on: least, working: true).frames.first?.picture {
                    for (short, points) in tight.short(of: room).sorted(by: { $0.key.path < $1.key.path }) { add("\(size) on the smallest phone (\(Int(room.width)) × \(Int(room.height))): \(tight.words(short, points))") }
                }
                body += "<h3>\(size)</h3><div class=\"row\">"
                for scheme in [ColorScheme.light, .dark] {
                    if let png = png(picture, size: box, scheme: scheme) {
                        body += "<img alt=\"\(size), \(scheme == .dark ? "dark" : "light")\" width=\"\(Int(box.width))\" height=\"\(Int(box.height))\" src=\"data:image/png;base64,\(png)\">"
                    }
                }
                body += "</div>"
            }
            body += problems.isEmpty ? "<p>Nothing wrong found.</p>" : "<ul>" + problems.map { "<li>\(escaped($0))</li>" }.joined() + "</ul>"
        }
        if app.widgets.isEmpty { body = "<p>app.json declares no widget the app can read (\"widgets\"). Run mini-app check \(app.id).</p>" }
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:0;padding:16px;font:14px -apple-system,system-ui,sans-serif;background:#8e9aaf;color:#111}
        h2{font-size:14px;margin:20px 0 4px}h3{font-size:12px;margin:12px 0 6px;font-weight:500}.row{display:flex;flex-wrap:wrap;gap:12px}
        img{display:block;max-width:100%;height:auto}ul{background:#fff;border-radius:10px;padding:10px 10px 10px 28px}</style>
        </head><body>\(body)<p>Drawn by the app, with a copy of the user's data, at the sizes of a common phone. Buttons do nothing here.</p></body></html>
        """
    }

    /// The picture on its background, as on the home screen.
    static func card(_ picture: MiniAppWidgetPicture, size: CGSize) -> some View {
        MiniAppWidgetPictureView(picture: picture, size: size)
            .frame(width: size.width, height: size.height)
            .background { picture.background }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private static func png(_ picture: MiniAppWidgetPicture, size: CGSize, scheme: ColorScheme) -> String? {
        let renderer = ImageRenderer(content: card(picture, size: size).environment(\.colorScheme, scheme))
        renderer.scale = 2
        return renderer.uiImage?.pngData()?.base64EncodedString()
    }
}

/// 添加到主屏幕, for an app with widgets: each as it would look now, with the user's own data.
struct MiniAppWidgetShowcase: View {
    let app: MiniApp
    @State private var pictures: [String: MiniAppWidgetPicture] = [:]

    private static let scale: CGFloat = 0.75

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(app.widgets, id: \.key) { widget in
                    let size = MiniAppWidgetPreview.size(shown(widget))
                    VStack(spacing: 6) {
                        Group {
                            if let picture = pictures[widget.key] {
                                MiniAppWidgetPreview.card(picture, size: size)
                            } else {
                                RoundedRectangle(cornerRadius: MiniAppWidgetPreview.cornerRadius, style: .continuous).fill(Palette.field).frame(width: size.width, height: size.height)
                            }
                        }
                        // White on white, most of them.
                        .overlay { RoundedRectangle(cornerRadius: MiniAppWidgetPreview.cornerRadius, style: .continuous).strokeBorder(Palette.stroke) }
                        .scaleEffect(Self.scale)
                        .frame(width: size.width * Self.scale, height: size.height * Self.scale)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(widget.name)
                        Text(verbatim: widget.name).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .defaultScrollAnchor(app.widgets.count == 1 ? .center : .leading)
        .task {
            for widget in app.widgets {
                pictures[widget.key] = await MiniAppWidgetPreview.draw(app, widget, size: shown(widget), working: false).frames.first?.picture
            }
        }
    }

    /// The widest of the two flat sizes, which show side by side.
    private func shown(_ widget: MiniAppWidgetSpec) -> String {
        widget.sizes.contains("medium") ? "medium" : widget.sizes.first ?? "small"
    }
}
