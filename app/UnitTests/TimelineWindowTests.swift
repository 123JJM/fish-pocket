// Run with scripts/test-swift-units.sh.
import CoreGraphics

@main
enum TimelineWindowTests {
    static func main() {
        var window = TimelineWindow()
        let ids = (0..<60).map(String.init)
        func start(_ rows: [String], _ session: String = "chat") -> Int {
            window.start(in: rows, session: session) { _ in 1 }
        }

        precondition(start([]) == 0)
        precondition(start(["one"]) == 0)
        precondition(start(ids) == 44)
        // Group rounds alternate one prompt and four members' replies.
        precondition(window.start(in: ids, session: "group") { $0.isMultiple(of: 2) ? 1 : 4 } == 53)

        window.hold(start(ids), in: ids, session: "chat")
        let longer = ids + ["new message", "reply"]
        precondition(start(longer) == 44, "new replies must not evict rows")
        for expected in [28, 12, 0] {
            let previous = TimelineWindow.back(from: start(longer)) { _ in 1 }
            precondition(previous == expected)
            window.hold(previous, in: longer, session: "chat")
        }
        let older = (-50..<0).map(String.init) + longer
        precondition(start(older) == 50, "fetching a page must not render the whole page")
        window.reveal(through: "-18", in: older, session: "chat")
        precondition(start(older) == 16, "leave a part above a jump across the page boundary")
        window.reveal(through: "43", in: older, session: "chat")
        window.reveal(through: "missing", in: older, session: "chat")
        precondition(start(older) == 16, "jumping down must not remove earlier rows")
        window.reveal(through: "-42", in: older, session: "chat")
        precondition(start(older) == 0, "a jump close to the beginning includes the first row")

        // On Duo the page itself is replaced. Keep the part of a tall round being read
        // even when the wider page shifts the round up and makes it shorter.
        let frames = ["-42": CGRect(x: 0, y: 800, width: 320, height: 1200),
                      "-41": CGRect(x: 0, y: 2020, width: 320, height: 60)]
        let place = TimelineWindow.Place(window: window, frames: frames, center: 1700)!
        precondition(place.window.first == "-50" && place.row == "-42")
        precondition(place.center(in: CGRect(x: 0, y: 400, width: 500, height: 800)) == 1000)
        precondition(TimelineWindow.Place(window: window, frames: frames, center: 2009)?.fraction == 1)
        precondition(TimelineWindow.Place(window: window, frames: frames, center: 2010)?.fraction == 0)
        precondition(TimelineWindow.Place(window: window, frames: frames, center: 200) == nil)

        precondition(start(ids, "other") == 44, "same row ids in another conversation")
        window.hold(44, in: ids, session: "other")
        window.reveal(through: "2", in: ids, session: "chat")
        precondition(start(ids, "other") == 44, "late jump from the previous conversation")
        precondition(start(Array(ids.prefix(20)), "other") == 4, "shorter snapshot")
        window.hold(0, in: ["bubble"], session: "new")
        precondition(start(ids, "new") == 0, "the first bubble changed its id")
        print("ok   timeline opens, grows, pages, jumps and switches sessions")
    }
}
