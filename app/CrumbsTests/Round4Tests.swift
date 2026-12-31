import XCTest
@testable import Crumbs

@MainActor
final class RichShareTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        SharedStorage.rootOverride = dir
    }

    override func tearDown() async throws {
        SharedStorage.rootOverride = nil
        try? FileManager.default.removeItem(at: dir)
    }

    func testRatedShareOfAWantSpotUpgradesAndKeepsEverything() throws {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        let want = s.want.first { $0.notes.isEmpty == false }!
        var share = want
        share.id = UUID(); share.status = .been; share.rating = 4.5; share.price = .pricey
        share.favorite = true; share.notes = "Get the spicy one"; share.visitedAt = Date()
        try Inbox.write(share)
        let r = s.ingestInbox()
        let after = s.place(id: want.id)!
        XCTAssertEqual(r.upgraded.count, 1)
        XCTAssertEqual(after.status, .been)
        XCTAssertEqual(after.rating, 4.5)
        XCTAssertEqual(after.price, .pricey)
        XCTAssertTrue(after.favorite)
        XCTAssertTrue(after.notes.hasPrefix(want.notes), "old notes kept")
        XCTAssertTrue(after.notes.hasSuffix("Get the spicy one"), "new note appended")
        XCTAssertEqual(s.places.count, Fixtures.places.count)
    }

    func testWantShareOfABeenSpotNeverDowngradesOrClearsRating() throws {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        let been = s.been.first { $0.rating != nil }!
        var share = been
        share.id = UUID(); share.status = .want; share.rating = nil; share.notes = ""; share.favorite = false
        try Inbox.write(share)
        let r = s.ingestInbox()
        XCTAssertEqual(r.duplicates.count, 1)
        XCTAssertEqual(s.place(id: been.id)?.status, .been)
        XCTAssertEqual(s.place(id: been.id)?.rating, been.rating)
        XCTAssertEqual(s.place(id: been.id)?.favorite, been.favorite)
    }

    func testAddManySkipsExisting() {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        var copy = Fixtures.places[0]; copy.id = UUID()
        let fresh = Place(name: "Brand New", address: "", latitude: 40.71, longitude: -73.95, category: .cocktailBar, status: .want)
        XCTAssertEqual(s.addMany([copy, fresh]), 1)
        XCTAssertEqual(s.places.count, Fixtures.places.count + 1)
    }
}

@MainActor
final class NotesTests: XCTestCase {
    var dir: URL!
    var cloud: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        cloud = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        SharedStorage.rootOverride = dir
    }

    override func tearDown() async throws {
        SharedStorage.rootOverride = nil
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: cloud)
    }

    private func defaults() -> UserDefaults {
        let name = "crumbs.tests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    func testRoundTripKeepsUnknownKeysAndColonsInReply() {
        var n = Note(body: "Stars feel small\n\nOn the share sheet", kind: .edit)
        n.reply = "Fixed: bigger now"
        n.shipped = "3"
        n.done = true
        n.extra = ["priority": "high"]
        let back = Note.parse(n.serialized(), fileName: n.fileName)!
        XCTAssertEqual(back.id, n.id)
        XCTAssertEqual(back.kind, .edit)
        XCTAssertEqual(back.reply, "Fixed: bigger now")
        XCTAssertEqual(back.shipped, "3")
        XCTAssertTrue(back.done)
        XCTAssertEqual(back.extra["priority"], "high")
        XCTAssertEqual(back.body, n.body)
        XCTAssertEqual(back.title, "Stars feel small")
    }

    func testFileNameFormat() {
        let n = Note(body: "x", kind: .bug)
        XCTAssertNotNil(n.fileName.range(of: #"^\d{4}-\d{2}-\d{2}-\d{6}-[0-9a-f]{6}\.md$"#, options: .regularExpression))
    }

    func testParseRejectsHeaderWithoutId() {
        XCTAssertNil(Note.parse("---\nkind: bug\n---\nhello", fileName: "a.md"))
        XCTAssertNil(Note.parse("no header", fileName: "a.md"))
    }

    func testSyncPushesUpAndPullsMacReplyBack() async throws {
        let store = NotesStore(defaults: defaults())
        let note = Note(body: "Map jumps after panning", kind: .bug)
        XCTAssertTrue(store.save(note))
        await store.sync(folder: cloud)
        let remoteFile = cloud.appendingPathComponent("Notes").appendingPathComponent(note.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: remoteFile.path), "pushed to iCloud folder")

        // The Mac marks it done with a reply (newer `updated`).
        var mac = Note.parse(try String(contentsOf: remoteFile, encoding: .utf8), fileName: note.fileName)!
        mac.done = true; mac.reply = "Fixed in build 4"; mac.updated = Date().addingTimeInterval(60)
        try mac.serialized().write(to: remoteFile, atomically: true, encoding: .utf8)

        await store.sync(folder: cloud)
        let local = store.notes.first { $0.id == note.id }!
        XCTAssertTrue(local.done)
        XCTAssertEqual(local.reply, "Fixed in build 4")
    }

    func testDeleteRemovesTheCloudCopyToo() async throws {
        let store = NotesStore(defaults: defaults())
        let note = Note(body: "temp", kind: .note)
        store.save(note)
        await store.sync(folder: cloud)
        store.delete(note)
        await store.sync(folder: cloud)
        let remote = try FileManager.default.contentsOfDirectory(atPath: cloud.appendingPathComponent("Notes").path)
        XCTAssertTrue(remote.isEmpty)
        XCTAssertTrue(store.notes.isEmpty, "not pulled back down")
    }
}

