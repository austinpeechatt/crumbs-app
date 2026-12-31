import XCTest
import UIKit
@testable import Crumbs

final class ParserTests: XCTestCase {
    func testGooglePlaceURLWithDataCoords() {
        let url = URL(string: "https://www.google.com/maps/place/Gotham+Burger+Social+Club/@40.7207,-73.9876,17z/data=!3m1!4b1!4m6!3m5!1s0x89c2!8m2!3d40.720751!4d-73.987592!16s")!
        let p = ShareLinkParser.parse(url)
        XCTAssertEqual(p.name, "Gotham Burger Social Club")
        XCTAssertEqual(p.latitude!, 40.720751, accuracy: 1e-6)
        XCTAssertEqual(p.longitude!, -73.987592, accuracy: 1e-6)
    }

    func testGooglePlaceURLAtCoordsOnly() {
        let url = URL(string: "https://www.google.com/maps/place/Joe's+Pizza/@40.73055,-74.00217,17z")!
        let p = ShareLinkParser.parse(url)
        XCTAssertEqual(p.name, "Joe's Pizza")
        XCTAssertEqual(p.latitude!, 40.73055, accuracy: 1e-6)
    }

    func testGoogleQueryForm() {
        let url = URL(string: "https://maps.google.com/?q=Attaboy,+134+Eldridge+St,+New+York,+NY+10002&ftid=0x89c2")!
        let p = ShareLinkParser.parse(url)
        XCTAssertEqual(p.name, "Attaboy")
        XCTAssertEqual(p.address, "134 Eldridge St, New York, NY 10002")
        XCTAssertFalse(p.hasCoordinate)
    }

    func testGoogleQueryCoordinate() {
        let url = URL(string: "https://www.google.com/maps/search/?api=1&query=40.7,-73.9")!
        let p = ShareLinkParser.parse(url)
        XCTAssertEqual(p.latitude!, 40.7, accuracy: 1e-9)
        XCTAssertNil(p.name)
    }

    func testAppleMapsURL() {
        let url = URL(string: "https://maps.apple.com/place?address=131%20Essex%20St&coordinate=40.72075,-73.98759&name=Gotham%20Burger%20Social%20Club")!
        let p = ShareLinkParser.parse(url)
        XCTAssertEqual(p.name, "Gotham Burger Social Club")
        XCTAssertEqual(p.address, "131 Essex St")
        XCTAssertEqual(p.longitude!, -73.98759, accuracy: 1e-6)
    }

    func testAppleMapsLegacyURL() {
        let p = ShareLinkParser.parse(URL(string: "https://maps.apple.com/?q=Le%20Dive&ll=40.71461,-73.99016")!)
        XCTAssertEqual(p.name, "Le Dive")
        XCTAssertTrue(p.hasCoordinate)
    }

    func testSplitSharedText() {
        let s = ShareLinkParser.split("Gotham Burger Social Club\nhttps://maps.app.goo.gl/AbCdEf123")
        XCTAssertEqual(s.hint, "Gotham Burger Social Club")
        XCTAssertEqual(s.url?.host, "maps.app.goo.gl")
        XCTAssertTrue(ShareLinkParser.isShortLink(s.url!))
    }

    func testSplitTextNoURL() {
        let s = ShareLinkParser.split("  Lucali  ")
        XCTAssertEqual(s.hint, "Lucali")
        XCTAssertNil(s.url)
    }

    func testAppleShortLinkAndHTMLFallback() {
        XCTAssertTrue(ShareLinkParser.isShortLink(URL(string: "https://maps.apple/p/AbC123")!))
        let html = #"<html><a href="https://www.google.com/maps/place/Kisa/@40.7221,-73.989,17z/data=!3d40.7221!4d-73.989">x</a>"#
        let u = ShortLinkResolver.firstMapsURL(in: html)
        XCTAssertEqual(ShareLinkParser.parse(u!).name, "Kisa")
    }

    func testConsentUnwrap() {
        let wrapped = URL(string: "https://consent.google.com/m?continue=https://www.google.com/maps/place/Kisa/@40.7221,-73.989,17z&gl=US")!
        XCTAssertEqual(unwrapConsent(wrapped).path, "/maps/place/Kisa/@40.7221,-73.989,17z")
    }
}

