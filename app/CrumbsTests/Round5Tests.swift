import XCTest
import CoreLocation
@testable import Crumbs

final class ReelImportTests: XCTestCase {
    func testDetectsTikTokAndInstagramLinks() {
        XCTAssertEqual(ReelImport.platform(of: URL(string: "https://vm.tiktok.com/ZMabc123/")!), .tiktok)
        XCTAssertEqual(ReelImport.platform(of: URL(string: "https://www.tiktok.com/@eats/video/123")!), .tiktok)
        XCTAssertEqual(ReelImport.platform(of: URL(string: "https://www.instagram.com/reel/DCr1xYf/?igsh=x")!), .instagram)
        XCTAssertNil(ReelImport.platform(of: URL(string: "https://maps.app.goo.gl/abc")!))
        XCTAssertNil(ReelImport.platform(of: URL(string: "https://nottiktok.com/x")!))
        XCTAssertNil(ReelImport.platform(of: URL(string: "https://tiktok.com.evil.io/x")!))
        let fromText = ReelImport.reelURL(text: "omg go here https://www.tiktok.com/t/ZT8abc/ 😍", url: nil)
        XCTAssertEqual(fromText?.host, "www.tiktok.com")
        XCTAssertNil(ReelImport.reelURL(text: "Joe's Pizza https://maps.app.goo.gl/x", url: nil))
    }

    func testTikTokPageGivesCaptionAuthorAndTaggedPlace() {
        let json = #"{"__DEFAULT_SCOPE__":{"webapp.video-detail":{"itemInfo":{"itemStruct":{"desc":"best slice in the city 🍕 #nyc","author":{"uniqueId":"slicequest"},"poi":{"name":"Joe's Pizza","address":"7 Carmine St","city":"New York"}}}}}}"#
        let html = #"<html><script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">"# + json + "</script></html>"
        var info = ReelInfo(platform: .tiktok, url: URL(string: "https://www.tiktok.com/@slicequest/video/1")!)
        ReelImport.apply(tiktokHTML: html, to: &info)
        XCTAssertEqual(info.caption, "best slice in the city 🍕 #nyc")
        XCTAssertEqual(info.author, "slicequest")
        XCTAssertEqual(info.taggedName, "Joe's Pizza")
        XCTAssertEqual(info.taggedAddress, "7 Carmine St, New York")
        let c = ReelImport.candidates(from: info)
        XCTAssertEqual(c.first, ReelCandidate(name: "Joe's Pizza", source: .tagged, address: "7 Carmine St, New York"))
        XCTAssertEqual(info.sourceNote, "Saw it on TikTok (@slicequest)")
    }

    func testInstagramPreviewGivesCaptionAndAuthor() {
        let html = """
        <meta property="og:title" content="NYC Eats on Instagram: &quot;📍 Lucali &#x2014; worth the wait&quot;" />
        <meta property="og:description" content="12K likes, 80 comments - nyceats on December 1, 2026: &quot;📍 Lucali&quot;" />
        """
        var info = ReelInfo(platform: .instagram, url: URL(string: "https://www.instagram.com/reel/x/")!)
        ReelImport.apply(instagramHTML: html, to: &info)
        XCTAssertEqual(info.caption, "📍 Lucali — worth the wait")
        XCTAssertEqual(info.author, "nyceats")
        XCTAssertEqual(ReelImport.candidates(from: info).map(\.name), ["Lucali"])
    }