@MainActor
final class NotesMergeTests: XCTestCase {
    var dir: URL!
    var cloud: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        cloud = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        SharedStorage.rootOverride = dir
    }

    override func tearDown() async throws {
        SharedStorage.rootOverride = nil
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: cloud)
    }

    private func store() -> NotesStore { NotesStore(defaults: UserDefaults(suiteName: "crumbs.t.\(UUID().uuidString)")!) }
    private func remoteFile(_ n: Note) -> URL { cloud.appendingPathComponent("Notes").appendingPathComponent(n.fileName) }

    func testMacReplyAndPhoneEditBothSurvive() async throws {
        let s = store()
        let n = Note(body: "Stars small", kind: .edit)
        s.save(n)
        await s.sync(folder: cloud)
        // Mac replies...
        var mac = Note.parse(try String(contentsOf: remoteFile(n), encoding: .utf8), fileName: n.fileName)!
        mac.done = true; mac.reply = "Bigger in build 4"; mac.shipped = "4"; mac.updated = Date().addingTimeInterval(5)
        try mac.serialized().write(to: remoteFile(n), atomically: true, encoding: .utf8)
        // ...and the phone edits the text later, before syncing.
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(s.saveText(id: n.id, body: "Stars small on the share sheet", kind: .edit))
        await s.sync(folder: cloud)
        let local = s.current(n.id)!
        XCTAssertEqual(local.body, "Stars small on the share sheet")
        XCTAssertEqual(local.reply, "Bigger in build 4")
        XCTAssertEqual(local.shipped, "4")
        XCTAssertTrue(local.done)
        let remote = Note.parse(try String(contentsOf: remoteFile(n), encoding: .utf8), fileName: n.fileName)!
        XCTAssertEqual(remote.body, "Stars small on the share sheet")
        XCTAssertEqual(remote.reply, "Bigger in build 4")
    }

    func testPlaceholderCloudFileIsLeftAlone() async throws {
        let s = store()
        let n = Note(body: "hi", kind: .note)
        s.save(n)
        await s.sync(folder: cloud)
        // iCloud evicts it to a placeholder while the Mac has a newer version.
        try FileManager.default.removeItem(at: remoteFile(n))
        let ph = cloud.appendingPathComponent("Notes").appendingPathComponent("." + n.fileName + ".icloud")
        try Data().write(to: ph)
        await s.sync(folder: cloud)
        XCTAssertFalse(FileManager.default.fileExists(atPath: remoteFile(n).path), "phone copy not pushed over the placeholder")
        XCTAssertNotNil(s.current(n.id), "and not treated as deleted on the Mac")
    }

    func testDeletedNoteStaysDeletedEvenWithStrayCopies() async throws {
        let s = store()
        let n = Note(body: "temp", kind: .note)
        s.save(n)
        await s.sync(folder: cloud)
        s.delete(n)
        // A stray phone copy (e.g. written by a sync that was already running) and an iCloud conflict copy.
        try n.serialized().write(to: s.localFolder.appendingPathComponent(n.fileName), atomically: true, encoding: .utf8)
        try n.serialized().write(to: cloud.appendingPathComponent("Notes").appendingPathComponent("conflict 2.md"), atomically: true, encoding: .utf8)
        await s.sync(folder: cloud)
        await s.sync(folder: cloud)
        XCTAssertNil(s.current(n.id))
        let remote = try FileManager.default.contentsOfDirectory(atPath: cloud.appendingPathComponent("Notes").path).filter { $0.hasSuffix(".md") }
        XCTAssertTrue(remote.isEmpty)
    }

    func testSwitchingToANewFolderDoesNotDeleteNotes() async throws {
        let s = store()
        let n = Note(body: "keep me", kind: .note)
        s.save(n)
        await s.sync(folder: cloud)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        await s.sync(folder: other)
        XCTAssertNotNil(s.current(n.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.appendingPathComponent("Notes").appendingPathComponent(n.fileName).path))
    }

    func testMissingCloudFileIsReuploadedNotDeleted() async throws {
        let s = store()
        let a = Note(body: "a", kind: .note)
        s.save(a)
        await s.sync(folder: cloud)
        try FileManager.default.removeItem(at: remoteFile(a))
        await s.sync(folder: cloud)
        XCTAssertNotNil(s.current(a.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: remoteFile(a).path))
    }

    func testFailedUploadKeepsTheNote() async throws {
        let s = store()
        let notesDir = cloud.appendingPathComponent("Notes")
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: notesDir.path)
        let n = Note(body: "offline", kind: .bug)
        s.save(n)
        await s.sync(folder: cloud)
        XCTAssertNotNil(s.syncError)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: notesDir.path)
        await s.sync(folder: cloud)
        XCTAssertNotNil(s.current(n.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: remoteFile(n).path))
    }

    func testNoBaseMergeKeepsPhoneTextAndMacReply() {
        var p = Note(body: "phone text", kind: .edit)
        var c = p
        c.body = "old text"; c.reply = "on it"; c.done = true; c.updated = p.updated.addingTimeInterval(30)
        p.done = false
        let m = NotesStore.merge(phone: p, cloud: c, base: nil)
        XCTAssertEqual(m.body, "phone text")
        XCTAssertEqual(m.reply, "on it")
        XCTAssertTrue(m.done)
    }

    func testConflictCopiesFoldIntoOneKeepingReply() async throws {
        let s = store()
        let n = Note(body: "x", kind: .note)
        s.save(n)
        await s.sync(folder: cloud)
        var withReply = Note.parse(try String(contentsOf: remoteFile(n), encoding: .utf8), fileName: n.fileName)!
        withReply.reply = "replied"
        withReply.updated = Date().addingTimeInterval(-100)   // older copy holds the reply
        try withReply.serialized().write(to: cloud.appendingPathComponent("Notes").appendingPathComponent("conflict 2.md"), atomically: true, encoding: .utf8)
        await s.sync(folder: cloud)
        let files = try FileManager.default.contentsOfDirectory(atPath: cloud.appendingPathComponent("Notes").path).filter { $0.hasSuffix(".md") }
        XCTAssertEqual(files, [n.fileName])
        XCTAssertEqual(s.current(n.id)?.reply, "replied")
    }
}

