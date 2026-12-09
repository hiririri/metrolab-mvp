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

    mutating func reset() { self = CaptureSession() }

    mutating func consume(_ point: Point, network: Network) -> Ride? {
        let old = previous
        guard old.map({ point.date > $0.date }) ?? true else { return nil }
        previous = point
        if let old {
            let duration = point.date.timeIntervalSince(old.date)
            let distance = old.location.distance(from: point.location)
            let legacyGap = (120...7200).contains(duration) && distance > 500
            let shortGap = (65..<120).contains(duration) && distance > 250 && distance / duration >= 2.8
            if legacyGap || shortGap {
                let inferred = network.infer(old, point)
                if !inferred.candidates.isEmpty {
                    continuous.reset()
                    return Ride(start: old, end: point, candidates: inferred.candidates,
                                confirmed: legacyGap && inferred.confirmed)
                }
            } else if duration > 7200 {
                continuous.reset()
            }
        }
        return continuous.consume(point, previous: old, network: network)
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