    func testInstagramLoginWallGivesNothing() {
        var info = ReelInfo(platform: .instagram, url: URL(string: "https://www.instagram.com/reel/x/")!)
        ReelImport.apply(instagramHTML: #"<meta property="og:title" content="Instagram" />"#, to: &info)
        XCTAssertEqual(info.caption, "")
        XCTAssertTrue(ReelImport.candidates(from: info).isEmpty)
    }

    func testCaptionPinsListsAndHandles() {
        let caption = """
        3 spots you NEED to try in the LES 🔥
        1. Scarr's Pizza - the $4 slice
        2) Wu's Wonton King: go with a group
        📍: Kiki's, 130 Division St
        shoutout @dhamakanyc and @slicequest
        Follow for more NYC eats
        """
        let info = ReelInfo(platform: .tiktok, url: URL(string: "https://www.tiktok.com/@slicequest/video/1")!,
                            caption: caption, author: "slicequest")
        let names = ReelImport.candidates(from: info).map(\.name)
        XCTAssertEqual(Array(names.prefix(3)), ["Kiki's", "Scarr's Pizza", "Wu's Wonton King"])
        XCTAssertTrue(names.contains("dhamaka"))
        XCTAssertFalse(names.contains { $0.contains("slicequest") }, "the creator isn't a place")
        XCTAssertFalse(names.contains { $0.lowercased().contains("follow") })
    }

    func testRealCaptionShapes() {
        // Beli: one pin, a comma list with neighborhoods in parentheses, a neighborhood tag.
        var beli = ReelInfo(platform: .tiktok, url: URL(string: "https://www.tiktok.com/@beli_eats/video/1")!,
                            caption: "Part 2 of our top slice shops in Manhattan: numbers 6 through 4 📍 Joe’s Pizza (West Village, etc.), Sal & Carmine (Upper West Side), Scarr’s (Lower East Side) #nycpizza #newyorkpizza",
                            author: "beli_eats")
        beli.taggedName = "New York"
        XCTAssertEqual(ReelImport.candidates(from: beli).map(\.name), ["Joe’s Pizza", "Sal & Carmine", "Scarr’s"])

        // A pin with the street address in parentheses, a pizza emoji before hashtags.
        var bing = ReelInfo(platform: .tiktok, url: URL(string: "https://www.tiktok.com/@b/video/1")!,
                            caption: "Most iconic pizza spot in NYC?  📍 Joe's Pizza (7 Carmine St, New York, NY 10014) $4 cheese slice 🍕 #nycpizza #joespizza")
        bing.taggedName = "West Village"
        let c = ReelImport.candidates(from: bing)
        XCTAssertEqual(c.map(\.name), ["Joe's Pizza"])
        XCTAssertEqual(c.first?.address, "7 Carmine St")
    }

    func testCleanName() {
        XCTAssertNil(ReelImport.cleanName(" #nycpizza #joespizza"))
        XCTAssertEqual(ReelImport.cleanName(" Joe's Pizza – Carmine St"), "Joe's Pizza")
        XCTAssertEqual(ReelImport.cleanName(": Lucali, Brooklyn"), "Lucali")
        XCTAssertEqual(ReelImport.cleanName("Katz's Delicatessen 🥪🔥"), "Katz's Delicatessen")
        XCTAssertEqual(ReelImport.cleanName("Joe's Pizza in the West Village"), "Joe's Pizza")
        XCTAssertNil(ReelImport.cleanName("NYC"))
        XCTAssertNil(ReelImport.cleanName("link in bio"))
        XCTAssertNil(ReelImport.cleanName("this is a whole sentence about how good the food was"))
    }

    func testHandles() {
        XCTAssertEqual(ReelImport.nameFromHandle("lucali_bk"), "lucali")
        XCTAssertEqual(ReelImport.nameFromHandle("joes.pizza.nyc"), "joes pizza")
        XCTAssertNil(ReelImport.nameFromHandle("nycfoodie"))
        XCTAssertNil(ReelImport.nameFromHandle("12"))
    }

    func testModelNamesMustAppearInCaption() {
        let caption = "Dinner at Via Carota then drinks at Dante"
        XCTAssertEqual(ReelImport.keepGrounded(["Via Carota", "Dante", "Carbone"], in: caption), ["Via Carota", "Dante"])
    }

    func testEntities() {
        XCTAssertEqual(ReelImport.decodeEntities("Tom &amp; Jerry&#039;s &#128205; &#x1F355;"), "Tom & Jerry's 📍 🍕")
        XCTAssertEqual(ReelImport.decodeEntities("&amp;quot;"), "&quot;", "decode once, not twice")
    }

    func testInstagramTrackingStripped() {
        let u = ReelImport.cleanInstagram(URL(string: "https://www.instagram.com/reel/ABC/?igsh=MTN&utm_source=ig")!)
        XCTAssertEqual(u.absoluteString, "https://www.instagram.com/reel/ABC/")
    }
}

final class SurpriseTests: XCTestCase {
    private let here = CLLocation(latitude: 40.7185, longitude: -73.9880)   // LES

