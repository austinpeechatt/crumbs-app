import XCTest
@testable import Crumbs

@MainActor
final class Round6Tests: XCTestCase {
    private func decode(_ json: String) throws -> [Place] {
        try SharedStorage.decoder.decode([Place].self, from: Data(json.utf8))
    }

    /// Files saved by builds 1–5 used "bar" and "bakery". They must load as real categories,
    /// never fall through to Place.
    func testOldCategoriesLoad() throws {
        let places = try decode("""
        [{"name":"Old Bar","latitude":40.72,"longitude":-73.99,"category":"bar","status":"been"},
         {"name":"Old Bakery","latitude":40.72,"longitude":-73.99,"category":"bakery","status":"want"},
         {"name":"Future","latitude":40.72,"longitude":-73.99,"category":"spaceport","status":"want"}]
        """)
        XCTAssertEqual(places.map(\.category), [.cocktailBar, .dessert, .place])
    }

    func testNewCategoriesRoundTrip() throws {
        for c in PlaceCategory.allCases {
            let p = Place(name: "X", address: "", latitude: 40.7, longitude: -73.9, category: c, status: .want)
            let back = try SharedStorage.decoder.decode(Place.self, from: SharedStorage.encoder.encode(p))
            XCTAssertEqual(back.category, c)
        }
        XCTAssertNil(PlaceCategory(rawValue: "bar"), "no category may reuse an old raw value")
        XCTAssertNil(PlaceCategory(rawValue: "bakery"))
    }

    func testOldBarsSortIntoDiveOrCocktail() throws {
        var places = try decode("""
        [{"name":"Corner Tap's","latitude":40.72,"longitude":-73.99,"category":"bar","status":"been"},
         {"name":"Velvet Room","latitude":40.72,"longitude":-73.98,"category":"bar","status":"been"},
         {"name":"Grand Diner","latitude":40.72,"longitude":-73.98,"category":"restaurant","status":"been"}]
        """)
        XCTAssertEqual(PlaceStore.sortLegacyBars(&places, dives: ["Corner Tap’s"]), 1)
        XCTAssertEqual(places.map(\.category), [.diveBar, .cocktailBar, .restaurant])
        XCTAssertFalse(places.contains(where: \.legacyBar))
    }

    /// A known dive you changed to cocktail in build 6+ stays cocktail, even after a restore.
    func testYourOwnBarChoiceIsNeverFlipped() throws {
        var mine = Place(name: "Corner Tap's", address: "", latitude: 40.72, longitude: -73.99, category: .cocktailBar, status: .been)
        mine.category = .cocktailBar
        var restored = try decode(String(decoding: SharedStorage.encoder.encode([mine]), as: UTF8.self))
        PlaceStore.sortLegacyBars(&restored, dives: ["Corner Tap's"])
        XCTAssertEqual(restored.first?.category, .cocktailBar)
    }

    /// Restoring a backup from an older build turns plain "bar" into a real category,
    /// and saves it under the new name.
    func testRestoringAnOldBackupUpgradesBars() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("r6-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        SharedStorage.rootOverride = root
        defer { SharedStorage.rootOverride = nil; try? FileManager.default.removeItem(at: root) }
        let old = try SharedStorage.decoder.decode(BackupFile.self, from: Data("""
        {"savedAt":"2026-12-20T00:00:00Z","places":[
          {"name":"Old Anchor","latitude":40.72,"longitude":-73.99,"category":"bar","status":"been"}]}
        """.utf8))
        let store = PlaceStore(load: false)
        XCTAssertTrue(store.replaceAll(old.places))
        XCTAssertEqual(store.places.first?.category, .cocktailBar)
        let saved = try String(contentsOf: SharedStorage.placesFile, encoding: .utf8)
        XCTAssertTrue(saved.contains("cocktail_bar"))
        XCTAssertFalse(saved.contains("\"bar\""))
    }

    func testUnknownCategoryIsKeptOnSave() throws {
        let p = try decode("""
        [{"name":"Future","latitude":40.72,"longitude":-73.99,"category":"rooftop","status":"want"}]
        """)[0]
        XCTAssertEqual(p.category, .place)
        let json = String(decoding: try SharedStorage.encoder.encode(p), as: UTF8.self)
        XCTAssertTrue(json.contains("rooftop"))
        var picked = p; picked.category = .museum
        XCTAssertTrue(String(decoding: try SharedStorage.encoder.encode(picked), as: UTF8.self).contains("museum"))
    }

    func testHistorySymbolsExist() {
        for item in WhatsNew.notes.values.flatMap({ $0 }) {
            XCTAssertNotNil(UIImage(systemName: item.symbol), "missing SF Symbol \(item.symbol)")
        }
    }
}
