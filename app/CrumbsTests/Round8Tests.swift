import XCTest
import MapKit
@testable import Crumbs

@MainActor
final class Round8Tests: XCTestCase {
    private func spot(_ name: String, _ d: Double) -> Nearby.Spot {
        let item = MKMapItem(location: CLLocation(latitude: 40.72, longitude: -73.99), address: nil)
        item.name = name
        return Nearby.Spot(id: "\(name)\(d)", item: item, name: name, distance: d, category: .restaurant)
    }

    func testNearbyClosestFirstNoDuplicatesCapped() {
        let input = [spot("Far", 140), spot("Velvet Room", 30), spot("velvet room", 35), spot("Here Spot", 5)]
            + (0..<10).map { spot("Filler \($0)", 100 + Double($0)) }
        let out = Nearby.rank(input)
        XCTAssertEqual(out.first?.name, "Here Spot")
        XCTAssertEqual(out.filter { Place.normalize($0.name) == "velvetroom" }.count, 1)
        XCTAssertEqual(out.count, Nearby.maxResults)
        XCTAssertEqual(out.map(\.distance), out.map(\.distance).sorted())
    }

    func testNearbyDistanceLabel() {
        XCTAssertEqual(Nearby.label(10), "Here")
        XCTAssertEqual(Nearby.label(44), "40 m")
        XCTAssertEqual(Nearby.label(126), "130 m")
    }

    func testNearbySkipsBadLocationFix() async {
        let fuzzy = CLLocation(coordinate: .init(latitude: 40.72, longitude: -73.99), altitude: 0,
                               horizontalAccuracy: 900, verticalAccuracy: -1, timestamp: Date())
        let found = await Nearby.find(around: fuzzy)
        XCTAssertTrue(found.isEmpty)
    }

    func testPinColorsAreTheSmoothFadeAgain() {
        // 3.5 and 4.5 differ, but by a gentle step: the original blend.
        let a = UIColor(Theme.been(rating: 1)), b = UIColor(Theme.been(rating: 5))
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(UIColor(Theme.been(rating: 5)).cgColor.components?.first ?? 0,
                       UIColor(Theme.tomatoVivid).cgColor.components?.first ?? 1, accuracy: 0.02)
    }

}

@MainActor
final class AuditFixTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("audit-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        SharedStorage.rootOverride = root
    }

    override func tearDown() async throws {
        SharedStorage.rootOverride = nil
        try? FileManager.default.removeItem(at: root)
    }

    func testBackupFileReportsUnreadableSpots() throws {
        let partly = try SharedStorage.decoder.decode(BackupFile.self, from: Data("""
        {"savedAt":"2026-12-20T00:00:00Z","places":[
          {"name":"Good","latitude":40.72,"longitude":-73.99},
          {"name":"Bad","latitude":"nope","longitude":-73.99}]}
        """.utf8))
        XCTAssertEqual(partly.places.count, 1)
        XCTAssertEqual(partly.dropped, 1)
        XCTAssertFalse(partly.unreadableSpots)

        let broken = try SharedStorage.decoder.decode(BackupFile.self, from: Data("""
        {"savedAt":"2026-12-20T00:00:00Z","places":"garbage"}
        """.utf8))
        XCTAssertTrue(broken.places.isEmpty)
        XCTAssertTrue(broken.unreadableSpots)
    }

    func testEmptyListIsNeverWrittenWithoutConfirming() async throws {
        let folder = root.appendingPathComponent("icloud", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "audit-\(UUID())")!
        let backup = Backup(defaults: defaults)
        let pending = try XCTUnwrap(backup.prepare(folder: folder))
        backup.commit(pending, knownCount: 0)
        let result = await backup.write([])
        XCTAssertEqual(result, .held)
        XCTAssertNil(backup.heldShrink, "nothing to lose yet, so no question")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(Backup.fileName).path))
    }

    /// "Joe's" and "Joe's Pizza" next door are different spots: combining keeps both.
    func testCombineDoesNotMergeLooseNameMatches() {
        let store = PlaceStore(load: false)
        var mine = Place(name: "Joe's", address: "", latitude: 40.7305, longitude: -74.0021, category: .restaurant, status: .been)
        mine.updatedAt = .distantPast
        store.replaceAll([mine])
        var other = Place(name: "Joe's Pizza", address: "", latitude: 40.7306, longitude: -74.0021, category: .restaurant, status: .been)
        other.updatedAt = Date()
        let r = store.merge([other])
        XCTAssertTrue(r.saved)
        XCTAssertEqual(r.added, 1)
        XCTAssertEqual(Set(store.places.map(\.name)), ["Joe's", "Joe's Pizza"])
        // And a safety copy was kept before combining.
        let copies = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("before-restore").path)) ?? []
        XCTAssertTrue(copies.contains { $0.contains("combine") })
    }

    func testNearbyIgnoresOldOrFuzzyFixes() {
        let now = Date()
        func fix(_ acc: Double, _ age: TimeInterval) -> CLLocation {
            CLLocation(coordinate: .init(latitude: 40.72, longitude: -73.99), altitude: 0,
                       horizontalAccuracy: acc, verticalAccuracy: -1, timestamp: now.addingTimeInterval(-age))
        }
        XCTAssertTrue(Nearby.usable(fix(20, 5), now: now))
        XCTAssertFalse(Nearby.usable(fix(20, 3_600), now: now), "an hour-old fix is from somewhere else")
        XCTAssertFalse(Nearby.usable(fix(500, 5), now: now))
        XCTAssertFalse(Nearby.usable(fix(-1, 5), now: now))
    }
}


final class PublicBuildTwoTests: XCTestCase {
    func testBuildTwoHasNotes() { XCTAssertFalse(WhatsNew.items(since: 1, upTo: 2).isEmpty) }
}
