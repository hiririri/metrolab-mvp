import XCTest
@testable import MetroLab

final class SegmentStatisticsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_744_000_000)
    let network = Network(stations: ["A", "B", "C", "D"].map { Station(id: $0, name: $0, lat: 0, lon: 0) },
                          edges: [("A","B","1"), ("B","C","1"), ("C","D","1"), ("B","C","2")].flatMap { a, b, line in
        [Edge(a: a, b: b, line: line, seconds: 100), Edge(a: b, b: a, line: line, seconds: 100)]
    })

    func entry(_ stops: [String], _ lines: [String], end: Date? = nil, selected: Int? = 0) -> RideEntry {
        let end = end ?? now
        let p = Point(date: end, lat: 0, lon: 0, accuracy: 10, motion: "")
        let start = Point(date: end.addingTimeInterval(-600), lat: 0, lon: 0, accuracy: 10, motion: "")
        let ride = Ride(start: start, end: p, candidates: [Candidate(stops: stops, lines: lines, error: 0)], confirmed: true)
        return RideEntry(ride: ride, selectedIndex: selected, userConfirmed: false)
    }

    func testCountsAndDirection() {
        let first = entry(["A","B","C","D"], ["1","1","1"])
        let second = entry(["B","C","D"], ["1","1"])
        let reverse = entry(["D","C","B"], ["1","1"])
        let segments = [("A","B"), ("B","C"), ("C","D")].map { SegmentKey(line: "1", a: $0.0, b: $0.1) }
        func counts(_ entries: [RideEntry]) -> [Int] {
            let counts = SegmentStatistics.counts(entries: entries, network: network, period: .all, now: now)
            return segments.map { counts[$0, default: 0] }
        }
        XCTAssertEqual(counts([first, second]), [1,2,2])
        XCTAssertEqual(counts([first, second, reverse, first]), [1,3,3])
        let directed = SegmentStatistics.directedCounts(entries: [first, second, reverse], network: network, period: .all, now: now)
        XCTAssertEqual(directed[DirectedSegmentKey(line: "1", a: "C", b: "D")], 2)
        XCTAssertEqual(directed[DirectedSegmentKey(line: "1", a: "D", b: "C")], 1)
    }

    func testOnlyCompleteValidSelectedPathsCount() {
        let entries = [entry(["A","B","C"], ["1","2"]), entry(["A","B"], ["1"], selected: nil),
                       entry(["A","B","C"], ["1","9"]), entry(["A","B","C"], ["1"]),
                       entry(["A","B"], ["1"], selected: 2), entry(["A","B","A"], ["1","1"])]
        let counts = SegmentStatistics.counts(entries: entries, network: network, period: .all, now: now)
        XCTAssertEqual(counts, [SegmentKey(line: "1", a: "A", b: "B"): 2, SegmentKey(line: "2", a: "B", b: "C"): 1])
    }

    func testRegionalRideCountsAdjacentSegmentsAfterConfirmation() throws {
        let local = network.adding(Network(stations: [], edges: [
            Edge(a: "A", b: "B", line: "RER A", seconds: 100),
            Edge(a: "B", b: "C", line: "RER A", seconds: 80),
            Edge(a: "B", b: "A", line: "RER A", seconds: 100),
            Edge(a: "A", b: "B", line: "T14", seconds: 200)
        ]))
        let rer = try XCTUnwrap(local.directRide(line: "RER A", from: "A", to: "C", arrival: now))
        let tram = try XCTUnwrap(local.directRide(line: "T14", from: "A", to: "B", arrival: now))
        XCTAssertEqual(rer.candidates.first?.stops, ["A", "B", "C"])
        XCTAssertEqual(rer.end.date.timeIntervalSince(rer.start.date), 180)
        XCTAssertNil(local.directRide(line: "T14", from: "B", to: "A", arrival: now))
        let rides = [
            RideEntry(ride: rer, selectedIndex: 0, userConfirmed: true),
            RideEntry(ride: tram, selectedIndex: 0, userConfirmed: true),
            entry(["A", "B"], ["T14"], selected: nil)
        ]
        let counts = SegmentStatistics.counts(entries: rides, network: local, period: .month, now: now)
        XCTAssertEqual(counts[SegmentKey(line: "RER A", a: "A", b: "B")], 1)
        XCTAssertEqual(counts[SegmentKey(line: "RER A", a: "B", b: "C")], 1)
        XCTAssertEqual(counts[SegmentKey(line: "T14", a: "A", b: "B")], 1)
        XCTAssertNil(counts[SegmentKey(line: "1", a: "A", b: "B")])
    }

    func testSpringTimeChangeAndParisMidnightUseEndDate() throws {
        let formatter = ISO8601DateFormatter()
        func date(_ string: String) throws -> Date { try XCTUnwrap(formatter.date(from: string)) }
        let now = try date("2026-04-04T20:00:00Z")
        let midnight = try date("2026-03-28T23:00:00Z")
        let rides = [entry(["A","B"], ["1"], end: midnight),
                     entry(["A","B"], ["1"], end: midnight.addingTimeInterval(-1))]
        XCTAssertEqual(SegmentStatistics.counts(entries: rides, network: network, period: .week, now: now).values.first, 1)
        XCTAssertEqual(SegmentStatistics.counts(entries: rides, network: network, period: .month, now: now).values.first, 2)
    }
}
