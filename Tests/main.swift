import Foundation

var checks = 0
func check(_ value: Bool, _ label: String) {
    guard value else { fatalError("FAIL \(label)") }
    checks += 1
}

let data = try Data(contentsOf: URL(fileURLWithPath: "Shared/fixtures.json"))
let t = ISO8601DateFormatter().date(from: "2027-01-01T02:30:00Z")!
var engine = try Engine(data: data, now: t)
func find(_ q: String) -> [Item] {
    engine.reset()
    engine.type(q)
    return engine.results(now: t)
}
check(find("").count == 7, "fixtures")
check(find("fs").first?.id == "report", "file alias")
check(find("om").first?.id == "map", "link")
check(find("cafe").first?.id == "note", "diacritic")
check(find("follow").first?.id == "reply", "body")
check(find("costs fee").first?.id == "book", "term order")
check(find("feeder").count == 2, "multiple matches")
check(find("2027").first?.id == "book", "numbers")
check(find("sheet=1").isEmpty, "ignore URL parameters")
check(find("violet").first?.id == "seed", "clip body")
check(find("fee\0x").isEmpty, "NUL query")
check(find("xyz").isEmpty, "empty results")
check(engine.take("reply", now: t) == nil, "stale ID")
engine.type(String(repeating: "x", count: 90))
check(engine.query.count == 64, "query bound")
engine.reset()
engine.erase()
engine.type("qr🦊")
engine.erase()
var draft = "AB"
check(engine.query == "qr" && draft == "AB", "private input buffer")
let output = engine.take("reply", now: t)!
draft.insert(contentsOf: output, at: draft.index(after: draft.startIndex))
check(draft == "AThanks — I’ll check and follow up.B" && engine.query.isEmpty, "mock insertion")
check(engine.take("book", now: t) == "https://example.invalid/drive/costs?sheet=1&range=A1%3AB2", "opaque URL")
check(engine.take("note", now: t) == "Café ☕️\nSecond line.", "multiline")
check(Engine.day(t, zone: TimeZone(identifier: "America/New_York")!) == "2026-12-31", "local day")
check(Engine.day(t, zone: TimeZone(secondsFromGMT: 0)!) == "2027-01-01", "UTC boundary")
for bad in ["", "X\0Y", "   \n", String(repeating: "🦊", count: 513)] {
    check((try? engine.save(bad, now: t)) == nil, "invalid clip")
}
for i in 0...20 { try engine.save("Item \(i)", now: t) }
check(find("clip").count == 20 && !find("clip").contains { $0.value == "Item 0" }, "eviction")
try engine.save("Item 4", now: t)
let row = find("").first!
check(row.value == "Item 4" && find("clip").filter { $0.value == row.value }.count == 1, "deduplicate")
engine.delete(row.id)
check(engine.take(row.id, now: t) == nil, "delete")
engine.delete("report")
check(find("fs").count == 1, "fixed record survives")
engine.clearClips()
check(find("clip").isEmpty && engine.nextExpiry == nil, "clear")
try engine.save("  Test  ", now: t)
let key = find("test")[0].id
check(engine.take(key, now: t.addingTimeInterval(599)) == "  Test  ", "verbatim")
check(engine.take(key, now: t.addingTimeInterval(600)) == nil, "expiry race")
for invalid in ["file:///private", "http://example.invalid", "https://user:pwd@example.invalid"] {
    let bad = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "https://example.invalid/outages", with: invalid)
    check((try? Engine(data: Data(bad.utf8))) == nil, "bad link")
}
let duplicate = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"seed\"", with: "\"map\"")
check((try? Engine(data: Data(duplicate.utf8))) == nil, "collision")
let pairs = try Catalog.imported(Data(#"{"reply":"Yes!","bye":"See you."}"#.utf8))
check(pairs.map(\.title) == ["bye","reply"], "snippet dictionary")
let imported = try Catalog.imported(Data(#"[{"name":"Guide","url":"https://example.invalid/docs","shortcut":"gd"},{"title":"Note","text":"Hello"},{"title":"Manual","kind":"file","value":"https://example.invalid/manual.pdf"}]"#.utf8))
check(imported.map(\.kind) == [.link, .snippet, .file], "import link, snippet and file")
for bad in [
    "{}", "[]", "null", #"{"":"xyz"}"#, #"[{"kind":"clip","title":"Note","value":"hello"}]"#,
    #"[{"title":"Note","url":"file:///etc"}]"#, #"[{"title":"Note","text":"   "}]"#,
    #"[{"title":"X","url":"https://person@example.invalid/"}]"#
] {
    check((try? Catalog.imported(Data(bad.utf8))) == nil, "reject invalid import")
}
check((try? Catalog.imported(Data(count: Catalog.byteLimit + 1))) == nil, "oversize import")
var library = Catalog(entries: imported)
for i in 0...20 { try library.save("Saved \(i)", now: t) }
try library.save("Saved 12", now: t)
check(library.clips.count == 20 && library.clips.first?.value == "Saved 12" &&
      !library.clips.contains { $0.value == "Saved 0" }, "bounded saved clips")
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: temp) }
let location = temp.appendingPathComponent("index.json")
check((try? Catalog.snapshot(at: location)) == nil, "empty install")
try library.write(to: location)
let copy = try Catalog.decode(Catalog.snapshot(at: location))
check(copy == library, "round trip local copy")
check((try? Catalog.readLimited(location, limit: 16)) == nil, "bounded read")
var kb = try Engine(data: data, now: t)
kb.clearClips()
try kb.refresh(copy, defaults: data, now: t)
kb.type("gd")
check(kb.take(imported[0].id, now: t) == "https://example.invalid/docs", "insert imported link")
try kb.save("Private session", now: t)
kb.clearClips()
let savedID = library.clips[0].item.id
check(kb.take(savedID, now: t) == "Saved 12", "session clear leaves saved clips")
check(kb.take(savedID, now: t.addingTimeInterval(600)) == nil, "expired selection cannot insert")
library.removeExpired(at: t.addingTimeInterval(600))
check(library.clips.isEmpty, "host removes expired clips")
library.entries = []
try library.write(to: location)
try kb.refresh(Catalog.decode(Catalog.snapshot(at: location)), defaults: data, now: t)
check(kb.take(imported[0].id, now: t) == nil, "reject removed entry")
check(kb.results(now: t).count == 6 && kb.take("seed", now: t) == nil, "restore only non-clip samples")
print("PASS \(checks) checks")
let records = (0..<5000).map {
    Item(id: "\($0)", kind: .file, title: "North Feeder Study \($0).pdf", alias: "", value: "https://example.invalid/\($0)")
}
let bytes = try JSONEncoder().encode(records)
let start = DispatchTime.now().uptimeNanoseconds
var bench = try Engine(data: bytes)
func elapsed(_ before: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds - before) / 1e6 }
let build = elapsed(start)
var samples = [Double]()
var hits = 0
for _ in 0..<20 {
    for q in ["n", "nf", "nfs", "feeder", "study 491", "absent"] {
        bench.reset()
        bench.type(q)
        let tick = DispatchTime.now().uptimeNanoseconds
        let rows = bench.results()
        samples.append(elapsed(tick))
        hits += rows.count
    }
}
samples.sort()
print(String(format: "5000 rows. Decode + index %.2f ms, 120 warm queries p50 %.2f ms, p95 %.2f ms, %d hits", build, samples[59], samples[113], hits))
