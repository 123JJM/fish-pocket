// Draws the sample widgets with the app's own code: scripts/draw-widgets.sh.
import SwiftUI
import UIKit

struct Sample: Decodable {
    let app: String, key: String, name: String, sdk: String?, sizes: [String], code: String, folder: String
    /// `fishpocket.storage`, each value as JSON.
    let data: [String: String]
}

final class Memory: MiniAppWidgetStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String]
    init(_ values: [String: String]) { self.values = values }
    func read(_ key: String) throws -> String? { lock.withLock { values[key] } }
    func write(_ key: String, json: String) throws { lock.withLock { values[key] = json } }
    func remove(_ key: String) throws { lock.withLock { values[key] = nil } }
    func keys() -> [String] { lock.withLock { values.keys.sorted() } }
}

/// A widget on a phone 393 points wide, on the smallest screen (an 11-inch iPad) and on the largest (an open iPhone Duo).
let phones: [(name: String, sizes: [String: CGSize])] = [
    ("", ["small": CGSize(width: 158, height: 158), "medium": CGSize(width: 338, height: 158), "large": CGSize(width: 338, height: 354), "extraLarge": CGSize(width: 338, height: 550)]),
    ("-smallest", ["small": CGSize(width: 136, height: 136), "medium": CGSize(width: 300, height: 136), "large": CGSize(width: 300, height: 300), "extraLarge": CGSize(width: 300, height: 464)]),
    ("-largest", ["small": CGSize(width: 190, height: 190), "medium": CGSize(width: 412, height: 190), "large": CGSize(width: 412, height: 426), "extraLarge": CGSize(width: 412, height: 662)]),
]

struct Card: View {
    let picture: MiniAppWidgetPicture
    let size: CGSize

    var body: some View {
        MiniAppWidgetPictureView(picture: picture, size: size).frame(width: size.width, height: size.height)
            .background { picture.background }.clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

@main
struct Main {
    @MainActor
    static func main() async throws {
        let arguments = CommandLine.arguments, out = URL(filePath: arguments[2])
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: URL(filePath: arguments[1])))
        let boot = try String(contentsOf: URL(filePath: arguments[3]), encoding: .utf8)
        // What the samples' data is written for (engine/test/widget-api.test.mjs).
        let now = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current, year: 2026, month: 12, day: 18, hour: 10, minute: 20).date!
        for sample in samples {
            for size in sample.sizes {
                for phone in phones {
                    let info = MiniAppWidgetInfo(app: sample.app, key: sample.key, name: sample.name, appName: sample.app, icon: "", color: "", api: 1,
                                                 sdk: sample.sdk, tooNew: false, sizes: sample.sizes, refresh: nil, code: "")
                    var state = MiniAppWidgetState(), box = phone.sizes[size]!
                    let drawing = await MiniAppWidgetDrawing.make(info, code: sample.code, boot: boot, storage: Memory(sample.data), size: size,
                                                                  area: MiniAppWidgetPictureView.area(box), now: now, atMost: 61, state: &state,
                                                                  pictures: URL(filePath: sample.folder)) { print("  \(sample.app) \(size)\(phone.name) \($0): \($1)") }
                    guard let picture = drawing.frames.first?.picture else { print("FAILED \(sample.app) \(size)\(phone.name): \(drawing.error ?? "nothing drawn")"); continue }
                    let area = MiniAppWidgetPictureView.area(box), largest = picture.letters(.xxxLarge, in: area)
                    let short = Set(drawing.frames.flatMap { frame in frame.picture.short(of: area).map { frame.picture.words($0.key, $0.value) } })
                    for words in short.sorted() { print("  \(sample.app) \(size)\(phone.name): \(words)") }
                    print("\(sample.app) \(size)\(phone.name): \(drawing.frames.count) moments, letters up to \(largest)")
                    let looks = HStack(spacing: 12) {
                        Card(picture: picture, size: box)
                        Card(picture: picture, size: box).environment(\.colorScheme, .dark)
                        Card(picture: picture, size: box).environment(\.dynamicTypeSize, .accessibility2)
                    }
                    let renderer = ImageRenderer(content: looks.padding(12).background(Color(white: 0.55)))
                    renderer.scale = 2
                    try renderer.uiImage?.pngData()?.write(to: out.appending(path: "\(sample.app)-\(sample.key)-\(size)\(phone.name).png"))
                    box = .zero
                }
            }
        }
    }
}
