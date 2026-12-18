import Foundation

@main
enum SkinTests {
    @MainActor
    static func main() throws {
        let suite = "SkinTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SkinStore(defaults: defaults)
        precondition(store.current == SkinSelection())
        precondition(SkinSelection.restore(Data([0])) == SkinSelection())
        let unknown = try JSONEncoder().encode(SkinSelection(id: "gone", colorsOnly: true))
        precondition(SkinSelection.restore(unknown) == SkinSelection())
        precondition(Set(BuiltinSkin.all.map(\.id)).count == 13)
        precondition(BuiltinSkin.all.compactMap(\.artwork) == Array(1...12))
        for skin in BuiltinSkin.all {
            let data = try JSONEncoder().encode(skin.definition)
            let copy = try SkinDefinition.decode(data)
            precondition(copy == skin.definition)
            let selection = SkinSelection(id: skin.id, colorsOnly: true)
            let previous = store.current
            store.apply(selection)
            precondition(SkinStore(defaults: defaults).current == selection)
            store.apply(selection)
            store.undo()
            precondition(store.current == previous && store.previous == nil)
            store.apply(selection)
        }
        store.apply(SkinSelection())
        precondition(SkinStore(defaults: defaults).current == SkinSelection())
        let sample = ##"{"schemaVersion":1,"base":"original","light":{"actionFill":"#096580","userBubbleFill":"#D9EFF6"},"dark":{"actionFill":"#76D6EC"},"chat":{"bubbleRadius":22}}"##
        let draft = try SkinDefinition.decode(Data(sample.utf8))
        precondition(draft.chat?.bubbleRadius == 22 && draft.light.userBubbleFill == "#D9EFF6")
        for (from, to) in [("Version\":1", "Version\":2"), ("original", "remote"), ("22", "-1"),
                           ("#096580", "#xxxxxx"), ("#76D6EC", "#AA"), ("actionFill", "script")] {
            let invalid = sample.replacingOccurrences(of: from, with: to)
            precondition((try? SkinDefinition.decode(Data(invalid.utf8))) == nil)
        }
        print("SkinTests passed")
    }
}