final class ModelTests: XCTestCase {
    func testRatingSnap() {
        XCTAssertNil(Rating.snap(0.1))
        XCTAssertEqual(Rating.snap(0.5), 0.5)
        XCTAssertEqual(Rating.snap(3.74), 3.5)
        XCTAssertEqual(Rating.snap(3.76), 4.0)
        XCTAssertEqual(Rating.snap(9), 5.0)
        XCTAssertEqual(Rating.text(3.5), "★★★½")
    }

    func testPriceFromGoogle() {
        XCTAssertEqual(PriceTier.from(googleLevel: "PRICE_LEVEL_INEXPENSIVE"), .cheap)
        XCTAssertEqual(PriceTier.from(googleLevel: "PRICE_LEVEL_VERY_EXPENSIVE"), .pricey)
        XCTAssertNil(PriceTier.from(googleLevel: "PRICE_LEVEL_UNSPECIFIED"))
    }

    func testCategoryMapping() {
        XCTAssertEqual(PlaceCategory.from(appleCategory: "MKPOICategoryCafe"), .coffee)
        XCTAssertEqual(PlaceCategory.from(appleCategory: "MKPOICategoryNightlife"), .cocktailBar)
        XCTAssertEqual(PlaceCategory.from(appleCategory: "MKPOICategoryMuseum"), .museum)
        XCTAssertEqual(PlaceCategory.from(appleCategory: "MKPOICategoryBakery"), .dessert)
        XCTAssertEqual(PlaceCategory.from(googleType: "coffee_shop"), .coffee)
        XCTAssertEqual(PlaceCategory.from(googleType: "cocktail_bar"), .cocktailBar)
        XCTAssertEqual(PlaceCategory.from(googleType: "wine_bar"), .cocktailBar)
        XCTAssertEqual(PlaceCategory.from(googleType: "pub"), .diveBar)
        XCTAssertEqual(PlaceCategory.from(googleType: "irish_pub"), .diveBar)
        XCTAssertEqual(PlaceCategory.from(googleType: "night_club"), .nightclub)
        XCTAssertEqual(PlaceCategory.from(googleType: "ice_cream_shop"), .dessert)
        XCTAssertEqual(PlaceCategory.from(googleType: "bakery"), .dessert)
        XCTAssertEqual(PlaceCategory.from(googleType: "candy_store"), .dessert)
        XCTAssertEqual(PlaceCategory.from(googleType: "museum"), .museum)
        XCTAssertEqual(PlaceCategory.from(googleType: "clothing_store"), .clothing)
        XCTAssertEqual(PlaceCategory.from(googleType: "thrift_store"), .clothing)
        XCTAssertEqual(PlaceCategory.from(googleType: "bar_and_grill"), .restaurant)
        XCTAssertEqual(PlaceCategory.from(googleType: "sushi_bar"), .restaurant)
        XCTAssertEqual(PlaceCategory.from(googleType: "italian_restaurant"), .restaurant)
        XCTAssertNil(PlaceCategory.from(googleType: "gas_station"))
    }

    func testAllCategorySymbolsExist() {
        for c in PlaceCategory.allCases {
            XCTAssertNotNil(UIImage(systemName: c.symbol), "missing SF Symbol \(c.symbol)")
        }
    }

    func testSameSpot() {
        let p = Fixtures.places[0]
        XCTAssertTrue(p.isSameSpot(name: "Gotham Burger Social Club", latitude: p.latitude + 0.0002, longitude: p.longitude))
        XCTAssertTrue(p.isSameSpot(name: "Gotham Burger", latitude: p.latitude, longitude: p.longitude))
        XCTAssertFalse(p.isSameSpot(name: "Gotham Burger Social Club", latitude: p.latitude + 0.01, longitude: p.longitude))
        XCTAssertFalse(p.isSameSpot(name: "Attaboy", latitude: p.latitude, longitude: p.longitude))
        var emoji = p; emoji.name = "🍔🍔"
        XCTAssertFalse(emoji.isSameSpot(name: "Gotham Burger", latitude: p.latitude, longitude: p.longitude))
    }

    @MainActor
    func testGoogleBackoff() {
        var p = Fixtures.places[0]; p.google = nil
        XCTAssertTrue(Enricher.isDue(p))
        p.googleCheckedAt = Date(); p.googleMisses = 1
        XCTAssertFalse(Enricher.isDue(p), "just tried")
        XCTAssertTrue(Enricher.isDue(p, now: Date().addingTimeInterval(4 * 24 * 3600)))
        p.googleMisses = 3
        XCTAssertFalse(Enricher.isDue(p, now: Date().addingTimeInterval(400 * 24 * 3600)), "gives up after 3 misses")
    }

