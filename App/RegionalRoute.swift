import Foundation

extension Network {
    func adding(_ regional: Network) -> Network {
        let existingIDs = Set(stations.map(\.id))
        return Network(stations: stations + regional.stations.filter { !existingIDs.contains($0.id) },
                       edges: edges + regional.edges)
    }

    /// Filters out GTFS express/skip-stop shortcut edges on a line whenever a local multi-hop path exists.
    func localEdges(for line: String) -> [Edge] {
        let lineEdges = edges.filter { $0.line == line }
        guard lineEdges.count > 2 else { return lineEdges }
        let graph = Dictionary(grouping: lineEdges, by: \.a)
        return lineEdges.filter { edge in
            !hasLocalBypass(for: edge, in: graph)
        }
    }

    /// Expands a skip-stop edge into its consecutive local directed segments so tracks light up continuously.
    func expandDirectedEdge(_ directed: DirectedSegmentKey, localGraphByLine: [String: [String: [Edge]]]) -> [DirectedSegmentKey] {
        guard let graph = localGraphByLine[directed.line] else { return [directed] }
        if graph[directed.a]?.contains(where: { $0.b == directed.b }) == true {
            return [directed]
        }
        guard let stops = shortestStops(from: directed.a, to: directed.b, in: graph), stops.count >= 2 else {
            return [directed]
        }
        return zip(stops, stops.dropFirst()).map {
            DirectedSegmentKey(line: directed.line, a: $0.0, b: $0.1)
        }
    }

    func directRide(line: String, from startID: String, to endID: String, arrival: Date) -> Ride? {
        guard startID != endID,
              let start = stations.first(where: { $0.id == startID }),
              let end = stations.first(where: { $0.id == endID }) else { return nil }

        let graph = Dictionary(grouping: localEdges(for: line), by: \.a)
        guard let (stops, duration) = shortestPath(from: startID, to: endID, in: graph) else { return nil }
        let route = Candidate(stops: stops, lines: Array(repeating: line, count: stops.count - 1), error: 0)
        let departure = arrival.addingTimeInterval(-duration)
        return Ride(
            start: Point(date: departure, lat: start.lat, lon: start.lon, accuracy: 0, motion: "manual"),
            end: Point(date: arrival, lat: end.lat, lon: end.lon, accuracy: 0, motion: "manual"),
            candidates: [route], confirmed: true
        )
    }

    private func hasLocalBypass(for edge: Edge, in graph: [String: [Edge]]) -> Bool {
        let limit = edge.seconds * 1.8
        var pending: Set<String> = [edge.a]
        var elapsed: [String: (seconds: Double, hops: Int)] = [edge.a: (0, 0)]
        while let station = pending.min(by: {
            (elapsed[$0]?.seconds ?? .infinity, $0) < (elapsed[$1]?.seconds ?? .infinity, $1)
        }) {
            guard let state = elapsed[station] else { break }
            if station == edge.b {
                return state.hops >= 2 && state.seconds <= limit
            }
            pending.remove(station)
            guard state.hops < 8, state.seconds <= limit else { continue }
            for next in graph[station] ?? [] {
                if station == edge.a && next.b == edge.b { continue }
                let total = state.seconds + next.seconds
                if total <= limit, total < (elapsed[next.b]?.seconds ?? .infinity) {
                    elapsed[next.b] = (total, state.hops + 1)
                    pending.insert(next.b)
                }
            }
        }
        return false
    }

    private func shortestStops(from startID: String, to endID: String, in graph: [String: [Edge]]) -> [String]? {
        shortestPath(from: startID, to: endID, in: graph)?.stops
    }

    private func shortestPath(from startID: String, to endID: String, in graph: [String: [Edge]]) -> (stops: [String], duration: Double)? {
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
        return (Array(stops.reversed()), duration)
    }
}