@MainActor
final class LooseShareTests: XCTestCase {
    var dir: URL!
    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        SharedStorage.rootOverride = dir
    }
    override func tearDown() async throws {
        SharedStorage.rootOverride = nil
        try? FileManager.default.removeItem(at: dir)
    }

    func testLooseNameMatchIsAddedNotMerged() throws {
        let s = PlaceStore(load: false)
        let rubys = Place(name: "Ruby's", address: "", latitude: 40.72, longitude: -73.99, category: .restaurant, status: .want)
        s.replaceAll([rubys])
        var share = Place(name: "Ruby's Bar & Grill", address: "", latitude: 40.7201, longitude: -73.9901, category: .cocktailBar, status: .been)
        share.rating = 2
        try Inbox.write(share)
        let r = s.ingestInbox()
        XCTAssertEqual(r.added.count, 1)
        XCTAssertEqual(s.place(id: rubys.id)?.status, .want)
        XCTAssertNil(s.place(id: rubys.id)?.rating)
    }
}

final class ImportParserTests: XCTestCase {
    func testGoogleMapsListScreenshotLines() {
        let ocr = [
            "9:41", "Want to go", "Private · 12 places", "Share", "Gotham Burger Social Club",
            "4.6 ★★★★★ (2,341) · $10–20", "Hamburger restaurant", "131 Essex St", "Open · Closes 11 PM",
            "Attaboy", "Cocktail bar · 0.4 mi", "Thai Diner", "4.5 (2,400)", "Thai restaurant",
            "Lucali", "Directions", "Gotham Burger Social Club", "Sort", "1.2 mi", "Le Dive", "Bakery",
            "East Village", "Pizza",
        ]
        XCTAssertEqual(ImportParser.candidates(fromOCR: ocr),
                       ["Gotham Burger Social Club", "Attaboy", "Thai Diner", "Lucali", "Le Dive"])
    }

