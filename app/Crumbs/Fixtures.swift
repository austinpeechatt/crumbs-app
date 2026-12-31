import Foundation

/// Launch arguments for screenshots. Always empty outside Debug builds.
enum DebugArgs {
    static var all: [String] {
        #if DEBUG
        ProcessInfo.processInfo.arguments
        #else
        []
        #endif
    }
    static func has(_ arg: String) -> Bool { all.contains(arg) }
}

#if DEBUG
/// Simulator-only sample data (`-CrumbsFixtures`). Never touches the real log.
enum Fixtures {
    static var places: [Place] {
        let cal = Calendar.current
        func daysAgo(_ n: Int) -> Date { cal.date(byAdding: .day, value: -n, to: Date())! }
        func g(_ r: Double, _ c: Int, _ p: PriceTier?) -> GoogleInfo {
            GoogleInfo(placeId: "fixture-\(c)", rating: r, ratingCount: c, priceLevel: p, photoName: nil, mapsURI: nil, fetchedAt: Date())
        }
        return [
            Place(name: "Gotham Burger Social Club", address: "131 Essex St", latitude: 40.72075, longitude: -73.98759,
                  category: .restaurant, status: .been, rating: 4.5, price: .cheap, notes: "Smash double + fries. Go hungry.",
                  favorite: true, visitedAt: daysAgo(6), google: g(4.6, 2341, .medium)),
            Place(name: "Attaboy", address: "134 Eldridge St", latitude: 40.71918, longitude: -73.99135,
                  category: .cocktailBar, status: .been, rating: 4.0, price: .pricey, notes: "No menu, tell them what you like.",
                  visitedAt: daysAgo(9), google: g(4.7, 1260, .pricey)),
            Place(name: "Win Son Bakery", address: "164 Graham Ave, Brooklyn", latitude: 40.70988, longitude: -73.94414,
                  category: .dessert, status: .been, rating: 3.5, price: .cheap,
                  visitedAt: daysAgo(15), google: g(4.5, 980, .cheap)),
            Place(name: "Devoción", address: "69 Grand St, Brooklyn", latitude: 40.71614, longitude: -73.96484,
                  category: .coffee, status: .been, rating: 5.0, price: .medium, notes: "Best room in the city to work from.",
                  favorite: true, visitedAt: daysAgo(30), google: g(4.6, 3120, .medium)),
            Place(name: "Joe's Pizza", address: "7 Carmine St", latitude: 40.73055, longitude: -74.00217,
                  category: .restaurant, status: .been, rating: 2.5, price: .cheap,
                  visitedAt: daysAgo(34), google: g(4.5, 18200, .cheap)),
            Place(name: "Le Dive", address: "37 Canal St", latitude: 40.71461, longitude: -73.99016,
                  category: .cocktailBar, status: .want, notes: "Sam said go at sunset", google: g(4.3, 910, .medium)),
            Place(name: "Lucali", address: "575 Henry St, Brooklyn", latitude: 40.68181, longitude: -74.00003,
                  category: .restaurant, status: .want, notes: "Cash only, line up by 5", favorite: true, google: g(4.6, 2900, .medium)),
            Place(name: "Thai Diner", address: "186 Mott St", latitude: 40.72018, longitude: -73.99577,
                  category: .restaurant, status: .want, google: g(4.5, 2400, .medium)),
            Place(name: "Librae Bakery", address: "35 Cooper Sq", latitude: 40.72748, longitude: -73.99166,
                  category: .dessert, status: .want, google: g(4.6, 870, .cheap)),
            Place(name: "Kisa", address: "205 Allen St", latitude: 40.72210, longitude: -73.98903,
                  category: .restaurant, status: .want, notes: "From the TikTok", google: g(4.7, 640, .medium)),
        ]
    }

    static var notes: [Note] {
        var a = Note(body: "Stars on the share sheet feel small", kind: .edit, now: Date().addingTimeInterval(-86400 * 2))
        a.done = true; a.shipped = "3"; a.reply = "Made them bigger in build 3"
        let b = Note(body: "Add a widget with the closest want-to-go spot", kind: .note, now: Date().addingTimeInterval(-3600 * 5))
        let c = Note(body: "Map jumped back to my location after I panned", kind: .bug, now: Date().addingTimeInterval(-600))
        return [a, b, c]
    }
}
#else
/// Release builds carry no sample data.
enum Fixtures {
    static var places: [Place] { [] }
    static var notes: [Note] { [] }
}
#endif