    private func place(_ name: String, _ lat: Double, _ lon: Double, _ cat: PlaceCategory = .restaurant) -> Place {
        Place(name: name, address: "", latitude: lat, longitude: lon, category: cat, status: .want)
    }

    func testPicksWalkableFirst() {
        let near = place("Near", 40.7200, -73.9870)        // ~200 m
        let far = place("Far", 40.7580, -73.9855)          // Midtown, ~4.4 km
        var rng = SystemRandomNumberGenerator()
        let pick = Surprise.pick(from: [near, far], near: here, category: nil, using: &rng)
        XCTAssertEqual(pick.places.map(\.name), ["Near"])
        XCTAssertEqual(pick.radius, 1_600)
    }

    func testFallsBackToWiderRingAndFiltersCategory() {
        let bar = place("Bar", 40.7580, -73.9855, .cocktailBar)
        let food = place("Food", 40.7200, -73.9870)
        var rng = SystemRandomNumberGenerator()
        let pick = Surprise.pick(from: [bar, food], near: here, category: .cocktailBar, using: &rng)
        XCTAssertEqual(pick.places.map(\.name), ["Bar"])
        XCTAssertEqual(pick.radius, 10_000)
        XCTAssertTrue(Surprise.pick(from: [food], near: here, category: .coffee, using: &rng).places.isEmpty)
    }

    func testAtMostTwoAndShuffleAvoidsLastPick() {
        let spots = (0..<4).map { place("S\($0)", 40.7186 + Double($0) * 0.0005, -73.9880) }
        var rng = SystemRandomNumberGenerator()
        let first = Surprise.pick(from: spots, near: here, category: nil, using: &rng)
        XCTAssertEqual(first.places.count, 2)
        let second = Surprise.pick(from: spots, near: here, category: nil, avoid: Set(first.places.map(\.id)), using: &rng)
        XCTAssertTrue(Set(second.places.map(\.id)).isDisjoint(with: first.places.map(\.id)))
    }

    func testTravelText() {
        XCTAssertEqual(Surprise.travel(400), "5 min walk")
        XCTAssertEqual(Surprise.travel(10), "1 min walk")
        XCTAssertFalse(Surprise.travel(5000).contains("walk"))
    }
}

final class WhatsNewTests: XCTestCase {
    private let notes: [Int: [WhatsNew.Item]] = [
        3: [.init(symbol: "a", text: "three")],
        4: [.init(symbol: "b", text: "four")],
    ]

    func testDecide() {
        XCTAssertEqual(WhatsNew.decide(current: 4, lastSeen: nil, hasData: true, hasContent: true), .show)
        XCTAssertEqual(WhatsNew.decide(current: 4, lastSeen: nil, hasData: false, hasContent: true), .markSeenQuietly, "brand-new install")
        XCTAssertEqual(WhatsNew.decide(current: 4, lastSeen: 4, hasData: true, hasContent: true), .nothing, "once per build")
        XCTAssertEqual(WhatsNew.decide(current: 5, lastSeen: 4, hasData: true, hasContent: false), .markSeenQuietly)
        XCTAssertEqual(WhatsNew.decide(current: 0, lastSeen: nil, hasData: true, hasContent: true), .nothing)
    }

    func testSkippedBuildsAreIncludedNewestFirst() {
        XCTAssertEqual(WhatsNew.items(since: 2, upTo: 4, in: notes).map(\.text), ["four", "three"])
        XCTAssertEqual(WhatsNew.items(since: nil, upTo: 4, in: notes).map(\.text), ["four"])
    }

