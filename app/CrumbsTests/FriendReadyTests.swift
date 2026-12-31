import XCTest
@testable import Crumbs

final class OnboardingRuleTests: XCTestCase {
    private func show(_ args: [String] = [], env: [String: String] = [:], count: Int = 0,
                      readOnly: Bool = false, seen: Bool = false) -> Bool {
        Onboarding.shouldShow(arguments: ["Crumbs"] + args, environment: env,
                              placeCount: count, readOnly: readOnly, seen: seen)
    }

    func testShowsOnFirstLaunchWithEmptyMap() { XCTAssertTrue(show()) }
    func testNeverShowsOnceSeen() { XCTAssertFalse(show(seen: true)) }
    func testNeverShowsWhenThereAreSpots() { XCTAssertFalse(show(count: 3)) }
    func testNeverShowsOverRecovery() { XCTAssertFalse(show(readOnly: true)) }
    func testSkippedUnderFixturesAndScreenshotArgs() {
        XCTAssertFalse(show(["-CrumbsFixtures"]))
        XCTAssertFalse(show(["-CrumbsImport"]))
        XCTAssertFalse(show(["-CrumbsTab", "notes"]))
    }
    func testSkippedUnderTests() { XCTAssertFalse(show(env: ["XCTestConfigurationFilePath": "/x"])) }
    func testForceArgWinsEverything() {
        XCTAssertTrue(show(["-CrumbsFixtures", "-CrumbsOnboarding"], env: ["XCTestConfigurationFilePath": "/x"],
                           count: 9, readOnly: false, seen: true))
    }
    func testStartPage() {
        XCTAssertEqual(Onboarding.startPage(arguments: ["Crumbs", "-CrumbsOnboarding"]), 0)
        XCTAssertEqual(Onboarding.startPage(arguments: ["Crumbs", "-CrumbsOnboarding", "3"]), 2)
        XCTAssertEqual(Onboarding.startPage(arguments: ["Crumbs", "-CrumbsOnboarding", "9"]), 2)
        XCTAssertEqual(Onboarding.startPage(arguments: ["Crumbs", "-CrumbsOnboarding", "0"]), 0)
        XCTAssertEqual(Onboarding.startPage(arguments: ["Crumbs"]), 0)
    }
}

final class GoogleKeySafetyTests: XCTestCase {
    func testHeaderIsTheMainAppIDEvenFromTheShareExtension() {
        var req = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchText")!)
        GoogleKeySafety.sign(&req)
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Ios-Bundle-Identifier"), GoogleKeySafety.appBundleID)
        // The share extension's own id would be rejected by a key restricted to the app.
        XCTAssertFalse(GoogleKeySafety.appBundleID.hasSuffix(".share"))
    }

    func testAppBundleIDMatchesTheBuiltApp() {
        // The test host IS the main app: if the bundle id ever changes, this catches the stale constant.
        XCTAssertEqual(Bundle.main.bundleIdentifier, GoogleKeySafety.appBundleID)
    }

    func testAppGroupComesFromTheConfig() {
        XCTAssertFalse(AppConfig.appGroup.contains("$("))
        XCTAssertTrue(AppConfig.appGroup.hasPrefix("group."))
    }
}

final class NoteShareTests: XCTestCase {
    func testSingleNoteText() {
        let n = Note(body: "  Stars are too small \n", kind: .edit)
        XCTAssertEqual(NoteShare.text(for: n, build: "1.0 (4)"), "Crumbs edit: Stars are too small\n\n(Crumbs build 1.0 (4))")
        XCTAssertEqual(NoteShare.text(for: n, build: nil), "Crumbs edit: Stars are too small")
    }

    func testSeveralNotesAreNumberedAndBlanksDropped() {
        let notes = [Note(body: "Map is slow", kind: .bug), Note(body: "   ", kind: .note), Note(body: "Add bars filter", kind: .note)]
        let text = NoteShare.text(for: notes, build: nil)
        XCTAssertEqual(text, "Crumbs feedback (2 notes):\n\n1. [Bug] Map is slow\n2. [Idea] Add bars filter")
    }

    func testNothingToSend() {
        XCTAssertEqual(NoteShare.text(for: [Note](), build: "1"), "")
    }
}