    func testFilter() {
        let all = Fixtures.places
        var f = PlaceFilter()
        XCTAssertEqual(f.apply(all).count, all.count)
        f.status = .want
        XCTAssertTrue(f.apply(all).allSatisfy { $0.status == .want })
        f = PlaceFilter(prices: [.cheap])
        // Your price wins over Google's: Gotham is yours=cheap, Google=medium.
        XCTAssertTrue(f.apply(all).contains { $0.name.hasPrefix("Gotham") })
        // Want spots with no price of yours fall back to Google's (Librae = cheap on Google).
        XCTAssertTrue(f.apply(all).contains { $0.name.hasPrefix("Librae") })
        f = PlaceFilter(favoritesOnly: true)
        XCTAssertTrue(f.apply(all).allSatisfy(\.favorite))
    }

    func testGoogleParsePicksNearestWithin300m() {
        let json = """
        {"places":[
          {"id":"far","rating":4.9,"userRatingCount":10,"location":{"latitude":40.80,"longitude":-73.95}},
          {"id":"near","rating":4.6,"userRatingCount":2341,"priceLevel":"PRICE_LEVEL_MODERATE",
           "photos":[{"name":"places/near/photos/abc"}],"primaryType":"hamburger_restaurant",
           "location":{"latitude":40.7208,"longitude":-73.9876}}
        ]}
        """.data(using: .utf8)!
        let r = GooglePlaces.parse(json, nearLatitude: 40.72075, longitude: -73.98759)
        XCTAssertEqual(r?.info.placeId, "near")
        XCTAssertEqual(r?.info.priceLevel, .medium)
        XCTAssertEqual(r?.info.photoName, "places/near/photos/abc")
        XCTAssertEqual(PlaceCategory.from(googleType: r?.primaryType), .restaurant)

        let farOnly = """
        {"places":[{"id":"far","location":{"latitude":40.80,"longitude":-73.95}}]}
        """.data(using: .utf8)!
        XCTAssertNil(GooglePlaces.parse(farOnly, nearLatitude: 40.72075, longitude: -73.98759))
    }
}

@MainActor
final class StoreTests: XCTestCase {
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

    func testRoundTrip() {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        let s2 = PlaceStore()
        XCTAssertEqual(s2.places.count, Fixtures.places.count)
        XCTAssertEqual(s2.places.first?.name, Fixtures.places.first?.name)
        XCTAssertEqual(s2.places.first?.google?.ratingCount, 2341)
    }

    func testInboxIngestSkipsDuplicatesAndUpgradesWant() throws {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        let wantSpot = s.want.first!
        var dupBeen = wantSpot
        dupBeen.id = UUID(); dupBeen.status = .been
        var fresh = Place(name: "Brand New Spot", address: "1 Main St", latitude: 40.7, longitude: -73.9, category: .cocktailBar, status: .want)
        fresh.createdAt = Date()
        var dupWantOfBeen = s.been.first!
        dupWantOfBeen.id = UUID(); dupWantOfBeen.status = .want
        try Inbox.write(dupBeen)
        try Inbox.write(fresh)
        try Inbox.write(dupWantOfBeen)
        let added = s.ingestInbox()
        XCTAssertEqual(s.places.count, Fixtures.places.count + 1)
        XCTAssertEqual(s.place(id: wantSpot.id)?.status, .been, "a Been share upgrades a Want")
        XCTAssertEqual(s.place(id: s.been.first!.id)?.status, .been, "a Want share never downgrades a Been")
        XCTAssertEqual(added.added.count, 1)
        XCTAssertEqual(added.upgraded.count, 1)
        XCTAssertEqual(added.duplicates.count, 1)
        XCTAssertTrue(Inbox.pending().isEmpty)
    }

