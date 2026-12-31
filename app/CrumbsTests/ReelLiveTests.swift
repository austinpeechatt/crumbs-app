import XCTest
@testable import Crumbs

/// Hits real TikTok pages. Skipped unless the scheme/env sets CRUMBS_LIVE=1
/// (TEST_RUNNER_CRUMBS_LIVE=1 on the xcodebuild command line).
final class ReelLiveTests: XCTestCase {
    private func run(_ link: String) async throws -> (ReelInfo, [String]) {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CRUMBS_LIVE"] == "1", "live network test")
        let fetched = await ReelImport.fetch(URL(string: link)!, sharedText: nil)
        let info = try XCTUnwrap(fetched)
        let candidates = await ReelImport.allCandidates(from: info)
        let places = await ReelImport.match(candidates)
        print("LIVE \(link)\n  caption: \(info.caption.prefix(160))\n  author: \(info.author ?? "-") tagged: \(info.taggedName ?? "-")\n  candidates: \(candidates.map(\.name))\n  places: \(places.map { "\($0.name) | \($0.address)" })")
        return (info, places.map(\.name))
    }

    func testPinnedAddress() async throws {
        let (_, names) = try await run("https://www.tiktok.com/@thebingbuzz/video/7196124214221360427")
        XCTAssertTrue(names.contains { $0.localizedCaseInsensitiveContains("Joe") }, "\(names)")
    }

    func testListOfThree() async throws {
        let (_, names) = try await run("https://www.tiktok.com/@beli_eats/video/7347897350867782954")
        XCTAssertGreaterThanOrEqual(names.count, 2, "\(names)")
    }

    func testCaptionOnly() async throws {
        _ = try await run("https://www.tiktok.com/@suaveboom/video/7092981651030150446")
    }
}
