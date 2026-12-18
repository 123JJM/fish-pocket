import SwiftUI

/// One message of a group found by ds-bot's `group-search` (0.4.7): the group's book is searched
/// on the engine, newest first, every word of the query in the line; a hit carries the lines
/// around it (`before`, `after`) so it reads in context.
struct RoomSearchHit: Identifiable, Hashable {
    let seq: Int?
    let time: Double
    let text: String
    let botId: String?
    let name: String?
    let before: Line?
    let after: Line?
    var roomId = ""

    var id: String { "\(roomId):\(seq.map(String.init) ?? "\(time)")" }

    struct Line: Hashable {
        let time: Double
        let text: String
        let botId: String?
        let name: String?
    }

    init?(_ value: JSON) {
        guard let text = value["text"].string else { return nil }
        seq = value["seq"].int
        time = value["time"].double ?? 0
        self.text = BotEarlierParts.withoutLongNote(text)
        botId = value["botId"].string
        name = value["name"].string
        before = Self.line(value["before"])
        after = Self.line(value["after"])
    }

    private static func line(_ value: JSON) -> Line? {
        guard let text = value["text"].string else { return nil }
        return Line(time: value["time"].double ?? 0, text: BotEarlierParts.withoutLongNote(text), botId: value["botId"].string, name: value["name"].string)
    }

    /// One page of hits; `before` (the oldest seq shown) or `offset` goes on to older ones.
    @MainActor static func search(_ team: BotModel, roomId: String, query: String, after hits: [RoomSearchHit] = []) async throws -> (hits: [RoomSearchHit], more: Bool) {
        var payload: [String: JSON] = ["roomId": .string(roomId), "query": .string(query)]
        if let oldest = hits.last {
            if let seq = oldest.seq { payload["before"] = .number(Double(seq)) } else { payload["offset"] = .number(Double(hits.count)) }
        }
        let value = try await team.call("group-search", .object(payload))
        let found = value["results"].array.compactMap(RoomSearchHit.init).map { hit -> RoomSearchHit in
            var hit = hit
            hit.roomId = roomId
            return hit
        }
        return (found, value["hasMore"].bool == true)
    }

    /// The words searched for, as ds-bot splits the query.
    static func terms(_ query: String) -> [String] {
        var seen = Set<String>()
        return query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init).filter { seen.insert($0).inserted }
    }

    /// The place in a long line where the first word lands, kept short, the words in bold.
    static func snippet(_ text: String, terms: [String], length: Int = 120) -> AttributedString {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        var cut = flat
        if flat.count > length {
            let first = terms.compactMap { flat.range(of: $0, options: .caseInsensitive)?.lowerBound }.min() ?? flat.startIndex
            let from = flat.index(first, offsetBy: -30, limitedBy: flat.startIndex) ?? flat.startIndex
            let to = flat.index(from, offsetBy: length, limitedBy: flat.endIndex) ?? flat.endIndex
            cut = (from > flat.startIndex ? "…" : "") + flat[from..<to] + (to < flat.endIndex ? "…" : "")
        }
        return marked(cut, terms: terms)
    }

    /// Every place a word lands, in bold and the ink.
    static func marked(_ text: String, terms: [String]) -> AttributedString {
        var out = AttributedString(text)
        for term in terms where !term.isEmpty {
            var from = out.startIndex
            while from < out.endIndex, let range = out[from...].range(of: term, options: .caseInsensitive) {
                out[range].inlinePresentationIntent = .stronglyEmphasized
                out[range].foregroundColor = Palette.ink
                from = range.upperBound
            }
        }
        return out
    }
}

/// Who said a line of a group: a member by its name now, the user as 你.
@MainActor private func author(_ botId: String?, _ name: String?, team: BotModel) -> String {
    guard let botId else { return String(localized: "你") }
    return team.bot(botId)?.name ?? name ?? String(localized: "一个 Bot")
}

private func stamp(_ time: Double) -> Text {
    let date = Date(timeIntervalSince1970: time / 1000)
    return Calendar.current.isDateInToday(date)
        ? Text(date, format: .dateTime.hour().minute())
        : Text(date, format: .dateTime.month().day().hour().minute())
}

/// A hit's row: who said it and when, the place it matched.
struct RoomSearchHitRow: View {
    @Environment(AppModel.self) private var app
    let hit: RoomSearchHit
    let terms: [String]
    /// The group's name, where hits of several groups are listed together.
    var roomName: String?

