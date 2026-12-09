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
    func infer(_ start: Point, _ end: Point) -> Ride {
        let duration = end.date.timeIntervalSince(start.date)
        func nearby(_ p: Point) -> [(Station, Double)] {
            stations.map { ($0, $0.location.distance(from: p.location)) }
                .filter { $0.1 <= min(450, 180 + p.accuracy) }
                .sorted { $0.1 < $1.1 }.prefix(4).map { $0 }
        }
        let targets = Dictionary(uniqueKeysWithValues: nearby(end).map { ($0.0.id, $0.1) })
        let graph = Dictionary(grouping: edges, by: { $0.a })
        var choices = [Candidate]()
        func search(_ stops: [String], _ lines: [String], _ elapsed: Double, _ access: Double, _ changes: Int) {
            guard let here = stops.last, elapsed <= duration + 420, stops.count <= 40 else { return }
            if let exit = targets[here], !lines.isEmpty {
                let predicted = elapsed + (access + exit) / 1.3 + 180
                choices.append(Candidate(stops: stops, lines: lines, error: abs(predicted - duration) + (access + exit) / 3))
            }
            for edge in graph[here] ?? [] where !stops.contains(edge.b) {
                let transfer = lines.last.map { $0 != edge.line } ?? false
                let next = changes + (transfer ? 1 : 0)
                if next <= 1 {
                    search(stops + [edge.b], lines + [edge.line], elapsed + edge.seconds + (transfer ? 300 : 0), access, next)
                }
            }
        }
        for (station, distance) in nearby(start) { search([station.id], [], 0, distance, 0) }
        choices.sort { $0.error < $1.error }
        let margin = choices.count > 1 ? choices[1].error - choices[0].error : Double.infinity
        let confirmed = (choices.first?.error ?? .infinity) <= 90 && margin >= 120 && max(start.accuracy, end.accuracy) <= 65
        return Ride(start: start, end: end, candidates: Array(choices.prefix(3)), confirmed: confirmed)
    }
}
