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

        func item() throws -> Item {
            guard kind != .clip, let title = title ?? name ?? alias ?? shortcut,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let value = value ?? text ?? url else { throw Engine.Problem.invalidCatalog }
            return Item(id: UUID().uuidString, kind: kind ?? (url == nil ? .snippet : .link),
                        title: title, alias: alias ?? shortcut ?? "", value: value)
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
        _ = try Engine(data: JSONEncoder().encode(items))
        return items
    }

    static func readLimited(_ file: URL, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: limit + 1) ?? Data()
        guard bytes.count <= limit else { throw Engine.Problem.invalidCatalog }
        return bytes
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
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try readLimited(url, limit: byteLimit + 300_000)
    }

    static func decode(_ data: Data?) throws -> Catalog {
        guard let data else { return Catalog() }
        let catalog = try JSONDecoder().decode(Catalog.self, from: data)
        guard catalog.clips.count <= Engine.capacity, catalog.entries.count <= entryLimit,
              catalog.entries.allSatisfy({ $0.kind != .clip }),
              catalog.clips.allSatisfy({ Engine.validText($0.value) }) else {
            throw Engine.Problem.invalidCatalog
        }
        return catalog
    }

    func write(to url: URL) throws {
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
