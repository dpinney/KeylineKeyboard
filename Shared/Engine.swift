import Foundation

struct Item: Codable, Equatable {
    enum Kind: String, Codable { case file, link, snippet, clip }
    let id: String
    let kind: Kind
    let title: String
    let alias: String
    let value: String
}

private func folded(_ s: String) -> String {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
              locale: Locale(identifier: "en_US_POSIX"))
}

private struct Indexed {
    let item: Item
    let title: String
    let alias: String
    let initials: String
    let searchable: String
    let expiry: Date?

    init(_ item: Item, now: Date) {
        self.item = item
        title = folded(item.title)
        alias = folded(item.alias)
        initials = String(title.split { !$0.isLetter && !$0.isNumber }.compactMap(\.first))
        // Never search URL parameters. No file contents are read.
        let body = item.kind == .clip || item.kind == .snippet ? folded(item.value) : ""
        searchable = [title, alias, item.kind.rawValue, body].joined(separator: " ")
        expiry = item.kind == .clip ? now.addingTimeInterval(Engine.lifetime) : nil
    }
}

struct Engine {
    enum Problem: Error { case invalidCatalog, invalidClip }
    static let lifetime: TimeInterval = 600
    static let capacity = 20
    private var fixed = [Indexed]()
    private var clips = [Indexed]()
    private(set) var query = ""
    var nextExpiry: Date? { clips.compactMap(\.expiry).min() }

    init(data: Data, now: Date = Date()) throws {
        guard data.count <= 4_000_000 else { throw Problem.invalidCatalog }
        let items = try JSONDecoder().decode([Item].self, from: data)
        var ids = Set<String>()
        for item in items {
            guard !item.id.isEmpty, ids.insert(item.id).inserted, !item.title.isEmpty, !item.title.utf8.contains(0), !item.alias.utf8.contains(0),
                  item.title.utf8.count <= 256, item.alias.utf8.count <= 64,
                  Self.validText(item.value) else { throw Problem.invalidCatalog }
            if item.kind == .link || item.kind == .file {
                guard let u = URLComponents(string: item.value), u.scheme == "https",
                      let host = u.host, !host.isEmpty, u.user == nil, u.password == nil,
                      !item.value.contains(where: { $0.isWhitespace }) else { throw Problem.invalidCatalog }
            }
            if item.kind == .clip {
                guard clips.count < Self.capacity else { throw Problem.invalidCatalog }
                clips.append(Indexed(item, now: now))
            } else {
                fixed.append(Indexed(item, now: now))
            }
        }
    }

    static func validText(_ value: String) -> Bool {
        value.utf8.count <= 2048 && !value.utf8.contains(0) && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    mutating func refresh(_ catalog: Catalog, defaults: Data, now: Date = Date()) throws {
        let data = try catalog.entries.isEmpty ? defaults : JSONEncoder().encode(catalog.entries)
        let replacement = try Engine(data: data, now: now)
        fixed = replacement.fixed
        clips.removeAll { $0.item.id.hasPrefix("saved-") }
        purge(now)
        clips += catalog.clips.filter { $0.expires > now }.map {
            Indexed($0.item, now: $0.expires.addingTimeInterval(-Self.lifetime))
        }
        reset()
    }

    mutating func type(_ keys: String) { query += keys.prefix(64 - query.count) }
    mutating func erase() { if !query.isEmpty { query.removeLast() } }
    mutating func reset() { query = "" }

    mutating func save(_ text: String, now: Date = Date()) throws {
        guard Self.validText(text) else { throw Problem.invalidClip }
        purge(now)
        clips.removeAll { $0.item.value == text && !$0.item.id.hasPrefix("saved-") }
        let item = Item(id: UUID().uuidString, kind: .clip, title: "Session clip", alias: "", value: text)
        clips.insert(Indexed(item, now: now), at: 0)
        if clips.filter({ !$0.item.id.hasPrefix("saved-") }).count > Self.capacity,
           let index = clips.lastIndex(where: { !$0.item.id.hasPrefix("saved-") }) { clips.remove(at: index) }
        reset()
    }

    mutating func delete(_ id: String) { clips.removeAll { $0.item.id == id } }
    mutating func clearClips() { clips.removeAll { !$0.item.id.hasPrefix("saved-") } }
    private mutating func purge(_ now: Date) {
        clips.removeAll { ($0.expiry ?? .distantPast) <= now }
    }

    mutating func results(now: Date = Date()) -> [Item] {
        purge(now)
        let q = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if q.isEmpty { return clips.map(\.item) + fixed.prefix(20).map(\.item) }
        guard !q.utf8.contains(0) else { return [] }
        let terms = q.split(whereSeparator: \.isWhitespace).map(String.init)
        var buckets = Array(repeating: [Item](), count: 5)
        func consider(_ row: Indexed) {
            let rank: Int
            if row.alias == q { rank = 0 }
            else if row.title == q { rank = 1 }
            else if row.title.hasPrefix(q) { rank = 2 }
            else if row.initials.hasPrefix(q) { rank = 3 }
            // Folded UTF-8 substring match. Reject embedded NULs at both boundaries.
            else if terms.allSatisfy({ strstr(row.searchable, $0) != nil }) { rank = 4 }
            else { return }
            if buckets[rank].count < 20 { buckets[rank].append(row.item) }
        }
        clips.forEach(consider)
        fixed.forEach(consider)
        return Array(buckets.joined().prefix(20))
    }

    // Recheck identity and expiry before touching the host, even if a row is stale.
    mutating func take(_ id: String, now: Date = Date()) -> String? {
        guard let result = results(now: now).first(where: { $0.id == id }) else { return nil }
        reset()
        return result.value
    }

    static func day(_ date: Date = Date(), zone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}
