import SwiftUI

/// One trait per window/subtree. Existing Palette colors can resolve locally even
/// inside UIKit, with no global mutable color cache or root view replacement.
enum SkinTrait: UITraitDefinition, UITraitBridgedEnvironmentKey {
    static let defaultValue = SkinSelection()
    static let affectsColorAppearance = true
    static func read(from traitCollection: UITraitCollection) -> SkinSelection {
        traitCollection[Self.self]
    }
    static func write(to mutableTraits: inout UIMutableTraits, value: SkinSelection) {
        mutableTraits[Self.self] = value
    }
}

extension EnvironmentValues {
    var fishSkin: SkinSelection {
        get { self[SkinTrait.self] }
        set { self[SkinTrait.self] = newValue }
    }
}

struct ResolvedSkin {
    let colors: [String: UIColor]

    init(_ definition: SkinDefinition, dark: Bool) {
        let values = dark ? definition.dark : definition.light
        func rgb(_ hex: String?) -> [CGFloat]? {
            guard let hex, let n = UInt32(hex.dropFirst(), radix: 16) else { return nil }
            return [16, 8, 0].map { CGFloat((n >> $0) & 255) / 255 }
        }
        func color(_ components: [CGFloat]) -> UIColor {
            UIColor(red: components[0], green: components[1], blue: components[2], alpha: 1)
        }
        let base = rgb(values.background) ?? (dark ? [0.045, 0.045, 0.055] : [1, 1, 1])
        let accent = rgb(values.actionFill) ?? (dark ? [0.95, 0.95, 0.96] : [0.05, 0.05, 0.06])
        func blend(_ amount: CGFloat) -> UIColor {
            color(zip(base, accent).map { $0 + ($1 - $0) * amount })
        }
        // A future custom draft can use a light button in either appearance.
        // Pick whichever text color has the larger WCAG contrast ratio.
        let linear = accent.map { value in
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
        colors = [
            "Background": blend(0.035), "Grouped": blend(0.075), "Field": blend(0.10),
            "Control": blend(0.16), "Stroke": blend(0.26), "Bubble": blend(0.13),
            "UserBubble": rgb(values.userBubbleFill).map(color) ?? blend(dark ? 0.25 : 0.18),
            "Action": color(accent), "OnAction": luminance > 0.179 ? .black : .white, "Spot": color(accent)
        ]
    }

    private static let palettes = Dictionary(uniqueKeysWithValues: BuiltinSkin.all.dropFirst().map {
        ($0.id, (light: Self($0.definition, dark: false), dark: Self($0.definition, dark: true)))
    })

    static func dynamic(_ role: String, fallback: String) -> Color {
        let original = UIColor(named: fallback) ?? .label
        return Color(uiColor: UIColor { traits in
            guard let pair = palettes[traits[SkinTrait.self].id] else {
                return original.resolvedColor(with: traits)
            }
            let palette = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
            return palette.colors[role] ?? original.resolvedColor(with: traits)
        })
    }
}
