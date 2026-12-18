import SwiftUI

struct SkinWindow: ViewModifier {
    func body(content: Content) -> some View {
        let current = SkinStore.shared.current
        content
            .tint(Palette.action)
            .toggleStyle(.appSwitch)
            .environment(\.fishSkin, current)
    }
}

/// The three illustration sheets each contain four columns. Only sample the
/// portrait region, excluding the numbered header and concept composer.
struct SkinPortrait: View {
    let number: Int
    private static let cache = NSCache<NSNumber, UIImage>()

    private static func portrait(_ n: Int) -> UIImage? {
        if let image = cache.object(forKey: NSNumber(value: n)) { return image }
        guard (1...12).contains(n),
              let sheet = UIImage(named: "SkinSheet\((n - 1) / 4)")?.cgImage else { return nil }
        let width = sheet.width / 4
        let tops = [146, 176, 138, 150, 110, 120, 118, 110, 164, 170, 172, 170]
        let rect = CGRect(x: (n - 1) % 4 * width + 2, y: tops[n - 1], width: width - 4, height: width - 4)
        guard let sprite = sheet.cropping(to: rect) else { return nil }
        let image = UIImage(cgImage: sprite)
        cache.setObject(image, forKey: NSNumber(value: n))
        return image
    }

    var body: some View {
        if let image = Self.portrait(number) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Image(systemName: "fish.fill").resizable().scaledToFit().foregroundStyle(Palette.action)
        }
    }
}

struct SkinPage: View {
    let preference: Binding<String>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.verticalSizeClass) private var vertical
    @State private var draft = SkinStore.shared.current
    @State private var previewScheme: ColorScheme?
    @State private var page = 0
    private let store = SkinStore.shared

    private var selected: BuiltinSkin { .find(draft.id) }
    private var compact: Bool { vertical == .compact || size.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let preference {
                    Picker("外观", selection: preference) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: preference.wrappedValue) { previewScheme = nil }
                }
                if compact { preview }
                Toggle("仅使用配色", isOn: $draft.colorsOnly)
                    .disabled(selected.artwork == nil)
                ForEach(0..<3, id: \.self) { group in
                    Text([String(localized: "大肥鱼的一天"), String(localized: "冒险日志"),
                          String(localized: "小鲸鱼收藏柜")][group]).font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                             count: size.isAccessibilitySize ? 1 : 2), spacing: 12) {
                        ForEach(BuiltinSkin.all.dropFirst(1 + group * 4).prefix(4)) { skin in
                            tile(skin)
                        }
                    }
                }
            }
            .frame(maxWidth: 620)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !compact { preview.padding(.horizontal).padding(.vertical, 6).background(.bar) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if draft != store.current {
                HStack {
                    Button("取消") { dismiss() }.buttonStyle(.capsule(.secondary, height: 44))
                    Button("应用皮肤") { store.apply(draft); dismiss() }.buttonStyle(.capsule(height: 44))
                }
                .padding(.horizontal).padding(.vertical, 8).background(.bar)
            }
        }
        .navigationTitle("外观与皮肤")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.current) { old, new in if draft == old { draft = new } }
    }

    private var preview: some View {
        VStack(spacing: 8) {
            HStack {
                Text(selected.name).font(.headline)
                Spacer()
                if draft != SkinSelection() {
                    Button { draft = SkinSelection() } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("恢复默认外观")
                }
                Button {
                    previewScheme = (previewScheme ?? scheme) == .dark ? .light : .dark
                } label: {
                    Image(systemName: (previewScheme ?? scheme) == .dark ? "sun.max" : "moon")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("切换预览明暗")
            }
            Picker("预览", selection: $page) {
                Text("对话").tag(0)
                Text("会话列表").tag(1)
                Text("设置").tag(2)
            }.pickerStyle(.segmented)
            SkinSample(page: page)
                .environment(\.fishSkin, draft)
                .environment(\.colorScheme, previewScheme ?? scheme)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    private func tile(_ skin: BuiltinSkin) -> some View {
        let active = store.current.id == skin.id
        let chosen = draft.id == skin.id
        return Button {
            draft.id = skin.id
        } label: {
            VStack(spacing: 8) {
                if let art = skin.artwork {
                    Color.clear.aspectRatio(1.35, contentMode: .fit)
                        .overlay { SkinPortrait(number: art) }
                        .clipped()
                }
                HStack(spacing: 5) {
                    Circle().fill(Palette.action).frame(width: 10, height: 10)
                    Text(skin.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.action) }
                }
                .padding(.horizontal, 10).padding(.bottom, 10)
            }
            .background(Palette.field)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(chosen ? Palette.action : Palette.stroke, lineWidth: chosen ? 3 : 1) }
            .environment(\.fishSkin, SkinSelection(id: skin.id))
            .environment(\.colorScheme, previewScheme ?? scheme)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(skin.name))
        .accessibilityValue(active ? Text("已应用") : Text(""))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Decoration only. Keep the actual status text and Bot activity unchanged.
struct SkinActivityMark: View {
    @Environment(\.fishSkin) private var choice
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let symbols = [
        "lighthouse": "bubbles.and.sparkles", "post": "envelope.fill", "stars": "sparkles",
        "pixel": "square.grid.2x2.fill", "sakura": "camera.macro", "matcha": "cup.and.saucer.fill",
        "pilot": "location.north.fill", "dive": "dot.radiowaves.left.and.right",
        "plush": "cloud.fill", "paper": "water.waves", "glass": "drop.fill", "noir": "magnifyingglass"
    ]

    var body: some View {
        if !choice.colorsOnly, let symbol = Self.symbols[choice.id] {
            Image(systemName: symbol)
                .foregroundStyle(Palette.action)
                .symbolEffect(.pulse, isActive: !reduceMotion)
                .accessibilityHidden(true)
        }
    }
}

private struct SkinSample: View {
    let page: Int
    @Environment(\.fishSkin) private var choice
    var body: some View {
        HStack(spacing: 12) {
            if page == 0, !choice.colorsOnly, let number = BuiltinSkin.find(choice.id).artwork {
                SkinPortrait(number: number).frame(width: 80, height: 80).clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 8) {
                if page == 0 {
                    HStack {
                        SkinActivityMark()
                        Spacer()
                        Text("你好").padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Palette.userBubble, in: Capsule())
                    }
                    HStack {
                        Image(systemName: "plus")
                        Spacer()
                        Image(systemName: "arrow.up").foregroundStyle(Palette.onAction)
                            .padding(7).background(Palette.action, in: Circle())
                    }.padding(5).padding(.leading, 6).background(Palette.field, in: Capsule())
                } else {
                    Label(page == 1 ? String(localized: "新会话") : String(localized: "外观与皮肤"), systemImage: page == 1 ? "square.and.pencil" : "paintpalette")
                        .foregroundStyle(Palette.action).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.bubble, in: RoundedRectangle(cornerRadius: 10))
                    Label(page == 1 ? String(localized: "已归档会话") : String(localized: "语言"), systemImage: page == 1 ? "archivebox" : "globe").padding(8)
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(Palette.ink)
        .padding(12).frame(maxWidth: .infinity, minHeight: 118)
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.stroke) }
    }
}
