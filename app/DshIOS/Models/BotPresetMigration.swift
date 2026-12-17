import Foundation

/// Moves Bots onto the app's bot preset (engine/ios.patch.yml `preset-bot`), once per install (#340).
/// The standard preset tells the model it is a coding agent before the Bot's own identity; the bot
/// preset is standard with that line changed. ds-bot names standard for every Bot without a pick of
/// its own, and makes the Main Bot when the engine first starts, before the app can say otherwise,
/// so the app sets the preset for new Bots and gives it to each Bot that has no pick yet. A Bot the
/// user gave a preset keeps it, and so does the preset for new Bots when the user picked one. ds-bot
/// moves each Bot to a fresh part at its next idle moment, as when a chat grows too long; the
/// earlier chat stays readable. Done through ds-bot's own settings, the same ones the Bot's page and
/// the team settings change, so the user can switch back there.
extension BotModel {
    nonisolated static let botPreset = "bot"
    private static let settledKey = "dsh.botPreset.settled"
    private static var settling = false

    /// After a read of the team; does nothing once it has gone through.
    func settleBotPreset() async {
        guard !Self.settling, !UserDefaults.standard.bool(forKey: Self.settledKey) else { return }
        guard !team.isNull, !team["bots"].isNull else { return }
        Self.settling = true
        defer { Self.settling = false }
        do {
            // An engine without the preset (it should not happen: it ships with the app) leaves it all as it is.
            let presets = try await call("presets")["presets"].array
            guard presets.contains(where: { $0["id"].string == Self.botPreset && $0["broken"].isNull }) else { return }
            if prefs["defaultBotPreset"].string == nil {
                _ = try await call("set-prefs", ["defaultBotPreset": .string(Self.botPreset)])
            }
            for bot in bots where bot.agentPreset == nil {
                _ = try await call("update-bot", ["id": .string(bot.id), "agentPreset": .string(Self.botPreset)])
            }
            UserDefaults.standard.set(true, forKey: Self.settledKey)
            await refreshState()
        } catch {
            // The next read of the team tries again.
        }
    }
}
