import Foundation

/// Time with the Bots without a rest, for the reminder every two hours (`Wellbeing`). Only the time
/// itself adds up: a moment away, with the app in the background or on another page, is not in it.
/// Away for five minutes is a rest, and the next time starts from nothing.
struct BotStreak: Codable, Equatable {
    /// A reminder each time this much has added up.
    static let every: TimeInterval = 2 * 60 * 60
    /// Away this long is a rest.
    static let rest: TimeInterval = 5 * 60

    private(set) var seconds: TimeInterval = 0
    /// Reminders given since the last rest.
    private(set) var reminders = 0
    /// When a Bot was last in use.
    private(set) var lastUsed: Date?

    /// A Bot was in use for `seconds`, until `end`.
    mutating func add(_ seconds: TimeInterval, until end: Date) {
        self.seconds += seconds
        lastUsed = end
    }

    /// A Bot is in use at `now`: after a rest, from nothing. `scale` is how many seconds of the
    /// clock a real one counts for (Debug builds).
    mutating func use(at now: Date, scale: Double = 1) {
        if let lastUsed, now.timeIntervalSince(lastUsed) * scale >= Self.rest { self = BotStreak() }
        lastUsed = now
    }

    /// The hours to remind of, when another two have added up since the last reminder.
    mutating func reminderDue() -> Int? {
        let due = Int(seconds / Self.every)
        guard due > reminders else { return nil }
        reminders = due
        return due * Int(Self.every / 3600)
    }
}