    func testShippedNotes() {
        var a = Note(body: "Fix gear overlap", kind: .bug); a.shipped = "4"
        var b = Note(body: "Old one", kind: .edit); b.shipped = "build 3"
        var c = Note(body: "Not yet", kind: .note); c.shipped = nil
        let got = WhatsNew.shippedNotes([a, b, c], since: 3, upTo: 4)
        XCTAssertEqual(got.map(\.body), ["Fix gear overlap"])
        XCTAssertEqual(WhatsNew.shippedBuild("build 12"), 12)
        XCTAssertEqual(WhatsNew.shippedNotes([a, b, c], since: 2, upTo: 4).count, 2)
    }

    /// When you raise CURRENT_PROJECT_VERSION past 1, add that build's lines to WhatsNew.notes.
    func testThisBuildHasNotes() {
        let current = WhatsNew.currentBuild
        guard current > 1 else { return }
        XCTAssertFalse(WhatsNew.items(since: current - 1, upTo: current).isEmpty,
                       "build \(current) must ship with What's new lines")
    }
}

final class Round5FixTests: XCTestCase {
    func testCraftedCoordinatesAreDropped() {
        let bad = ShareLinkParser.parse(URL(string: "https://www.google.com/maps/place/X/@95,250,17z")!)
        XCTAssertFalse(bad.hasCoordinate)
        let bad2 = ShareLinkParser.parse(URL(string: "https://www.google.com/maps/place/X/data=!3d999!4d999")!)
        XCTAssertFalse(bad2.hasCoordinate)
        let good = ShareLinkParser.parse(URL(string: "https://www.google.com/maps/place/X/@40.71,-73.98,17z")!)
        XCTAssertTrue(good.hasCoordinate)
        let json = #"[{"name":"Bad","latitude":95,"longitude":250},{"name":"Ok","latitude":40.7,"longitude":-73.9}]"#
        let lossy = try! SharedStorage.decoder.decode(LossyPlaces.self, from: Data(json.utf8))
        XCTAssertEqual(lossy.places.map(\.name), ["Ok"])
        XCTAssertEqual(lossy.dropped, 1)
    }

    func testSourceLineStaysOffTheCard() {
        XCTAssertTrue(ReelInfo.isSourceNote("Saw it on TikTok (@slicequest)"))
        XCTAssertFalse(ReelInfo.isSourceNote("Saw it on a menu, get the vodka slice"))
        XCTAssertNil(ShareCard.cardNote("Saw it on Instagram (@x)"))
        XCTAssertEqual(ShareCard.cardNote("Saw it on TikTok (@x)\n\nGet the grandma slice"), "Get the grandma slice")
    }

    func testTikTokTrackingStripped() {
        let u = ReelImport.cleanTikTok(URL(string: "https://www.tiktok.com/@a/video/1?_t=8abc&_r=1&share_item_id=9")!)
        XCTAssertEqual(u.absoluteString, "https://www.tiktok.com/@a/video/1")
    }

    func testRulesStillReturnWhenModelIsSlow() async {
        let info = ReelInfo(platform: .tiktok, url: URL(string: "https://www.tiktok.com/@a/video/1")!, caption: "📍 Lucali")
        let c = await ReelImport.allCandidates(from: info, modelTimeout: .milliseconds(1))
        XCTAssertEqual(c.first?.name, "Lucali")
    }
}

final class Build5Tests: XCTestCase {
    func testQuotaAndOutagesNeverCountAgainstASpot() {
        XCTAssertEqual(Enricher.Outcome.of(status: 429), .pause)
        XCTAssertEqual(Enricher.Outcome.of(status: 503), .pause)
        XCTAssertEqual(Enricher.Outcome.of(status: 403), .stop)
        XCTAssertEqual(Enricher.Outcome.of(status: 401), .stop)
        XCTAssertEqual(Enricher.Outcome.of(status: 400), .strike)
    }

