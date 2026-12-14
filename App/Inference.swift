import Foundation
import CoreLocation

struct Station: Codable, Identifiable {
    let id, name: String
    let lat, lon: Double
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}
struct Edge: Codable { let a, b, line: String; let seconds: Double }
struct Network: Codable { let stations: [Station]; let edges: [Edge] }
struct Point: Codable {
    let date: Date
    let lat, lon, accuracy: Double
    let motion: String
    var speed: Double? = nil
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
    var roadActivity: Bool {
        ["automotive", "cycling", "running"].contains(motion.lowercased())
    }
}
struct Candidate: Codable {
    let stops, lines: [String]
    let error: Double
}
struct Ride: Codable, Identifiable {
    var id = UUID()
    let start, end: Point
    let candidates: [Candidate]
    let confirmed: Bool
}

extension Network {
    // GTFS also contains express services. Match against adjacent stops so that
    // different combinations of shortcuts don't become competing itineraries.
    var captureGraph: [String: [Edge]] {
        let local = Set(edges.map(\.line)).sorted().flatMap { localEdges(for: $0) }
        return Dictionary(grouping: local, by: \.a)
    }

    func infer(_ start: Point, _ end: Point) -> Ride {
        infer(start, end, graph: captureGraph)
    }

    func infer(_ start: Point, _ end: Point, graph: [String: [Edge]]) -> Ride {
        let duration = end.date.timeIntervalSince(start.date)
        func nearby(_ p: Point) -> [(Station, Double)] {
            let location = p.location
            return stations.map { ($0, $0.location.distance(from: location)) }
                .filter { $0.1 <= min(180, 95 + p.accuracy) }
                .sorted { $0.1 < $1.1 }.prefix(4).map { $0 }
        }
        let targets = Dictionary(uniqueKeysWithValues: nearby(end).map { ($0.0.id, $0.1) })
        var choices = [Candidate]()
        func search(_ stops: [String], _ lines: [String], _ elapsed: Double, _ access: Double, _ changes: Int) {
            guard let here = stops.last, elapsed <= duration * 1.6 + 30, stops.count <= 60 else { return }
            if let exit = targets[here], !lines.isEmpty {
                // A fix can be on the platform or outside the entrance.
                let predicted = elapsed + (access + exit) / 1.3
                let residual = duration - predicted
                if residual >= -max(45, elapsed * 0.4), residual <= 360 + elapsed * 0.4 {
                    let error = max(0, -residual, residual - 180) + (access + exit) / 2
                    choices.append(Candidate(stops: stops, lines: lines, error: error))
                }
            }
            for edge in graph[here] ?? [] where !stops.contains(edge.b) {
                let transfer = lines.last.map { $0 != edge.line } ?? false
                let next = changes + (transfer ? 1 : 0)
                if next <= 1 {
                    search(stops + [edge.b], lines + [edge.line], elapsed + edge.seconds + (transfer ? 300 : 0), access, next)
                }
            }
        }
        if !targets.isEmpty {
            for (station, distance) in nearby(start) { search([station.id], [], 0, distance, 0) }
        }
        choices.sort { $0.error < $1.error }
        let margin = choices.count > 1 ? choices[1].error - choices[0].error : Double.infinity
        let confirmed = (choices.first?.error ?? .infinity) <= 55 && margin >= 90
            && (choices.first?.lines.count ?? 0) >= 3 && max(start.accuracy, end.accuracy) <= 50
            && !start.roadActivity && !end.roadActivity && max(start.speed ?? 0, end.speed ?? 0) < 4.5
        return Ride(start: start, end: end, candidates: Array(choices.prefix(3)), confirmed: confirmed)
    }
}
