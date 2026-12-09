import XCTest
@testable import MetroLab

final class CaptureTests: XCTestCase {
    func testSessionResetAndFieldGate() throws {
        let url = try XCTUnwrap(networkResources.url(forResource: "demo", withExtension: "json"))
        let demo = try JSONDecoder().decode(Network.self, from: Data(contentsOf: url))
        let ride = try XCTUnwrap(demo.replay(at: Date()))
        var session = CaptureSession()
        XCTAssertNil(session.consume(ride.start, network: demo))
        session.reset()
        XCTAssertNil(session.consume(ride.end, network: demo))
        session.reset()
        XCTAssertNil(session.consume(ride.start, network: demo))
        let inferred = try XCTUnwrap(session.consume(ride.end, network: demo))
        XCTAssertTrue(inferred.confirmed)
        XCTAssertNil(RideEntry(inferred: inferred, automatic: false).selectedIndex)
        XCTAssertEqual(RideEntry(inferred: inferred, automatic: true).selectedIndex, 0)
    }

    func testShortUndergroundGapProducesPendingCandidate() throws {
        let demo = try demoNetwork()
        var session = CaptureSession()
        XCTAssertNil(session.consume(point(demo.stations[0], at: 0), network: demo))
        let ride = try XCTUnwrap(session.consume(point(demo.stations[1], at: 95), network: demo))
        XCTAssertEqual(ride.candidates.first?.stops, ["A", "B"])
        XCTAssertFalse(ride.confirmed)
    }

    func testContinuousFixesProduceOnePendingRegionalRide() throws {
        let demo = try demoNetwork()
        let network = Network(stations: demo.stations, edges: demo.edges.map {
            Edge(a: $0.a, b: $0.b, line: "T14", seconds: $0.seconds)
        })
        let a = network.stations[0], b = network.stations[1], c = network.stations[2]
        let sequence = [
            point(a, at: 0), midpoint(a, b, at: 35), point(b, at: 70),
            midpoint(b, c, at: 105), point(c, at: 140),
            point(c, at: 160, latOffset: 0.00015), point(c, at: 185, latOffset: 0.00030),
            point(c, at: 210, latOffset: 0.00045), point(c, at: 245, latOffset: 0.00065)
        ]
        var session = CaptureSession()
        let rides = sequence.compactMap { session.consume($0, network: network) }
        XCTAssertEqual(rides.count, 1)
        XCTAssertEqual(rides.first?.candidates.first?.stops, ["A", "B", "C"])
        XCTAssertEqual(rides.first?.candidates.first?.lines, ["T14", "T14"])
        XCTAssertEqual(rides.first?.end.date, point(c, at: 140).date)
        XCTAssertEqual(rides.first?.confirmed, false)
    }

    func testT7OneStopWithContinuousLocationProducesOnePendingCandidate() throws {
        struct RailData: Decodable { let network: Network }
        let url = try XCTUnwrap(networkResources.url(forResource: "regional-rail", withExtension: "json"))
        let data = try JSONDecoder().decode(RailData.self, from: Data(contentsOf: url))
        let a = try XCTUnwrap(data.network.stations.first { $0.id == "IDFM:70143" })
        let b = try XCTUnwrap(data.network.stations.first { $0.id == "IDFM:70036" })
        let approaches = [(25.0, 0.21), (48, 0.48), (70, 0.78)]
        let positions = approaches.map { seconds, progress in
            Point(date: Date(timeIntervalSince1970: seconds), lat: a.lat + (b.lat - a.lat) * progress,
                  lon: a.lon + (b.lon - a.lon) * progress, accuracy: 10, motion: "")
        }
        let sequence = [point(a, at: 0)] + positions + [
            point(b, at: 90), point(b, at: 115, latOffset: -0.00015),
            point(b, at: 140, latOffset: -0.0004), point(b, at: 170, latOffset: -0.0007),
            point(b, at: 200, latOffset: -0.00085)
        ]
        var session = CaptureSession()
        let rides = sequence.compactMap { session.consume($0, network: data.network) }
        XCTAssertEqual(rides.count, 1)
        XCTAssertEqual(rides.first?.candidates.first?.stops, [a.id, b.id])
        XCTAssertEqual(rides.first?.candidates.first?.lines, ["T7"])
        XCTAssertEqual(rides.first?.confirmed, false)
    }

    func testWalkingThroughStationsDoesNotCreateCandidate() throws {
        let demo = try demoNetwork()
        let a = demo.stations[0], b = demo.stations[1], c = demo.stations[2]
        let sequence = [
            point(a, at: 0), midpoint(a, b, at: 180), point(b, at: 360),
            midpoint(b, c, at: 540), point(c, at: 720), point(c, at: 775, latOffset: 0.0004)
        ]
        // Supply intervening fixes so the walking trace never contains an underground-style gap.
        var session = CaptureSession()
        var rides: [Ride] = []
        for (start, end) in zip(sequence, sequence.dropFirst()) {
            for step in 0..<4 {
                let t = Double(step) / 4
                let sample = Point(date: start.date + end.date.timeIntervalSince(start.date) * t,
                                   lat: start.lat + (end.lat - start.lat) * t,
                                   lon: start.lon + (end.lon - start.lon) * t, accuracy: 10, motion: "")
                if let ride = session.consume(sample, network: demo) { rides.append(ride) }
            }
        }
        XCTAssertTrue(rides.isEmpty)
    }

    private func demoNetwork() throws -> Network {
        let url = try XCTUnwrap(networkResources.url(forResource: "demo", withExtension: "json"))
        return try JSONDecoder().decode(Network.self, from: Data(contentsOf: url))
    }

    private func point(_ station: Station, at seconds: Double, latOffset: Double = 0) -> Point {
        Point(date: Date(timeIntervalSince1970: seconds), lat: station.lat + latOffset, lon: station.lon,
              accuracy: 10, motion: "")
    }

    private func midpoint(_ a: Station, _ b: Station, at seconds: Double) -> Point {
        Point(date: Date(timeIntervalSince1970: seconds), lat: (a.lat + b.lat) / 2, lon: (a.lon + b.lon) / 2,
              accuracy: 10, motion: "")
    }

    func testAuthorization() {
        XCTAssertEqual(CaptureState.resolve(wanted: false, location: .authorizedAlways, motion: .authorized), .stopped)
        XCTAssertEqual(CaptureState.resolve(wanted: true, location: .denied, motion: .authorized), .blocked)
        XCTAssertEqual(CaptureState.resolve(wanted: true, location: .authorizedAlways, motion: .denied), .blocked)
        XCTAssertEqual(CaptureState.resolve(wanted: true, location: .notDetermined, motion: .authorized), .waiting)
        XCTAssertEqual(CaptureState.resolve(wanted: true, location: .authorizedAlways, motion: .authorized), .active)
    }
}
