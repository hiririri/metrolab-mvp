import XCTest
@testable import MetroLab

final class InferenceTests: XCTestCase {
    func testDemoAndLowAccuracy() throws {
        let url = try XCTUnwrap(networkResources.url(forResource: "demo", withExtension: "json"))
        let network = try JSONDecoder().decode(Network.self, from: Data(contentsOf: url))
        let a = try XCTUnwrap(network.stations.first)
        let b = try XCTUnwrap(network.stations.last)
        func point(_ station: Station, seconds: Double, accuracy: Double) -> Point {
            Point(date: Date(timeIntervalSince1970: seconds), lat: station.lat, lon: station.lon,
                  accuracy: accuracy, motion: "test")
        }
        let start = point(a, seconds: 0, accuracy: 10)
        let result = network.infer(start, point(b, seconds: 480, accuracy: 10))
        XCTAssertTrue(result.confirmed)
        XCTAssertEqual(result.candidates.first?.stops, ["A", "B", "C", "D"])
        XCTAssertFalse(network.infer(start, point(b, seconds: 480, accuracy: 90)).confirmed)
    }
}
