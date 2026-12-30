import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

var checks = 0
func check(_ value: Bool, _ label: String) {
    guard value else { fatalError("FAIL \(label)") }
    checks += 1
}

func propertyList(_ path: String) throws -> [String: Any] {
    let content = try Data(contentsOf: URL(fileURLWithPath: path))
    return try PropertyListSerialization.propertyList(from: content, format: nil) as! [String: Any]
}
let keyboardInfo = try propertyList("Keyboard/Info.plist")
let service = keyboardInfo["NSExtension"] as! [String: Any]
let attributes = service["NSExtensionAttributes"] as! [String: Any]
let permissions = try propertyList("Shared/Shared.entitlements")
check(attributes["RequestsOpenAccess"] as? Bool == false, "keyboard never requests Full Access")
check(service["NSExtensionPointIdentifier"] as? String == "com.apple.keyboard-service", "keyboard extension type")
check(permissions["com.apple.security.application-groups"] as? [String] == ["group.org.pinney.KeylineKeyboard"], "existing app group")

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

// A first launch without a file is distinct from an unreadable or corrupt file.
let missing = try Catalog.snapshot(at: temp.appendingPathComponent("missing.json"))
check(missing == nil, "first launch")
check((try? Catalog.decode(Data("{".utf8))) == nil, "broken storage")
let legacy = Data(#"{"entries":[{"kind":"snippet","id":"old","title":"Legacy","alias":"lg","value":"Old wording"}],"clips":[{"id":"10000000-0000-0000-0000-000000000001","value":"Earlier clip","expires":900000000}]}"#.utf8)
var migrated = try Catalog.decode(legacy)
let originalClip = migrated.clips[0]
check(migrated.entries.first?.isPinned == false, "old files default to unpinned")
let newItem = Item(id:"new", kind:.file, title:"Report", alias:"rr", value:"https://example.invalid/files/report.pdf")
try migrated.upsert(newItem, replacing: false)
check((try? migrated.upsert(newItem, replacing: false)) == nil, "reject duplicate add")
check((try? migrated.togglePin("absent")) == nil, "reject missing pin")
try migrated.togglePin("old")
try migrated.write(to: location)
let restored = try Catalog.decode(Catalog.snapshot(at: location))
check(restored.entries.last?.isPinned == true && restored.clips == [originalClip], "pin preserves clip and expiry")
var upgraded = try Engine(catalog: restored, defaults: data, now: t)
check(upgraded.results(now: t).map(\.id) == [originalClip.item.id, "old", "new"], "recent clips then pins")
try migrated.togglePin("old")
let edited = Item(id: "old", kind: .snippet, title: "Revised", alias: "new", value: " New wording\n")
try migrated.upsert(edited, replacing: true)
check(migrated.entries.last == edited && migrated.entries.count == 2, "edit one in place")
migrated.entries.removeLast()
check((try? migrated.upsert(edited, replacing: true)) == nil, "reject stale edit")
check((try? migrated.upsert(originalClip.item, replacing: false)) == nil, "reject permanent clip")
var invalid = migrated
invalid.entries.append(newItem)
let collision = try JSONEncoder().encode(invalid)
check((try? Catalog.decode(collision)) == nil, "reject duplicate persisted ids")
let mixed = try Catalog.imported(Data(#"""
[
 {"title":"Handbook","kind":"file","url":"https://docs.example.invalid/first%20steps/Guide.pdf?secret=ParamOnly#AnchorOnly","pinned":true},
 {"title":"Tool","url":"https://docs.example.invalid/calendar"},
 {"title":"Daily note","text":"Please review the handbook."},
 {"title":"Delivery","alias":"docs","text":"Received"}
]
"""#.utf8))
var query = try Engine(items: mixed, now: t)
check(query.results().first?.isPinned == true, "JSON pin")
query.type("docs")
check(query.results().map(\.title) == ["Delivery","Handbook","Tool"], "exact alias above pinned URL match")
check(query.results(kind: .file).map(\.title) == ["Handbook"], "matching files only")
check(query.take(mixed[0].id, kind: .link) == nil, "wrong active filter")
check(query.take(mixed[0].id, kind: .file) == mixed[0].value, "full URL inserted unchanged")
for term in ["docs.example", "first steps", "steps/guide.pdf", "guide.pdf docs"] {
    query.reset()
    query.type(term)
    check(query.results().first?.title == "Handbook", "URL host and decoded path")
}
for term in ["ParamOnly", "AnchorOnly", "secret="] {
    query.reset()
    query.type(term)
    check(query.results().isEmpty, "ignore query and fragment")
}
query.reset()
query.type("do")
check(query.results().first?.title == "Delivery", "alias prefix outranks URL")
query.type("cs")
let fresh = try Engine(items: [newItem])
query.replace(with: fresh)
check(query.query == "docs" && query.take(mixed[0].id) == nil, "reloaded index preserves typing and drops stale data")
try query.save("In memory", now: t)
query.replace(with: upgraded, now: t)
let sessionID = query.results(now: t).first!.id
check(query.hasSession && query.results(now: t, kind: .clip).count == 2, "session survives async load")
query.delete(originalClip.item.id)
check(query.take(originalClip.item.id, now: t) == "Earlier clip", "keyboard cannot delete app clips")
query.delete(sessionID)
check(!query.hasSession && query.results(now: t, kind: .clip).count == 1, "session delete")
try query.save("New", now: t)
query.purge(t.addingTimeInterval(600))
check(!query.hasSession && query.nextExpiry == originalClip.expires, "timer expiry while hidden")
check(Engine.validText(String(repeating: "🦊", count: 512)), "2048 bytes inclusive")
let invalidLink = Item(id: "bad", kind: .file, title: "File", alias: "", value: "http://example.invalid")
check((try? migrated.upsert(invalidLink, replacing: false)) == nil, "editor rejects HTTP")
let oldDisk = try Catalog.snapshot(at: location)
let hugeValue = String(repeating: "x", count: 2048)
let huge = Catalog(entries: (0..<2000).map { Item(id: "\($0)", kind: .snippet, title: "Huge", alias: "", value: hugeValue) })
check((try? huge.write(to: location)) == nil, "reject oversized edit")
let currentDisk = try Catalog.snapshot(at: location)
check(oldDisk == currentDisk, "failed write preserves existing file")

// Model rapid field switches, old callbacks and an edit during insertion.
var jobs = KeyboardRequests()
let initialLoad = jobs.enqueue(.load)!
var started = 0
for _ in 0..<100 {
    if jobs.enqueue(.load) != nil { started += 1 }
}
check(started == 0, "no parallel indexes while changing fields")
jobs.cancelInsertion()
guard case let .start(latestLoad) = jobs.finish(initialLoad) else { fatalError("lost latest load") }
check(latestLoad.generation == 101 && latestLoad.action == .load, "coalesce to newest load")
check(jobs.finish(initialLoad) == .discard, "duplicate response discarded")
check(jobs.finish(latestLoad) == .apply, "newest load wins")
let suspendedLoad = jobs.enqueue(.load)!
_ = jobs.enqueue(.load)
jobs.invalidate()
check(jobs.finish(suspendedLoad) == .discard, "suspension discards active and pending responses")
let old = jobs.enqueue(.load)!
jobs.invalidate()
check(jobs.enqueue(.load) == nil, "resume waits for old read")
guard case let .start(resumed) = jobs.finish(old) else { fatalError("lost resumed load") }
check(jobs.finish(resumed) == .apply, "resume applies fresh read")
let document = UUID()
let selection = KeyboardRequests.Action.insert(document: document, row: 0, id: mixed[0].id)
let tapped = jobs.enqueue(selection)!
check(tapped.matches(document: document, items: mixed), "same live document and result")
check(!tapped.matches(document: nil, items: mixed) && !tapped.matches(document: UUID(), items: mixed), "never insert across documents")
check(!tapped.matches(document: document, items: []) && !tapped.matches(document: document, items: [mixed[1]]),
      "deleted and reordered rows cannot insert")
jobs.cancelInsertion()
check(jobs.finish(tapped) == .discard, "caret change cancels pending insertion")
let repeated = jobs.enqueue(selection)!
_ = jobs.enqueue(selection)
jobs.cancelInsertion()
check(jobs.finish(repeated) == .discard, "cancel both taps after search changes")
let racing = jobs.enqueue(selection)!
_ = jobs.enqueue(.load)
jobs.cancelInsertion()
guard case let .start(reindex) = jobs.finish(racing) else { fatalError("reload lost during selection change") }
check(reindex.action == .load && jobs.finish(reindex) == .apply, "field switch supersedes tap")
let finalTap = jobs.enqueue(selection)!
check(jobs.finish(finalTap) == .apply && jobs.finish(finalTap) == .discard, "a single tap commits at most once")

// Exercise the key grid and result area with and without the system globe.
check(KeyLayout.letters.map(\.count) == KeyLayout.symbols.map(\.count), "symbol toggle preserves hit targets")
check(Set(KeyLayout.letters.flatMap { $0 }).count == 26, "full alphabet")
check(Set("1234567890.-/@_").isSubset(of: KeyLayout.symbols.flatMap { $0 }), "URL and number keys")
for (width, height): (CGFloat, CGFloat) in [(312,316), (367,316), (382,304), (422,338), (560,210), (541,189), (778,189)] {
    let area = CGRect(x: 4, y: 2, width: width, height: height)
    let layout = KeyLayout(area: area)
    check(layout.results.height >= 104 && !layout.results.intersects(layout.board)
          && !layout.header.intersects(layout.results), "two visible rows without overlap at \(width)")
    check(layout.keyWidth >= 30 && layout.keyHeight >= 37, "key hit size at \(width)")
    for row in KeyLayout.letters.indices {
        let last = layout.letter(row: row, index: KeyLayout.letters[row].count - 1)
        check(abs(layout.board.width - last.maxX - layout.letter(row: row, index: 0).minX) < 0.01, "center row")
    }
    for hasGlobe in [true, false] {
        let frames = layout.controls(showGlobe: hasGlobe)
        check(frames[0].isEmpty != hasGlobe && frames[2].width >= 88
              && abs(frames.last!.maxX - layout.board.width) < 0.01, "globe, space, date widths")
    }
}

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

bench.reset()
check(bench.results(limit: Catalog.entryLimit).count == 5000, "scroll entire library")
check(bench.take("4999", limit: Catalog.entryLimit) == "https://example.invalid/4999", "last row inserts")
check((try? Engine(items: records + [newItem])) == nil, "reject 5001 records")
let large = (0..<5000).map {
    Item(id: "\($0)", kind: .snippet, title: "North feeder \($0)", alias: "n\($0)", value: String(repeating: "Dispatch note ", count: 40) + "Section \($0)")
}
let largeData = try JSONEncoder().encode(large)
let cold = DispatchTime.now().uptimeNanoseconds
var full = try Engine(data: largeData)
let indexTime = elapsed(cold)
var keyboardSamples = [Double]()
for _ in 0..<10 {
    for q in ["", "n", "n12", "north", "note 332", "absent"] {
        full.reset()
        full.type(q)
        let began = DispatchTime.now().uptimeNanoseconds
        let matches = full.results(limit: Catalog.entryLimit)
        keyboardSamples.append(elapsed(began))
        if q == "n12" { check(matches.first?.id == "12", "keyboard exact alias wins") }
    }
}
keyboardSamples.sort()
print(String(format: "%d bytes. Full list index %.2f ms, 60 uncapped searches p50 %.2f ms, p95 %.2f ms",
             largeData.count, indexTime, keyboardSamples[29], keyboardSamples[56]))
print("PASS \(checks) checks")
