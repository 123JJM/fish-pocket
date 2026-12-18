import ImageIO
import SwiftUI
import UIKit

/// A widget drawn: what to show from each moment on, and what went wrong on the way.
struct MiniAppWidgetDrawing {
    struct Frame {
        let date: Date
        var picture: MiniAppWidgetPicture
    }

    /// The first is for now. Empty when there is nothing to show yet.
    var frames: [Frame] = []
    /// The last moment drawn for; nil: only now. It may look the same as the one before.
    var until: Date?
    /// Why the script failed, when it did. With frames: they show the data of the last time it worked.
    var error: String?
    var halted = false
    /// What the runtime left out or corrected, and where: for the agent, never on the home screen.
    var problems: [String] = []

    /// Draws `widget` from its script as it is now.
    /// - Parameters:
    ///   - atMost: how many moments, now included.
    ///   - state: what it had last; comes back as it is after this.
    static func make(_ widget: MiniAppWidgetInfo, code: String, boot: String, storage: MiniAppWidgetStorage, size: String, area: CGSize,
                     now: Date = .now, atMost: Int, state: inout MiniAppWidgetState, pictures: URL?,
                     log: @escaping (String, String) -> Void) async -> MiniAppWidgetDrawing {
        var drawing = MiniAppWidgetDrawing()
        guard widget.api <= MiniAppWidgetRuntime.api else { return drawing }
        func start() -> MiniAppWidgetRuntime { MiniAppWidgetRuntime(widget, code: code, boot: boot, storage: storage, log: log) }
        var runtime = start()
        func fail(_ error: Error) {
            let failure = error as? MiniAppWidgetFailure
            let message = failure?.message ?? error.localizedDescription
            log("error", message)
            drawing.error = drawing.error ?? message
            state.error = drawing.error
            if case .stuck? = failure {
                state.halted = true
                drawing.halted = true
            }
        }
        state.error = nil
        MiniAppWidgetMemory.note("before", log)
        do {
            state.data = try await runtime.load(now: now)
            state.loadedAt = now
        } catch {
            fail(error)
            // Its thread is still in the script: nothing more can be asked of it.
            guard !state.halted else { return drawing }
        }
        guard let data = state.data else { return drawing }
        MiniAppWidgetMemory.note("loaded", log)
        do {
            var moments = [now]
            if atMost > 1 {
                let later = try await runtime.moments(data: data, now: now, atMost: atMost - 1)
                moments += later.dates
                if let problem = later.problem { drawing.problems.append(problem) }
            }
            var images = MiniAppWidgetImages(folder: pictures, area: area)
            var written = 0
            for (index, moment) in moments.enumerated() {
                // What a script read and drew before stays in its engine's memory until the engine goes.
                if index == 0 ? runtime.read > MiniAppWidgetLimits.loadBytes / 8 : index % MiniAppWidgetLimits.momentsAtOnce == 0 { runtime = start() }
                // Fewer moments ahead rather than none at all: short of memory, the process is ended.
                if index > 0, written > MiniAppWidgetLimits.aheadBytes || MiniAppWidgetMemory.short {
                    runtime = start()
                    try? await Task.sleep(for: .milliseconds(400))
                    if written > MiniAppWidgetLimits.aheadBytes || MiniAppWidgetMemory.short { break }
                }
                let text = try await runtime.draw(data: data, size: size, width: area.width, height: area.height, now: moment)
                written += text.utf8.count
                if !drawing.frames.isEmpty { drawing.until = moment }
                if drawing.frames.last?.picture.drawn == text { continue }
                let drawn = try JSON.parse(Data(text.utf8))
                // No room for what a later moment shows: the app draws again when the ones before it are over.
                guard images.add(drawn["tree"]) || drawing.frames.isEmpty else { break }
                for problem in drawn["problems"].array.compactMap(\.string) + images.problems where !drawing.problems.contains(problem) { drawing.problems.append(problem) }
                if let last = drawing.frames.indices.last { drawing.frames[last].picture.until = moment }
                drawing.frames.append(Frame(date: moment, picture: MiniAppWidgetPicture(drawn: text, app: widget.app, widget: widget.id, images: images.ready,
                                                                                        from: moment, until: moment.addingTimeInterval(86400))))
            }
        } catch {
            fail(error)
        }
        MiniAppWidgetMemory.note("drawn \(drawing.frames.count) moments", log)
        // By then the system has turned the views into what the home screen shows: the most it takes.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { MiniAppWidgetMemory.note("3 seconds later", log) }
        for problem in drawing.problems { log("warn", problem) }
        return drawing
    }
}