    func testUnreadableFileIsKeptAsideAndStoreGoesReadOnly() throws {
        try Data("not json".utf8).write(to: SharedStorage.placesFile)
        let s = PlaceStore()
        XCTAssertTrue(s.places.isEmpty)
        XCTAssertTrue(s.readOnly)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("places-unreadable-") })
        // A save while read-only must NOT overwrite the unreadable file (or reach the backup).
        var backedUp = false
        s.onChange = { _ in backedUp = true }
        XCTAssertFalse(s.upsert(Fixtures.places[0]))
        XCTAssertEqual(try String(contentsOf: SharedStorage.placesFile, encoding: .utf8), "not json")
        XCTAssertFalse(backedUp)
        // Inbox items wait (not deleted) while read-only.
        try Inbox.write(Fixtures.places[1])
        s.ingestInbox()
        XCTAssertEqual(Inbox.pending().count, 1)
    }

    func testOneBadRecordDoesNotSinkTheRest() throws {
        let json = """
        [{"name":"Good","latitude":40.7,"longitude":-73.9},
         {"name":"Broken"},
         {"name":"Future","latitude":40.71,"longitude":-73.91,"status":"been","someNewField":true,"category":"spaceship"}]
        """
        try Data(json.utf8).write(to: SharedStorage.placesFile)
        let s = PlaceStore()
        XCTAssertEqual(s.places.map(\.name), ["Good", "Future"])
        XCTAssertEqual(s.places[1].status, .been)
        XCTAssertEqual(s.places[1].category, .place, "unknown category falls back")
        XCTAssertTrue(s.readOnly, "a dropped record asks the user before saving")
        s.acceptLoadedAsIs()
        XCTAssertTrue(s.upsert(s.places[0]))
    }

    func testEditsKeepGoogleInfoThatArrivedMeanwhile() {
        let s = PlaceStore(load: false)
        var p = Fixtures.places[5]; p.google = nil
        s.replaceAll([p])
        var form = p                      // form opened before Google info arrived
        s.patch(p.id) { $0.google = GoogleInfo(placeId: "g1", rating: 4.2, ratingCount: 9, fetchedAt: Date()) }
        form.notes = "new note"; form.rating = 4
        s.applyEdits(from: form)
        XCTAssertEqual(s.place(id: p.id)?.google?.placeId, "g1")
        XCTAssertEqual(s.place(id: p.id)?.notes, "new note")
    }

    func testUndoDelete() {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        let p = s.places[2]
        s.delete(p.id)
        XCTAssertNil(s.place(id: p.id))
        s.undoDelete()
        XCTAssertEqual(s.place(id: p.id)?.name, p.name)
    }

    func testMergeKeepsNewerAndAddsMissing() {
        let s = PlaceStore(load: false)
        var mine = Fixtures.places[0]; mine.notes = "phone"; mine.updatedAt = Date()
        s.replaceAll([mine])
        var older = mine; older.notes = "backup-old"; older.updatedAt = .distantPast
        let extra = Fixtures.places[3]
        let r = s.merge([older, extra])
        XCTAssertEqual(r.added, 1); XCTAssertEqual(r.updated, 0)
        XCTAssertEqual(s.place(id: mine.id)?.notes, "phone")
        XCTAssertEqual(s.places.count, 2)
    }

    func testJournalSectionsNewestFirst() {
        let s = PlaceStore(load: false)
        s.replaceAll(Fixtures.places)
        let sections = s.journalSections
        XCTAssertFalse(sections.isEmpty)
        let flat = sections.flatMap(\.places)
        XCTAssertEqual(flat.count, s.been.count)
        XCTAssertEqual(flat, flat.sorted { $0.journalDate > $1.journalDate })
    }
}

/// Live checks against Google with the real key. Opt-in: run with TEST_RUNNER_CRUMBS_LIVE=1.
final class LiveGoogleTests: XCTestCase {
    func testLiveLookupAndPhoto() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CRUMBS_LIVE"] == "1", "live test off")
        XCTAssertTrue(GooglePlaces.isConfigured, "key missing from Info.plist")
        let r = try await GooglePlaces.lookup(name: "Gotham Burger Social Club", latitude: 40.72075, longitude: -73.98759)
        let info = try XCTUnwrap(r?.info)
        XCTAssertNotNil(info.rating)
        XCTAssertGreaterThan(info.ratingCount ?? 0, 100)
        XCTAssertNotNil(info.photoName)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        SharedStorage.rootOverride = dir
        defer { SharedStorage.rootOverride = nil }
        let img = await GooglePlaces.photo(for: info)
        XCTAssertNotNil(img, "photo download failed")
        XCTAssertNotNil(GooglePlaces.cachedPhoto(for: info), "photo not cached")
        print("LIVE: rating \(info.rating!) (\(info.ratingCount!)) price \(String(describing: info.priceLevel)) category \(String(describing: r?.primaryType)) photo \(img!.size)")
    }

    func testLiveShortLinkExpands() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CRUMBS_LIVE"] == "1", "live test off")
        // Resolve a real Google Maps link end to end through the share pipeline.
        let place = await PlaceLookup.resolveShared(text: "https://www.google.com/maps/place/Attaboy/@40.7192,-73.9913,17z", url: nil)
        XCTAssertNotNil(place)
        XCTAssertTrue(place?.name.localizedCaseInsensitiveContains("Attaboy") ?? false, "got \(place?.name ?? "nil")")
        print("LIVE share: \(place?.name ?? "-") @ \(place?.address ?? "-") cat \(place?.category.rawValue ?? "-")")
    }
}

