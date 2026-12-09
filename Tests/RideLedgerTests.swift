import XCTest
@testable import MetroLab

final class RideLedgerTests: XCTestCase {
    func testEditsAndDeletesSurviveReloadAndFailedWritePreservesPublishedState() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("ledger.json")
        let p = Point(date: Date(), lat: 1, lon: 2, accuracy: 10, motion: "")
        let ride = Ride(start: p, end: p, candidates: [Candidate(stops: ["A","B"], lines: ["1"], error: 0)], confirmed: false)
        let ledger = try RideLedger(url: url)
        try ledger.upsert(RideEntry(ride: ride, selectedIndex: nil, userConfirmed: false))
        try ledger.upsert(RideEntry(ride: ride, selectedIndex: 0, userConfirmed: true))
        let reload = try RideLedger(url: url)
        XCTAssertEqual(reload.entries.count, 1)
        XCTAssertEqual(reload.entries.first?.selectedIndex, 0)
        XCTAssertEqual(reload.entries.first?.userConfirmed, true)
        try reload.delete(id: ride.id)
        XCTAssertTrue(try RideLedger(url: url).entries.isEmpty)
        try FileManager.default.removeItem(at: dir)
        XCTAssertThrowsError(try ledger.delete(id: ride.id))
        XCTAssertEqual(ledger.entries.first?.id, ride.id)
    }
}