    func testNameMatching() {
        XCTAssertTrue(ImportParser.namesMatch("Joe's Pizza", "Joe's Pizza"))
        XCTAssertTrue(ImportParser.namesMatch("Devocion", "Devoción"))
        XCTAssertTrue(ImportParser.namesMatch("Gotham Burger", "Gotham Burger Social Club"))
        XCTAssertFalse(ImportParser.namesMatch("Lucali", "Luke's Lobster"))
        XCTAssertFalse(ImportParser.namesMatch("Bar", "Barbuto"))
        XCTAssertFalse(ImportParser.namesMatch("Bakery", "Ferrara Bakery & Cafe"))
    }

    func testTakeoutCSV() {
        let csv = """
        Title,Note,URL,Tags,Comment
        Attaboy,,"https://www.google.com/maps/place/Attaboy/@40.7191,-73.9913,17z",,
        "Lucali, Brooklyn","cash only, line up",https://www.google.com/maps/place/Lucali/data=!4m2,,

        """
        let rows = ImportParser.takeoutCSV(csv)
        XCTAssertEqual(rows.map(\.name), ["Attaboy", "Lucali, Brooklyn"])
        XCTAssertEqual(rows[0].latitude ?? 0, 40.7191, accuracy: 0.0001)
        XCTAssertNil(rows[1].latitude)
    }

    func testTakeoutGeoJSONBothShapes() {
        let json = """
        {"type":"FeatureCollection","features":[
          {"geometry":{"coordinates":[-73.9876,40.7207],"type":"Point"},
           "properties":{"location":{"name":"Gotham Burger Social Club","address":"131 Essex St"}}},
          {"geometry":{"coordinates":[-73.99,40.71],"type":"Point"},
           "properties":{"Title":"Old Shape Spot","Location":{"Business Name":"Old Shape Spot"}}},
          {"geometry":{"coordinates":[0,0],"type":"Point"},"properties":{"location":{"name":"No Coords"}}}
        ]}
        """
        let rows = ImportParser.takeoutGeoJSON(Data(json.utf8))
        XCTAssertEqual(rows.map(\.name), ["Gotham Burger Social Club", "Old Shape Spot", "No Coords"])
        XCTAssertEqual(rows[0].latitude ?? 0, 40.7207, accuracy: 0.0001)
        XCTAssertEqual(rows[0].address, "131 Essex St")
        XCTAssertNil(rows[2].latitude, "0,0 means no coordinates")
    }
}
