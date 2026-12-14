import Foundation
import CoreLocation
import CoreMotion

enum CaptureState {
    case stopped, waiting, active, blocked

    static func resolve(wanted: Bool, location: CLAuthorizationStatus, motion: CMAuthorizationStatus) -> Self {
        guard wanted else { return .stopped }
        if location == .denied || location == .restricted || motion == .denied || motion == .restricted { return .blocked }
        if location == .notDetermined || motion == .notDetermined { return .waiting }
        return location == .authorizedAlways && motion == .authorized ? .active : .blocked
    }
}

struct CaptureSession {
    private(set) var previous: Point?
    private var continuous = ContinuousRailCapture()

    private var graph: [String: [Edge]]?

    mutating func reset() { self = CaptureSession() }

    mutating func endIfEditing(_ id: UUID) { continuous.endIfEditing(id) }

    mutating func finish() -> Ride? {
        previous = nil
        return continuous.finish()
    }

    mutating func consume(_ point: Point, network: Network) -> Ride? {
        let old = previous
        guard old.map({ point.date > $0.date }) ?? true else { return nil }
        previous = point
        if graph == nil { graph = network.captureGraph }
        var gap = false
        if let old {
            let duration = point.date.timeIntervalSince(old.date)
            if duration > 7200 {
                continuous = ContinuousRailCapture()
            } else if duration >= 65 {
                let distance = old.location.distance(from: point.location)
                let speed = distance / duration
                gap = distance > 250 && (2.8...28).contains(speed) &&
                    !old.roadActivity && !point.roadActivity &&
                    max(old.speed ?? 0, point.speed ?? 0) < 4.5
            }
        }
        return continuous.consume(point, previous: old, network: network, graph: graph ?? [:], gap: gap)
    }
}

extension Network {
    func replay(at date: Date) -> Ride? {
        guard let a = stations.first, let b = stations.last else { return nil }
        func point(_ station: Station, _ time: Date) -> Point {
            Point(date: time, lat: station.lat, lon: station.lon, accuracy: 10, motion: "demo")
        }
        return infer(point(a, date.addingTimeInterval(-480)), point(b, date))
    }
}