/// The widget process is ended when it uses more than about 30 MB.
enum MiniAppWidgetMemory {
    /// Too little is left to draw more and then hand it all to the system. The app itself has plenty,
    /// and a simulator no limit, where the system answers 0.
    static var short: Bool {
        let left = os_proc_available_memory()
        return left > 0 && left < 10 << 20
    }

    /// What it uses, in the log: only in debug builds.
    static func note(_ step: String, _ log: (String, String) -> Void) {
        #if DEBUG
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return }
        log("memory", "\(step): \(String(format: "%.1f", Double(info.phys_footprint) / 1_048_576)) MB, at most \(String(format: "%.1f", Double(info.ledger_phys_footprint_peak) / 1_048_576)), left \(os_proc_available_memory() >> 20)")
        #endif
    }
}

/// The pictures a widget shows, read before it is drawn: each decoded at the size it shows, all of
/// them for every moment drawn ahead within `MiniAppWidgetLimits.imageBytes`.
struct MiniAppWidgetImages {
    /// The app's own picture files (`MiniAppWidgetFiles.pictures`).
    let folder: URL?
    /// The widget's: no picture shows larger.
    let area: CGSize
    private(set) var ready: [String: UIImage] = [:]
    private(set) var problems: [String] = []
    private var tried: Set<String> = []
    private var left = MiniAppWidgetLimits.imageBytes

    init(folder: URL?, area: CGSize) {
        self.folder = folder
        self.area = area
    }

    /// Whether there was room for all of the ones in `tree`; one that cannot be read is no matter of room.
    mutating func add(_ tree: JSON) -> Bool {
        var roomy = true
        for (source, box, fill) in sources(tree) where !tried.contains(source) {
            do {
                let image = try Self.decode(try read(source), for: box, fill: fill, atMost: left)
                left -= (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
                ready[source] = image
            } catch {
                let error = error as? MiniAppSDKError
                if error?.code == MiniAppSDKError.tooLarge.code { roomy = false }
                problems.append("<Image src=\"\(source.prefix(60))\"> cannot be shown: \(error?.message ?? "no such file")")
            }
            tried.insert(source)
        }
        return roomy
    }

    private func read(_ source: String) throws -> Data {
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ",") {
            guard let data = Data(base64Encoded: String(source[source.index(after: comma)...])) else { throw MiniAppSDKError("failed", "its base64 cannot be read") }
            return data
        }
        guard let folder, !source.split(separator: "/").contains("..") else { throw MiniAppSDKError("failed", "no such file") }
        return try Data(contentsOf: folder.appending(path: source))
    }

    /// Never decoded whole: a photo from a camera would take the process past its memory.
    private static func decode(_ data: Data, for box: CGSize, fill: Bool, atMost: Int) throws -> UIImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              var width = properties[kCGImagePropertyPixelWidth] as? Double, var height = properties[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { throw MiniAppSDKError("failed", "not a picture") }
        // Lying on its side: the size is the one it is stored in.
        if let turned = properties[kCGImagePropertyOrientation] as? Int, turned >= 5 { swap(&width, &height) }
        // As sharp as the screen when there is room, else a little less.
        func size(_ scale: Double) -> (scale: Double, shrink: Double) {
            let across = box.width * scale / width, down = box.height * scale / height
            return (scale, min(1, fill ? max(across, down) : min(across, down)))
        }
        guard let (scale, shrink) = [size(3), size(2)].first(where: { width * $0.shrink * height * $0.shrink * 4 <= Double(atMost) }) else {
            throw MiniAppSDKError(MiniAppSDKError.tooLarge.code, "the pictures of a widget take at most \(MiniAppWidgetLimits.imageBytes >> 20) MB together, decoded")
        }
        let thumbnail = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                         kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: max(1, (max(width, height) * shrink).rounded(.up))] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail) else { throw MiniAppSDKError("failed", "not a picture") }
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }

    /// Every `Image` in the tree, with the most room it can have.
    private func sources(_ node: JSON) -> [(source: String, box: CGSize, fill: Bool)] {
        var found: [(String, CGSize, Bool)] = []
        if node["e"].string == "Image", let source = node["p"]["src"].string {
            found.append((source, CGSize(width: min(node["p"]["width"].double ?? area.width, area.width), height: min(node["p"]["height"].double ?? area.height, area.height)),
                          node["p"]["contentMode"].string != "fit"))
        }
        for child in node["c"].array { found += sources(child) }
        return found
    }
}