@MainActor
final class BackupTests: XCTestCase {
    var folder: URL!
    var defaults: UserDefaults!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("bk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "crumbs-test-\(UUID().uuidString)")!
    }

    func places(_ n: Int) -> [Place] {
        (0..<n).map { Place(name: "Spot \($0)", address: "", latitude: 40.7 + Double($0) * 0.001, longitude: -73.9, category: .cocktailBar, status: .want) }
    }

    func testPickingAFolderWritesNothingUntilCommitted() async throws {
        let b = Backup(defaults: defaults)
        let pending = try XCTUnwrap(b.prepare(folder: folder))
        XCTAssertFalse(b.isOn)
        b.schedule(places(3))
        let r = await b.write(places(3))
        XCTAssertEqual(r, .off, "no writes before commit")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(Backup.fileName).path))
        if case .missing = await b.readBackup(in: pending) {} else { XCTFail("expected missing") }
        b.commit(pending, knownCount: 0)
        let r2 = await b.write(places(3))
        XCTAssertEqual(r2, .saved)
        let history = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("History").path)
        XCTAssertEqual(history.count, 1)
        if case .found(let f) = await b.readBackup() { XCTAssertEqual(f.places.count, 3) } else { XCTFail() }
    }

    func testShrinkIsHeldAndNotNowStopsAsking() async throws {
        let b = Backup(defaults: defaults)
        b.commit(try XCTUnwrap(b.prepare(folder: folder)), knownCount: 0)
        _ = await b.write(places(10))
        let r = await b.write(places(2))
        XCTAssertEqual(r, .held)
        XCTAssertEqual(b.heldShrink?.backup, 10)
        b.declineHold()
        XCTAssertNil(b.heldShrink)
        _ = await b.write(places(2))
        XCTAssertNil(b.heldShrink, "doesn't re-ask for the same state")
        if case .found(let f) = await b.readBackup() { XCTAssertEqual(f.places.count, 10, "backup untouched") } else { XCTFail() }
        let forced = await b.write(places(2), force: true)
        XCTAssertEqual(forced, .saved)
    }

    func testPreserveCurrentIsNeverPruned() async throws {
        let b = Backup(defaults: defaults)
        b.commit(try XCTUnwrap(b.prepare(folder: folder)), knownCount: 0)
        _ = await b.write(places(7))
        await b.preserveCurrent(reason: "restore")
        // Fake 20 old daily files to force pruning.
        let hist = folder.appendingPathComponent("History")
        for d in 1...20 { try Data("{}".utf8).write(to: hist.appendingPathComponent(String(format: "Crumbs-2025-01-%02d.json", d))) }
        _ = await b.write(places(7))
        let names = try FileManager.default.contentsOfDirectory(atPath: hist.path)
        XCTAssertTrue(names.contains { $0.contains("-before-restore-") }, "safety copy kept")
        XCTAssertEqual(names.filter { $0.count == "Crumbs-2026-12-24.json".count }.count, Backup.historyDays)
        let copies = await b.history()
        XCTAssertTrue(copies.contains { $0.label.contains("before restore") && $0.file.places.count == 7 })
    }
}

@MainActor
final class StoreSafetyTests: XCTestCase {
    func testReadOnlyRefusesEveryMutation() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        SharedStorage.rootOverride = dir
        defer { SharedStorage.rootOverride = nil }
        try Data(#"[{"name":"A","latitude":40.7,"longitude":-73.9},{"bad":1}]"#.utf8).write(to: SharedStorage.placesFile)
        let s = PlaceStore()
        XCTAssertTrue(s.readOnly)
        let a = s.places[0]
        XCTAssertFalse(s.delete(a.id))
        XCTAssertNotNil(s.place(id: a.id), "screen didn't change")
        XCTAssertFalse(s.patch(a.id) { $0.notes = "x" })
        XCTAssertEqual(s.place(id: a.id)?.notes, "")
    }
}