    func testBackupValuesAreSanitized() throws {
        let json = #"[{"name":"A","latitude":40.7,"longitude":-73.9,"rating":-1},{"name":"B","latitude":40.7,"longitude":-73.9,"rating":9.3},{"name":"C","latitude":40.7,"longitude":-73.9,"rating":3.7}]"#
        let places = try SharedStorage.decoder.decode(LossyPlaces.self, from: Data(json.utf8)).places
        XCTAssertNil(places[0].rating)
        XCTAssertEqual(places[1].rating, 5)
        XCTAssertEqual(places[2].rating, 3.5)
        XCTAssertNil(GooglePlaces.safeID("../../evil"))
        XCTAssertNil(GooglePlaces.safeID(""))
        XCTAssertEqual(GooglePlaces.safeID("ChIJ-abc_123"), "ChIJ-abc_123")
        XCTAssertTrue(GooglePlaces.isPhotoName("places/ChIJabc/photos/AUc7tXyz-_"))
        XCTAssertFalse(GooglePlaces.isPhotoName("places/x/photos/y?key=1"))
        XCTAssertFalse(GooglePlaces.isPhotoName("../media"))
    }

    func testGoogleListingOnlyOpensGoogle() {
        var p = Place(name: "X", address: "", latitude: 40.7, longitude: -73.9, category: .place, status: .want)
        p.google = GoogleInfo(placeId: "id", fetchedAt: Date())
        p.google?.mapsURI = "javascript:alert(1)"
        XCTAssertEqual(Directions.googleListing(p).host, "www.google.com")
        p.google?.mapsURI = "https://google.com.evil.io/x"
        XCTAssertEqual(Directions.googleListing(p).host, "www.google.com")
        XCTAssertTrue(Directions.googleListing(p).absoluteString.hasPrefix("https://www.google.com/maps/search/"))
        p.google?.mapsURI = "https://maps.google.com/?cid=1"
        XCTAssertEqual(Directions.googleListing(p).absoluteString, "https://maps.google.com/?cid=1")
    }

    func testMapsHostsAreExact() {
        XCTAssertTrue(ShortLinkResolver.isMapsHost(URL(string: "https://maps.app.goo.gl/x")!))
        XCTAssertTrue(ShortLinkResolver.isMapsHost(URL(string: "https://www.google.com/maps")!))
        XCTAssertFalse(ShortLinkResolver.isMapsHost(URL(string: "https://google.com.evil.io/")!))
        XCTAssertFalse(ShortLinkResolver.isMapsHost(URL(string: "https://evilgoo.gl/")!))
        XCTAssertNil(ShareLinkParser.parse(URL(string: "https://google.evil.com/maps/place/Fake/@40.7,-73.9,17z")!).name)
        XCTAssertEqual(ShareLinkParser.parse(URL(string: "https://www.google.co.uk/maps/place/Lucali/@40.68,-73.99,17z")!).name, "Lucali")
    }

    func testCSVStopsAtTheCap() {
        var text = "Title,URL\n"
        for i in 0..<(ImportParser.maxRows + 500) { text += "Spot \(i),\n" }
        XCTAssertEqual(ImportParser.takeoutCSV(text).count, ImportParser.maxRows)
        XCTAssertEqual(ImportParser.csvRows("a\nb\nc\nd\n", maxRows: 2).count, 2)
    }

    @MainActor func testLocalCopyBeforeRestore() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        SharedStorage.rootOverride = tmp
        defer { SharedStorage.rootOverride = nil; try? FileManager.default.removeItem(at: tmp) }
        let store = PlaceStore(load: false)
        store.replaceAll([Place(name: "Mine", address: "", latitude: 40.7, longitude: -73.9, category: .place, status: .been)])
        for i in 0..<7 { store.saveLocalCopy(reason: "t", now: Date(timeIntervalSince1970: Double(1000 + i))) }
        let files = try FileManager.default.contentsOfDirectory(at: tmp.appendingPathComponent("before-restore"), includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 5, "newest 5 kept")
        let newest = files.sorted { $0.lastPathComponent > $1.lastPathComponent }[0]
        let saved = try SharedStorage.decoder.decode([Place].self, from: Data(contentsOf: newest))
        XCTAssertEqual(saved.map(\.name), ["Mine"])
    }

}
