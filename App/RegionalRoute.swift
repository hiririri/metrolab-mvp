import Foundation

extension Network {
    func adding(_ regional: Network) -> Network {
        let existingIDs = Set(stations.map(\.id))
        return Network(stations: stations + regional.stations.filter { !existingIDs.contains($0.id) },
                       edges: edges + regional.edges)
    }

    func directRide(line: String, from startID: String, to endID: String, arrival: Date) -> Ride? {
        guard startID != endID,
              let start = stations.first(where: { $0.id == startID }),
              let end = stations.first(where: { $0.id == endID }) else { return nil }

        let graph = Dictionary(grouping: edges.filter { $0.line == line }, by: \.a)
        var pending: Set<String> = [startID]
        var elapsed = [startID: 0.0]
        var previous: [String: String] = [:]
        while let station = pending.min(by: { (elapsed[$0, default: .infinity], $0) < (elapsed[$1, default: .infinity], $1) }) {
            if station == endID { break }
            pending.remove(station)
            for edge in graph[station] ?? [] {
                let total = elapsed[station, default: .infinity] + edge.seconds
                if total < elapsed[edge.b, default: .infinity] {
                    elapsed[edge.b] = total
                    previous[edge.b] = station
                    pending.insert(edge.b)
                }
            }
        }
        guard let duration = elapsed[endID] else { return nil }
        var stops = [endID]
        while let predecessor = stops.last.flatMap({ previous[$0] }) {
            stops.append(predecessor)
        }
        let route = Candidate(stops: Array(stops.reversed()), lines: Array(repeating: line, count: stops.count - 1), error: 0)
        let departure = arrival.addingTimeInterval(-duration)
        return Ride(
            start: Point(date: departure, lat: start.lat, lon: start.lon, accuracy: 0, motion: "manual"),
            end: Point(date: arrival, lat: end.lat, lon: end.lon, accuracy: 0, motion: "manual"),
            candidates: [route], confirmed: true
        )
    }
}
