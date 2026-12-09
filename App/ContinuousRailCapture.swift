import Foundation
import CoreLocation

/// Uses station order and measured movement to suggest trips without a GPS gap.
struct ContinuousRailCapture {
    private struct Visit {
        let station: Station
        let arrival: Point
        var lastSight: Date
    }

    private var visits: [Visit] = []
    private var lineTimes: [String: Double] = [:]
    private var firstFastFix: Date?
    private var lastFastFix: Date?
    private var slowSince: Date?
    private var movementReference: Point?
    private var lastStationCheck: Date?

    mutating func reset() { self = ContinuousRailCapture() }

    mutating func consume(_ sample: Point, previous: Point?, network: Network) -> Ride? {
        if let speed = measuredSpeed(sample, previous: previous) {
            if speed >= 4.5, speed <= 60 {
                if firstFastFix == nil { firstFastFix = sample.date }
                lastFastFix = sample.date
            }
            if speed <= 2.4 {
                if slowSince == nil { slowSince = sample.date }
            } else {
                slowSince = nil
            }
        }

        if let last = visits.last, isFinished(after: last, at: sample) {
            let result = candidateRide()
            reset()
            if let result { return result }
        }

        guard sample.accuracy <= 65,
              lastStationCheck.map({ sample.date.timeIntervalSince($0) >= 4 }) ?? true else { return nil }
        lastStationCheck = sample.date
        guard let station = nearestStation(to: sample, network: network) else { return nil }

        if let last = visits.last, last.station.id == station.id {
            visits[visits.count - 1].lastSight = sample.date
        } else {
            extend(to: station, at: sample, network: network)
        }
        return nil
    }

    private mutating func measuredSpeed(_ sample: Point, previous: Point?) -> Double? {
        if let speed = sample.speed, speed.isFinite, speed >= 0 { return speed }
        guard let reference = movementReference ?? previous else {
            movementReference = sample
            return nil
        }
        let seconds = sample.date.timeIntervalSince(reference.date)
        guard seconds >= 8 else { return nil }
        movementReference = sample
        guard seconds <= 60 else { return nil }
        return reference.location.distance(from: sample.location) / seconds
    }

    private func isFinished(after last: Visit, at sample: Point) -> Bool {
        let seconds = sample.date.timeIntervalSince(last.arrival.date)
        guard visits.count >= 2 else { return seconds > 600 }
        if sample.date.timeIntervalSince(last.lastSight) > 300 { return true }
        guard let slowSince, sample.date.timeIntervalSince(slowSince) >= 30 else { return false }
        let fromStation = last.station.location.distance(from: sample.location)
        return (seconds >= 35 && fromStation >= 65) || seconds >= 75
    }

    private func nearestStation(to sample: Point, network: Network) -> Station? {
        let location = sample.location
        let radius = min(65, 40 + sample.accuracy)
        var minimum = radius
        var closest: Station?
        for station in network.stations {
            let distance = location.distance(from: station.location)
            if distance < minimum {
                minimum = distance
                closest = station
            }
        }
        return closest
    }

    private mutating func extend(to station: Station, at sample: Point, network: Network) {
        let visit = Visit(station: station, arrival: sample, lastSight: sample.date)
        defer { firstFastFix = nil; lastFastFix = nil }
        guard let last = visits.last,
              let firstFastFix, let lastFastFix, lastFastFix.timeIntervalSince(firstFastFix) >= 8 else {
            visits = [visit]
            lineTimes = [:]
            return
        }

        let distance = last.station.location.distance(from: station.location)
        let seconds = sample.date.timeIntervalSince(last.lastSight)
        guard (15...360).contains(seconds), distance >= 150, distance / seconds >= 3.2 else {
            visits = [visit]
            lineTimes = [:]
            return
        }

        var compatible: [String: Double] = [:]
        for edge in network.edges where edge.a == last.station.id && edge.b == station.id {
            guard seconds >= max(15, edge.seconds * 0.3),
                  seconds <= edge.seconds * 2 + 60,
                  visits.count == 1 || lineTimes[edge.line] != nil else { continue }
            let error = lineTimes[edge.line, default: 0] + abs(edge.seconds - seconds)
            compatible[edge.line] = min(compatible[edge.line] ?? .infinity, error)
        }
        if compatible.isEmpty || visits.contains(where: { $0.station.id == station.id }) {
            visits = [visit]
            lineTimes = [:]
        } else {
            visits.append(visit)
            lineTimes = compatible
        }
    }

    private func candidateRide() -> Ride? {
        guard let first = visits.first, let last = visits.last, visits.count >= 2, !lineTimes.isEmpty else { return nil }
        let stops = visits.map(\.station.id)
        let candidates = lineTimes.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3).map { line, error in
            Candidate(stops: stops, lines: Array(repeating: line, count: stops.count - 1), error: error)
        }
        return Ride(start: first.arrival, end: last.arrival, candidates: candidates, confirmed: false)
    }
}