    var body: some View {
        let team = app.botTeam
        HStack(alignment: .top, spacing: 10) {
            if let botId = hit.botId {
                BotAvatar(bot: team.bot(botId), name: hit.name, size: 28)
            } else if let room = team.room(hit.roomId) {
                RoomAvatar(room: room, size: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(roomName.map { "\($0) · \(author(hit.botId, hit.name, team: team))" } ?? author(hit.botId, hit.name, team: team))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if hit.time > 0 { stamp(hit.time).font(.caption2).foregroundStyle(Palette.faint) }
                }
                Text(RoomSearchHit.snippet(hit.text, terms: terms)).font(.footnote).foregroundStyle(Palette.secondary).lineLimit(3)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Searching one group's messages, from the group's menu (ds-bot's web: the search button in a
/// group's header). A hit opens the whole message with the lines around it.
struct RoomSearchSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let roomId: String
    @State private var query = ""
    @State private var searchActive = true
    @State private var answer: Answer?
    @State private var failed = false
    @State private var paging = false

    struct Answer {
        let query: String
        var hits: [RoomSearchHit]
        var more: Bool
    }

    private var text: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let team = app.botTeam
        NavigationStack {
            List {
                content
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .searchable(text: $query, isPresented: $searchActive, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("搜索群里的消息"))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .navigationTitle(team.room(roomId).map { team.name(of: $0) } ?? String(localized: "搜索群消息"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: RoomSearchHit.self) { hit in
                RoomSearchHitPage(hit: hit, terms: RoomSearchHit.terms(text))
            }
            .closeButton(dismiss)
            .task(id: text) { await search() }
        }
    }

    @ViewBuilder
    private var content: some View {
        let terms = RoomSearchHit.terms(text)
        if text.count < 2 {
            note("输入至少两个字，搜索这个群里说过的话")
        } else if failed {
            note("没能搜索，稍后再试")
        } else if let answer, answer.query == text {
            if answer.hits.isEmpty {
                note("没有找到「\(text)」")
            } else {
                Section {
                    ForEach(answer.hits) { hit in
                        NavigationLink(value: hit) { RoomSearchHitRow(hit: hit, terms: terms) }
                            .listRowBackground(Color.clear)
                    }
                } footer: {
                    HStack {
                        Text(answer.more ? String(localized: "已找到 \(answer.hits.count) 条，还有更早的") : String(localized: "找到 \(answer.hits.count) 条"))
                        Spacer()
                        if answer.more {
                            if paging { ProgressView().controlSize(.small) } else { Button("加载更早的") { Task { await loadMore() } }.foregroundStyle(Palette.ink) }
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.secondary)
                }
                .listSectionSeparator(.hidden, edges: .top)
            }
        } else {
            HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity).padding(.top, 24)
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private func search() async {
        let words = text
        failed = false
        guard words.count >= 2 else { answer = nil; return }
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        do {
            let page = try await RoomSearchHit.search(app.botTeam, roomId: roomId, query: words)
            if Task.isCancelled { return }
            answer = Answer(query: words, hits: page.hits, more: page.more)
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func loadMore() async {
        guard let current = answer, current.query == text, current.more, !paging else { return }
        paging = true
        defer { paging = false }
        guard let page = try? await RoomSearchHit.search(app.botTeam, roomId: roomId, query: current.query, after: current.hits),
              answer?.query == current.query else {
            app.showToast(String(localized: "没能加载更早的结果"), tone: .warning)
            return
        }
        let seen = Set(current.hits.map(\.id))
        answer?.hits += page.hits.filter { !seen.contains($0.id) }
        answer?.more = page.more
    }
}

/// A hit opened: the whole message, who said it and when, and the lines around it.
struct RoomSearchHitPage: View {
    @Environment(AppModel.self) private var app
    let hit: RoomSearchHit
    let terms: [String]

    var body: some View {
        let team = app.botTeam
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    meta(hit.botId, hit.name, hit.time, team: team)
                    Text(RoomSearchHit.marked(hit.text, terms: terms)).font(.body).foregroundStyle(Palette.ink).textSelection(.enabled)
                }
                .listRowBackground(Color.clear)
                .contextMenu {
                    Button { copyToPasteboard(hit.text) } label: { Label("复制", systemImage: "doc.on.doc") }
                }
            }
            .listSectionSeparator(.hidden, edges: .top)
            if hit.before != nil || hit.after != nil {
                Section("前后的消息") {
                    ForEach([hit.before, hit.after].compactMap { $0 }, id: \.self) { line in
                        VStack(alignment: .leading, spacing: 4) {
                            meta(line.botId, line.name, line.time, team: team)
                            Text(line.text.replacingOccurrences(of: "\n", with: " ")).font(.footnote).foregroundStyle(Palette.secondary).lineLimit(6)
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle(author(hit.botId, hit.name, team: team))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func meta(_ botId: String?, _ name: String?, _ time: Double, team: BotModel) -> some View {
        HStack(spacing: 6) {
            Text(author(botId, name, team: team)).font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
            if time > 0 { stamp(time).font(.caption2).foregroundStyle(Palette.faint) }
        }
    }
}
