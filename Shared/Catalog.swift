import Foundation

// The containing app is the only writer. The extension reads an immutable snapshot.
struct Catalog: Codable, Equatable {
    struct Clip: Codable, Equatable, Identifiable {
        let id: UUID
        let value: String
        let expires: Date

        var item: Item {
            Item(id: "saved-" + id.uuidString, kind: .clip, title: "Saved clip", alias: "", value: value)
        }
    }

    var entries: [Item] = []
    var clips: [Clip] = []
    static let byteLimit = 4_000_000
    static let entryLimit = 5000

    mutating func removeExpired(at now: Date = Date()) {
        clips.removeAll { $0.expires <= now }
    }

    mutating func save(_ text: String, now: Date = Date()) throws {
        guard Engine.validText(text) else { throw Engine.Problem.invalidClip }
        removeExpired(at: now)
        clips.removeAll { $0.value == text }
        clips.insert(Clip(id: UUID(), value: text, expires: now.addingTimeInterval(Engine.lifetime)), at: 0)
        clips = Array(clips.prefix(Engine.capacity))
    }

    enum EditError: Error { case full, missing, duplicate, invalid }

    mutating func upsert(_ item: Item, replacing: Bool) throws {
        guard item.kind != .clip, (try? item.validatedBody()) != nil else { throw EditError.invalid }
        if replacing {
            guard let i = entries.firstIndex(where: { $0.id == item.id }) else { throw EditError.missing }
            entries[i] = item
        } else {
            guard entries.count < Self.entryLimit else { throw EditError.full }
            guard !entries.contains(where: { $0.id == item.id }) else { throw EditError.duplicate }
            entries.insert(item, at: 0)
        }
    }

    mutating func togglePin(_ id: String) throws {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { throw EditError.missing }
        entries[i].pinned = entries[i].isPinned ? nil : true
    }

    // Accept either a plain snippet dictionary or a list of named records.
    private struct Record: Decodable {
        var title: String?
        var name: String?
        var kind: Item.Kind?
        var alias: String?
        var shortcut: String?
        var value: String?
        var text: String?
        var url: String?
        var pinned: Bool?

        func item() throws -> Item {
            guard kind != .clip, let title = title ?? name ?? alias ?? shortcut,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let value = value ?? text ?? url else { throw Engine.Problem.invalidCatalog }
            return Item(id: UUID().uuidString, kind: kind ?? (url == nil ? .snippet : .link),
                        title: title, alias: alias ?? shortcut ?? "", value: value, pinned: pinned == true ? true : nil)
        }
    }

    static func imported(_ data: Data) throws -> [Item] {
        guard data.count <= byteLimit else { throw Engine.Problem.invalidCatalog }
        let decoder = JSONDecoder()
        let items: [Item]
        if let pairs = try? decoder.decode([String: String].self, from: data) {
            guard pairs.count <= entryLimit else { throw Engine.Problem.invalidCatalog }
            items = try pairs.keys.sorted().map {
                try Record(title: $0, alias: $0.utf8.count <= 64 ? $0 : nil, value: pairs[$0]).item()
            }
        } else {
            let records = try decoder.decode([Record].self, from: data)
            guard records.count <= entryLimit else { throw Engine.Problem.invalidCatalog }
            items = try records.map { try $0.item() }
        }
        guard !items.isEmpty else { throw Engine.Problem.invalidCatalog }
        guard try JSONEncoder().encode(items).count <= byteLimit else { throw Engine.Problem.invalidCatalog }
        for item in items { _ = try item.validatedBody() }
        return items
    }

    static func readLimited(_ file: URL, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var bytes = Data()
        while bytes.count <= limit {
            guard let part = try handle.read(upToCount: limit - bytes.count + 1), !part.isEmpty else {
                return bytes
            }
            bytes.append(part)
        }
        throw Engine.Problem.invalidCatalog
    }

    static func storeURL() throws -> URL {
        #if os(iOS)
        if let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.org.pinney.KeylineKeyboard") {
            return root.appendingPathComponent("Catalog", isDirectory: true).appendingPathComponent("index.json")
        }
        #endif
        throw Engine.Problem.invalidCatalog
    }

    static func snapshot(at url: URL) throws -> Data? {
        do { return try readLimited(url, limit: byteLimit + 300_000) }
        catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile { return nil }
    }

    static func decode(_ data: Data?) throws -> Catalog {
        guard let data else { return Catalog() }
        let catalog = try JSONDecoder().decode(Catalog.self, from: data)
        guard catalog.clips.count <= Engine.capacity, catalog.entries.count <= entryLimit,
              Set(catalog.entries.map(\.id)).count == catalog.entries.count,
              Set(catalog.clips.map(\.id)).count == catalog.clips.count,
              catalog.entries.allSatisfy({ $0.kind != .clip && !$0.id.hasPrefix("saved-") }),
              catalog.clips.allSatisfy({ Engine.validText($0.value) }) else {
            throw Engine.Problem.invalidCatalog
        }
        return catalog
    }

    func write(to url: URL) throws {
        guard clips.count <= Engine.capacity, entries.count <= Self.entryLimit,
              try JSONEncoder().encode(entries).count <= Self.byteLimit else {
            throw Engine.Problem.invalidCatalog
        }
        let bytes = try JSONEncoder().encode(self)
        guard bytes.count <= Self.byteLimit + 300_000 else { throw Engine.Problem.invalidCatalog }
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: .atomic)
        #endif
    }
}
