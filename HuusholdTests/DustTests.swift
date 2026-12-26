import XCTest

@testable import Huushold

final class DustTests: XCTestCase {
    private func routine(_ room: String, daysAgo: Int?, paused: Bool = false) -> Routine {
        let done = daysAgo.map { Calendar.current.date(byAdding: .day, value: -$0, to: .now)! }
        return Routine(title: "Clean", room: room, owner: "Anna", interval: 10, lastDone: done, paused: paused)
    }

    func testEveryRoomCounts() throws {
        let routines = [
            routine("Kitchen", daysAgo: 0), routine("Bathroom", daysAgo: 5), routine("Bedroom", daysAgo: nil),
            routine("Garden", daysAgo: 90, paused: true),
        ]
        XCTAssertEqual(try XCTUnwrap(routines.freshness), 0.5, accuracy: 0.001)
        XCTAssertNil([Routine]().freshness)
        XCTAssertNil([routine("Garden", daysAgo: 90, paused: true)].freshness)
    }

    func testDustSettlesAsFreshnessRunsDown() {
        XCTAssertEqual(Dust(freshness: nil).amount, 0, "a home without routines isn't dusty")
        XCTAssertEqual(Dust(freshness: 1).amount, 0)
        XCTAssertEqual(Dust(freshness: 0.7).amount, 0)
        XCTAssertEqual(Dust(freshness: 0.5).amount, 1 / 3, accuracy: 0.001)
        XCTAssertEqual(Dust(freshness: 0).amount, 1)
        XCTAssertEqual([0.8, 0.5, 0.35, 0.2, 0].map { Dust(freshness: $0).bunnies }, [0, 0, 1, 2, 3])
        XCTAssertEqual(Dust(freshness: 0.5).cobweb, 0)
        XCTAssertEqual(Dust(freshness: 0).cobweb, 1)
    }
}
