import XCTest
@testable import MetroLab

final class CaptureTests: XCTestCase {
    func testSessionResetAndAutomaticSelection() throws {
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

    func testConsecutiveGapsUpdateOneLedgerEntryAndPreserveConfirmation() throws {
        let demo = try demoNetwork()
        var session = CaptureSession()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let ledger = try RideLedger(url: url)
        for (index, station) in demo.stations.enumerated() {
            if let ride = session.consume(point(station, at: Double(index * 95)), network: demo) {
                try ledger.upsert(RideEntry(inferred: ride, automatic: true))
            }
        }
        let saved = try RideLedger(url: url).entries
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.selectedIndex, 0)
        XCTAssertEqual(saved.first?.ride.candidates.first?.stops, ["A", "B", "C", "D"])
        XCTAssertNil(session.finish())
    }

    func testDrivePastEvenSeveralStationsIsIgnored() throws {
        let demo = try demoNetwork()
        let a = demo.stations[0], b = demo.stations[1], c = demo.stations[2]
        let sequence = [point(a, at: 0), midpoint(a, b, at: 35), point(b, at: 70),
                        midpoint(b, c, at: 105), point(c, at: 140), point(c, at: 160), point(c, at: 205)]
        var session = CaptureSession()
        XCTAssertTrue(sequence.compactMap { session.consume($0, network: demo) }.isEmpty)
        XCTAssertNil(session.finish())
        for (motion, speed) in [("automotive", 0.0), ("unknown", 12.0), ("cycling", 3.0)] {
            session.reset()
            let start = Point(date: Date(timeIntervalSince1970: 0), lat: a.lat, lon: a.lon,
                              accuracy: 10, motion: motion, speed: speed)
            XCTAssertNil(session.consume(start, network: demo))
            XCTAssertNil(session.consume(point(demo.stations[3], at: 480), network: demo))
            XCTAssertNil(session.finish())
        }
    }

    func testContinuousMetroNeedsStationStopsAndRecoversMissingFix() throws {
        let demo = try demoNetwork()
        let a = demo.stations[0], b = demo.stations[1], c = demo.stations[2], d = demo.stations[3]
        var session = CaptureSession()
        let trace = [point(a, at: 0), midpoint(a,b,at: 35), point(b,at: 80), point(b,at: 100),
                     midpoint(b,c,at: 140), point(c,at: 180), point(c,at: 200),
                     midpoint(c,d,at: 235), point(d,at: 270)]
        for fix in trace { XCTAssertNil(session.consume(fix, network: demo)) }
        XCTAssertTrue(try XCTUnwrap(session.finish()).confirmed)

        session.reset()
        let sparse = [point(a,at: 0), midpoint(a,b,at: 40), midpoint(a,b,at: 90, progress: 0.8),
                      midpoint(b,c,at: 130), point(c,at: 180), point(c,at: 200),
                      midpoint(c,d,at: 235), point(d,at: 270)]
        for fix in sparse { XCTAssertNil(session.consume(fix, network: demo)) }
        XCTAssertEqual(session.finish()?.candidates.first?.stops, ["A", "B", "C", "D"])
    }

    func testRealLineOneUsesLocalStationsInsteadOfExpressEdge() throws {
        let url = try XCTUnwrap(networkResources.url(forResource: "metro", withExtension: "json"))
        let network = try JSONDecoder().decode(Network.self, from: Data(contentsOf: url))
        let a = try XCTUnwrap(network.stations.first { $0.name == "Bastille" })
        let b = try XCTUnwrap(network.stations.first { $0.name == "Châtelet" })
        let ride = network.infer(point(a, at: 0), point(b, at: 225))
        let names = Dictionary(uniqueKeysWithValues: network.stations.map { ($0.id, $0.name) })
        XCTAssertEqual(ride.candidates.first?.stops.compactMap { names[$0] },
                       ["Bastille", "Saint-Paul (Le Marais)", "Hôtel de Ville", "Châtelet"])
    }

    func testAmbiguousLinesRemainPendingAndEditingEndsLiveUpdates() throws {
        let demo = try demoNetwork()
        let network = Network(stations: demo.stations, edges: demo.edges + demo.edges.map {
            Edge(a: $0.a, b: $0.b, line: "2", seconds: $0.seconds)
        })
        var session = CaptureSession()
        XCTAssertNil(session.consume(point(network.stations[0], at: 0), network: network))
        let first = try XCTUnwrap(session.consume(point(network.stations[2], at: 200), network: network))
        XCTAssertEqual(first.candidates.count, 2)
        XCTAssertNil(RideEntry(inferred: first, automatic: true).selectedIndex)
        session.endIfEditing(first.id)
        let next = try XCTUnwrap(session.consume(point(network.stations[3], at: 300), network: network))
        XCTAssertNotEqual(first.id, next.id)
        XCTAssertEqual(next.candidates.first?.stops, ["C", "D"])
    }

    func testLongUndergroundGapOnCombinedParisNetwork() throws {
        struct RailData: Decodable { let network: Network }
        let metroURL = try XCTUnwrap(networkResources.url(forResource: "metro", withExtension: "json"))
        let regionalURL = try XCTUnwrap(networkResources.url(forResource: "regional-rail", withExtension: "json"))
        let metro = try JSONDecoder().decode(Network.self, from: Data(contentsOf: metroURL))
        let regional = try JSONDecoder().decode(RailData.self, from: Data(contentsOf: regionalURL))
        let network = metro.adding(regional.network)
        let a = try XCTUnwrap(network.stations.first { $0.name == "Château de Vincennes" })
        let b = try XCTUnwrap(network.stations.first { $0.name == "Concorde" })
        var session = CaptureSession()
        XCTAssertNil(session.consume(point(a, at: 0), network: network))
        let ride = try XCTUnwrap(session.consume(point(b, at: 1100), network: network))
        XCTAssertEqual(ride.candidates.first?.lines, Array(repeating: "1", count: 14))
        XCTAssertEqual(ride.candidates.first?.stops.count, 15)
        XCTAssertTrue(ride.confirmed, "\(ride.candidates)")
    }

    private func demoNetwork() throws -> Network {
        let url = try XCTUnwrap(networkResources.url(forResource: "demo", withExtension: "json"))
        return try JSONDecoder().decode(Network.self, from: Data(contentsOf: url))
    }

    private func point(_ station: Station, at seconds: Double, latOffset: Double = 0) -> Point {
        Point(date: Date(timeIntervalSince1970: seconds), lat: station.lat + latOffset, lon: station.lon,
              accuracy: 10, motion: "")
    }

    private func midpoint(_ a: Station, _ b: Station, at seconds: Double, progress: Double = 0.5) -> Point {
        Point(date: Date(timeIntervalSince1970: seconds), lat: a.lat + (b.lat - a.lat) * progress, lon: a.lon + (b.lon - a.lon) * progress,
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
