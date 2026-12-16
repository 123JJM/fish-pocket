import CoreGraphics

/// The first row to draw on a conversation page. Keep its identity as messages arrive at
/// either end: a reply must not evict a row, and fetching a page must not draw all of it.
struct TimelineWindow: Equatable {
    private(set) var session: String?
    private(set) var first: String?
    private var index = 0

    /// A group round costs roughly four ordinary rows. Only look at the rows in this part,
    /// even when the reader has fetched a lot of history.
    static let part = 16
    static let rowSpacing: CGFloat = 20

    static func back(from end: Int, weight: (Int) -> Int) -> Int {
        var start = end, total = 0
        while start > 0, total < part {
            start -= 1
            total += weight(start)
        }
        return start
    }

    func start(in ids: [String], session: String, weight: (Int) -> Int) -> Int {
        guard session == self.session, let first else { return Self.back(from: ids.count, weight: weight) }
        if let current = ids.firstIndex(of: first) { return current }
        // A bubble can be renamed, a Bot turn hidden, or a fresh snapshot shorter.
        return min(index, Self.back(from: ids.count, weight: weight))
    }

    mutating func hold(_ index: Int, in ids: [String], session: String) {
        guard ids.indices.contains(index) else { return }
        self.session = session
        first = ids[index]
        self.index = index
    }

    /// A jump can reveal an earlier row, never discard one already on screen.
    mutating func reveal(through id: String, in ids: [String], session: String) {
        guard session == self.session, let first, let target = ids.firstIndex(of: id),
              target < (ids.firstIndex(of: first) ?? index) else { return }
        // Turn jumps are in ordinary sessions. Include a part above the destination, or
        // landing on the top trigger immediately prepends rows during the jump (iOS 17).
        hold(max(0, target - Self.part), in: ids, session: session)
    }

    /// Where the reader was when a fold replaced the page. A group round can be several
    /// screens tall and its replies wrap differently on the two displays.
    struct Place {
        let window: TimelineWindow
        let row: String
        let fraction: CGFloat

        init?(window: TimelineWindow, frames: [String: CGRect], center: CGFloat) {
            // Share the gap equally when the center falls between rows.
            let halfGap = TimelineWindow.rowSpacing / 2
            guard let (id, frame) = frames.first(where: {
                $0.value.height > 0 && center >= $0.value.minY - halfGap && center < $0.value.maxY + halfGap
            }) else { return nil }
            self.window = window
            row = id
            fraction = min(1, max(0, (center - frame.minY) / frame.height))
        }

        func center(in frame: CGRect) -> CGFloat { frame.minY + frame.height * fraction }
    }
}
