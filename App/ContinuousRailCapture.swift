import Foundation
import CoreLocation

/// Keeps observed station visits separate from intermediate stops inferred from the timetable.
struct ContinuousRailCapture {
    private struct Visit {
        let station: Station
        let arrival: Point
        var last: Point

        var stopped: Bool {
            last.date.timeIntervalSince(arrival.date) >= 12 &&
            last.location.distance(from: arrival.location) <= 35 &&
            (last.speed ?? 0) <= 2.4
        }
    }

    private var visits: [Visit] = []
    private var routes: [Candidate] = []
    private var id = UUID()
    private var hasGap = false
    private var strongGap = false
    private var slowSince: Date?
    private var firstFastFix: Date?
    private var lastFastFix: Date?
    private var reference: Point?
    private var lastStationCheck: Date?
    private var roadActivity = false

    mutating func endIfEditing(_ rideID: UUID) {
        if rideID == id { self = Self() }
    }

    mutating func finish() -> Ride? {
        defer { self = Self() }
        return hasGap ? nil : result()
    }

    mutating func consume(_ sample: Point, previous: Point?, network: Network,
                          graph: [String: [Edge]], gap: Bool) -> Ride? {
        let speed = measuredSpeed(sample, previous: previous)
        if let speed {
            if (4.5...60).contains(speed) {
                firstFastFix = firstFastFix ?? sample.date
                lastFastFix = sample.date
            }
            slowSince = speed <= 2.4 ? slowSince ?? sample.date : nil
        }
        roadActivity = roadActivity || sample.roadActivity

        if gap, let previous {
            slowSince = nil
            let inferred = network.infer(previous, sample, graph: graph)
            if let best = inferred.candidates.first,
               let a = network.stations.first(where: { $0.id == best.stops.first }),
               let b = network.stations.first(where: { $0.id == best.stops.last }) {
                // Preserve alternate entrances for manual review. Only stitch
                // candidates that share the exact same interchange station.
                if visits.last?.station.id != a.id || !append(inferred.candidates, station: b, sample: sample) {
                    begin(a, at: previous)
                    guard append(inferred.candidates, station: b, sample: sample) else { return nil }
                }
                hasGap = true
                strongGap = strongGap || inferred.confirmed
                return result()
            }
        }

        if let last = visits.last {
            let sinceArrival = sample.date.timeIntervalSince(last.arrival.date)
            let sinceSight = sample.date.timeIntervalSince(last.last.date)
            let slow = slowSince.map { sample.date.timeIntervalSince($0) >= 30 } ?? false
            let away = last.station.location.distance(from: sample.location) >= 65
            let exited = slow && (sinceArrival >= 100 || (sinceArrival >= 35 && away))
            if sinceSight > 300 || (visits.count > 1 && exited) {
                if let ride = finish() { return ride }
            }
        }

        guard sample.accuracy <= 65,
              lastStationCheck.map({ sample.date.timeIntervalSince($0) >= 4 }) ?? true else { return nil }
        lastStationCheck = sample.date
        let location = sample.location
        var radius = min(90, 55 + sample.accuracy)
        var closest: Station?
        for station in network.stations {
            let distance = location.distance(from: station.location)
            if distance < radius {
                radius = distance
                closest = station
            }
        }
        guard let station = closest else { return nil }
        guard let last = visits.last else { begin(station, at: sample); return nil }
        if last.station.id == station.id {
            visits[visits.count - 1].last = sample
            return nil
        }

        let seconds = sample.date.timeIntervalSince(last.last.date)
        let distance = last.station.location.distance(from: station.location)
        guard let firstFastFix, let lastFastFix, lastFastFix.timeIntervalSince(firstFastFix) >= 8,
              seconds >= 15, distance / seconds >= 3.2 else {
            if routes.isEmpty { begin(station, at: sample) }
            return nil
        }

        // A missing fix need not end a ride. Follow directed edges on the same
        // line and require the entire skipped section to fit the measured time.
        var legs = [Candidate]()
        func search(_ stops: [String], line: String?, elapsed: Double) {
            guard let here = stops.last, elapsed <= seconds * 2 + 15, stops.count <= 12 else { return }
            if here == station.id, let line {
                if seconds <= elapsed * 1.8 + 30 {
                    legs.append(Candidate(stops: stops, lines: Array(repeating: line, count: stops.count - 1),
                                          error: abs(elapsed - seconds)))
                }
                return
            }
            for edge in graph[here] ?? [] where (line == nil || edge.line == line) && !stops.contains(edge.b) {
                search(stops + [edge.b], line: edge.line, elapsed: elapsed + edge.seconds)
            }
        }
        search([last.station.id], line: nil, elapsed: 0)
        if append(legs, station: station, sample: sample) {
            if hasGap { return result() }
        } else if routes.isEmpty {
            begin(station, at: sample)
        }
        return nil
    }

    private mutating func begin(_ station: Station, at point: Point) {
        self = Self()
        visits = [Visit(station: station, arrival: point, last: point)]
        roadActivity = point.roadActivity
        reference = point
    }

    private mutating func append(_ legs: [Candidate], station: Station, sample: Point) -> Bool {
        var next = [Candidate]()
        for leg in legs {
            if routes.isEmpty { next.append(leg) }
            for route in routes where route.stops.last == leg.stops.first && route.lines.last == leg.lines.first &&
                Set(route.stops).isDisjoint(with: leg.stops.dropFirst()) {
                let lines = route.lines + leg.lines
                guard zip(lines, lines.dropFirst()).filter({ $0 != $1 }).count <= 1 else { continue }
                next.append(Candidate(stops: route.stops + leg.stops.dropFirst(),
                                      lines: lines, error: route.error + leg.error))
            }
        }
        guard !next.isEmpty else { return false }
        routes = Array(next.sorted { $0.error < $1.error }.prefix(3))
        visits.append(Visit(station: station, arrival: sample, last: sample))
        firstFastFix = nil
        lastFastFix = nil
        return true
    }

    private mutating func measuredSpeed(_ sample: Point, previous: Point?) -> Double? {
        if let speed = sample.speed, speed.isFinite, speed >= 0 { reference = sample; return speed }
        guard let old = reference ?? previous else { reference = sample; return nil }
        let seconds = sample.date.timeIntervalSince(old.date)
        guard seconds >= 8 else { return nil }
        reference = sample
        return seconds <= 60 ? old.location.distance(from: sample.location) / seconds : nil
    }

    private func result() -> Ride? {
        guard let first = visits.first, let last = visits.last, let best = routes.first else { return nil }
        let metro = best.lines.allSatisfy { AtlasTransport.mode(for: $0) == .metro }
        let stops = visits.dropFirst().dropLast().filter(\.stopped).count
        if metro && (roadActivity || (!hasGap && stops == 0)) { return nil }
        let reliable = visits.allSatisfy {
            $0.arrival.accuracy <= 50 && $0.station.location.distance(from: $0.arrival.location) <= 65
        }
        let consistent = best.error <= Double(best.lines.count) * 30
        let clearWinner = routes.count == 1 || routes[1].error - best.error >= 90
        let confirmed = metro && reliable && clearWinner && consistent &&
            (strongGap || (visits.count >= 3 && (hasGap || stops >= 2)))
        return Ride(id: id, start: first.arrival, end: last.arrival, candidates: routes, confirmed: confirmed)
    }
}
