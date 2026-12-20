import Foundation

/// The reminder after two hours with the Bots (`Wellbeing` keeps one `BotStreak`): only time with a
/// Bot adds up, a moment away is not in it, and five minutes away start it again.
@main
enum BotStreakTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// In use from `from` to `to` (minutes), marked every half minute as `Wellbeing` does; the
    /// hours of each reminder on the way.
    static func use(_ streak: inout BotStreak, from: Double, to: Double) -> [Int] {
        var reminded: [Int] = []
        streak.use(at: at(from))
        var mark = from
        while mark < to {
            let next = min(mark + 0.5, to)
            streak.add((next - mark) * 60, until: at(next))
            streak.use(at: at(next))
            if let hours = streak.reminderDue() { reminded.append(hours) }
            mark = next
        }
        return reminded
    }

    static func main() throws {
        // Without a break: at two hours, again at four, once each.
        var long = BotStreak()
        precondition(use(&long, from: 0, to: 119.5) == [])
        precondition(use(&long, from: 119.5, to: 120) == [2])
        precondition(use(&long, from: 120, to: 241) == [4])

        // Work handed to the Agent and looked at for a minute every four: four hours by the clock,
        // under an hour with the Bot, and no reminder.
        var glances = BotStreak()
        for look in 0..<48 {
            let from = Double(look) * 5
            precondition(use(&glances, from: from, to: from + 1) == [])
        }
        precondition(abs(glances.seconds - 48 * 60) < 1)

        // A short time away does not start it again, and is not counted either.
        var paused = BotStreak()
        precondition(use(&paused, from: 0, to: 100) == [])
        precondition(use(&paused, from: 104.9, to: 124.8) == [])
        precondition(use(&paused, from: 124.8, to: 125) == [2])

        // Five minutes away are a rest: from nothing, and the next reminder is at two hours again.
        var rested = BotStreak()
        precondition(use(&rested, from: 0, to: 125) == [2])
        precondition(use(&rested, from: 130, to: 249) == [])
        precondition(abs(rested.seconds - 119 * 60) < 1)
        precondition(use(&rested, from: 249, to: 250) == [2])

        // Kept across launches, and the rest counts while the app is not running.
        let kept = try JSONDecoder().decode(BotStreak.self, from: JSONEncoder().encode(long))
        precondition(kept == long)
        var later = kept
        later.use(at: at(241 + 5))
        precondition(later.seconds == 0 && later.reminders == 0)

        // The clock set back does not stop the counting.
        var moved = long
        moved.use(at: at(0))
        moved.use(at: at(4))
        precondition(moved.seconds == long.seconds)
        moved.use(at: at(9))
        precondition(moved.seconds == 0)

        print("every two hours, time away not counted, five minutes are a rest, kept across launches passed")
    }
}
