import Foundation

/// Shared by bundled themes and future editor / agent drafts. External data never
/// chooses an asset name, replaces a built-in ID or activates itself.
struct SkinDefinition: Codable, Equatable, Sendable {
    struct Colors: Codable, Equatable, Sendable {
        var actionFill: String?
        var userBubbleFill: String?
        var background: String?
    }

    struct Chat: Codable, Equatable, Sendable {
        var bubbleRadius: Double?
    }

    let schemaVersion: Int
    let base: String
    var light: Colors
    var dark: Colors
    var chat: Chat?

    static func decode(_ data: Data) throws -> Self {
        // Reject unknown fields at every level instead of silently discarding
        // a typo (or a draft targeting a newer generator).
        func allowed(_ object: Any?, _ keys: Set<String>) -> Bool {
            guard let object = object as? [String: Any] else { return false }
            return keys.isSuperset(of: object.keys)
        }
        let roles: Set<String> = ["actionFill", "userBubbleFill", "background"]
        guard data.count <= 16_384,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              allowed(root, ["schemaVersion", "base", "light", "dark", "chat"]),
              allowed(root["light"], roles), allowed(root["dark"], roles),
              root["chat"] == nil || allowed(root["chat"], ["bubbleRadius"]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let draft = try JSONDecoder().decode(Self.self, from: data)
        guard draft.schemaVersion == 1, draft.base == "original",
              (0...32).contains(draft.chat?.bubbleRadius ?? 22),
              [draft.light, draft.dark].allSatisfy({ colors in
                  [colors.actionFill, colors.userBubbleFill, colors.background]
                      .compactMap { $0 }.allSatisfy { value in
                          value.utf8.count == 7 && value.first == "#" && value.dropFirst().allSatisfy(\.isHexDigit)
                      }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return draft
    }
}

struct BuiltinSkin: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let artwork: Int?
    let definition: SkinDefinition

    private init(_ id: String, _ name: String, _ artwork: Int? = nil, _ light: String? = nil, _ dark: String? = nil) {
        self.id = id
        self.name = name
        self.artwork = artwork
        definition = SkinDefinition(schemaVersion: 1, base: "original",
                                    light: .init(actionFill: light), dark: .init(actionFill: dark))
    }

    static let original = BuiltinSkin("original", String(localized: "原墨"))
    static let all: [Self] = [
        original,
        .init("lighthouse", String(localized: "早安灯塔"), 1, "#2858BD", "#97BFFF"),
        .init("post", String(localized: "珊瑚邮局"), 2, "#AC3F36", "#FFA69A"),
        .init("stars", String(localized: "星海守望"), 3, "#6742A4", "#CAABFF"),
        .init("pixel", String(localized: "口袋像素鲸"), 4, "#086879", "#72DFD5"),
        .init("sakura", String(localized: "樱花学园"), 5, "#A83261", "#FFA7C5"),
        .init("matcha", String(localized: "抹茶茶屋"), 6, "#506124", "#C4DB89"),
        .init("pilot", String(localized: "云海领航"), 7, "#904A0C", "#FFC679"),
        .init("dive", String(localized: "霓虹深潜"), 8, "#005A94", "#73E6FF"),
        .init("plush", String(localized: "毛绒午睡"), 9, "#805337", "#E9BD98"),
        .init("paper", String(localized: "锦鲸迎春"), 10, "#A5241B", "#FFAA95"),
        .init("glass", String(localized: "琉璃浅海"), 11, "#006D74", "#77E0DE"),
        .init("noir", String(localized: "雨夜侦探"), 12, "#00627F", "#69D8FA")
    ]

    static func find(_ id: String) -> Self {
        all.first { $0.id == id } ?? original
    }
}

struct SkinSelection: Codable, Equatable, Sendable {
    var id = BuiltinSkin.original.id
    var colorsOnly = false

    static func restore(_ data: Data?) -> Self {
        guard let data, let saved = try? JSONDecoder().decode(Self.self, from: data),
              BuiltinSkin.find(saved.id).id == saved.id else { return Self() }
        return saved
    }
}

@MainActor @Observable
final class SkinStore {
    static let shared = SkinStore()
    private static let key = "fish.skin.selection.v1"
    private let defaults: UserDefaults
    private(set) var current: SkinSelection
    private(set) var previous: SkinSelection?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        current = .restore(defaults.data(forKey: Self.key))
    }

    func apply(_ choice: SkinSelection) {
        guard choice != current, BuiltinSkin.find(choice.id).id == choice.id,
              let data = try? JSONEncoder().encode(choice) else { return }
        defaults.set(data, forKey: Self.key)
        previous = current
        current = choice
    }

    func undo() {
        guard let previous else { return }
        apply(previous)
        self.previous = nil
    }
}
