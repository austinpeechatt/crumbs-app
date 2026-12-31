import Foundation
import MapKit

/// Your city. Crumbs ships set up for New York City; to move it, change the values in this
/// one file (see "Change the city" in the README). Everything that searches, imports,
/// matches reels, frames the map or names the city reads from here.
enum City {
    // MARK: Names

    /// Used in sentences: onboarding, the reel reader's instructions.
    static let name = "New York City"
    /// Used in short labels: "Couldn't find this in NYC".
    static let shortName = "NYC"

    // MARK: Where it is

    /// Where the map opens when your location is off or you're out of town.
    static let center = CLLocationCoordinate2D(latitude: 40.7359, longitude: -73.9911)   // Union Square

    /// The whole area searches and imports look in (the five boroughs plus a margin).
    /// The map can't scroll far outside it.
    static let region = MKCoordinateRegion(center: .init(latitude: 40.70, longitude: -73.94),
                                           span: .init(latitudeDelta: 0.55, longitudeDelta: 0.6))

    /// How far from `region.center` a spot can be and still count as "in the city"
    /// (degrees of latitude / longitude). A little bigger than half the region's span.
    static let reachLatitude = 0.3
    static let reachLongitude = 0.35

    /// The neighborhood the Journal / Want to go header map shows before you've saved anything.
    static let emptyMapFocus = CLLocationCoordinate2D(latitude: 40.7308, longitude: -73.9973)   // Washington Square Park

    /// The zoom the main map opens at.
    static let startRegion = MKCoordinateRegion(center: center,
                                                span: .init(latitudeDelta: 0.06, longitudeDelta: 0.05))

    static func contains(_ c: CLLocationCoordinate2D) -> Bool {
        abs(c.latitude - region.center.latitude) < reachLatitude
            && abs(c.longitude - region.center.longitude) < reachLongitude
    }

    // MARK: Words that are places in the city but not spots

    /// The city's own names, boroughs, and how people write them. Never saved as a spot.
    static let cityNames: Set<String> = [
        "new york", "new york city", "nyc", "new york, ny", "manhattan", "brooklyn", "brooklyn, ny",
        "queens", "bronx", "the bronx", "staten island", "united states", "usa",
    ]

    /// Neighborhoods. A TikTok tagged "West Village" is a hint where to look, not a spot.
    static let neighbourhoods: Set<String> = [
        "manhattan", "brooklyn", "queens", "bronx", "the bronx", "staten island", "new york", "new york, ny",
        "lower east side", "east village", "west village", "greenwich village", "soho", "noho", "nolita",
        "tribeca", "chinatown", "little italy", "williamsburg", "greenpoint", "bushwick", "dumbo", "chelsea",
        "midtown", "harlem", "astoria", "long island city", "park slope", "carroll gardens", "cobble hill",
        "upper east side", "upper west side", "financial district", "flatiron", "gramercy", "murray hill",
        "hell's kitchen", "fort greene", "crown heights", "bed-stuy", "red hook", "two bridges", "kips bay",
    ]

    /// Words ignored when comparing two names ("Joe's Pizza NYC" = "Joe's Pizza").
    static let nameNoiseWords: Set<String> = ["nyc", "new", "york"]

    /// Bits creators add to their handles: "lucali_bk" → "lucali", "dhamakanyc" → "dhamaka".
    static let handleNoiseWords: Set<String> = ["nyc", "ny", "bk", "brooklyn", "manhattan", "les"]
    static let handleSuffixes = ["nyc", "bk", "ny"]

    // MARK: Subway / transit lines

    /// Draw transit lines from Resources/subway.json, which `tools/get_subway.sh` builds from
    /// the MTA's own download (it isn't in the repo). With no file, or with this set to false,
    /// the map simply has no lines and the Settings toggle hides. Any city that publishes
    /// GTFS data with shapes works: see "Transit lines" in the README.
    static let hasTransitLines = true
}
