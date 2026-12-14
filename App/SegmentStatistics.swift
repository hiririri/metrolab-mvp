import Foundation

struct SegmentKey: Hashable {
    let line, a, b: String
    init(line: String, a: String, b: String) {
        self.line = line
        self.a = min(a, b)
        self.b = max(a, b)
    }
}

struct DirectedSegmentKey: Hashable {
    let line, a, b: String
    var segment: SegmentKey { SegmentKey(line: line, a: a, b: b) }
}

enum RidePeriod: CaseIterable {
    case week, month, all

    func includes(_ date: Date, now: Date) -> Bool {
        interval(now: now)?.contains(date) ?? true
    }

    fileprivate func interval(now: Date) -> Range<Date>? {
        guard self != .all else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: self == .week ? -6 : -29, to: today)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        return first..<tomorrow
    }
}

enum SegmentStatistics {
    static func counts(entries: [RideEntry], network: Network, period: RidePeriod, now: Date) -> [SegmentKey: Int] {
        totals(entries: entries, network: network, period: period, now: now, key: { $0.segment })
    }

    static func directedCounts(entries: [RideEntry], network: Network, period: RidePeriod, now: Date) -> [DirectedSegmentKey: Int] {
        totals(entries: entries, network: network, period: period, now: now, key: { $0 })
    }

    private static func totals<Key: Hashable>(entries: [RideEntry], network: Network, period: RidePeriod, now: Date,
                                              key: (DirectedSegmentKey) -> Key) -> [Key: Int] {
        let interval = period.interval(now: now)
        let stations = Set(network.stations.map(\.id))
        let edges = Set(network.edges.map { DirectedSegmentKey(line: $0.line, a: $0.a, b: $0.b) })
        var localGraphs = [String: [String: [Edge]]]()
        var seen = Set<UUID>()
        var result = [Key: Int]()
        // A later version of the same ride supersedes its earlier selection.
        for entry in entries.reversed() where seen.insert(entry.id).inserted {
            guard interval?.contains(entry.ride.end.date) ?? true,
                  let selected = entry.selectedIndex, entry.ride.candidates.indices.contains(selected),
                  entry.userConfirmed || (entry.ride.confirmed && selected == 0) else { continue }
            let candidate = entry.ride.candidates[selected]
            guard candidate.stops.count >= 2, candidate.lines.count == candidate.stops.count - 1,
                  candidate.stops.allSatisfy(stations.contains) else { continue }
            let path = candidate.lines.enumerated().map { index, line in
                DirectedSegmentKey(line: line, a: candidate.stops[index], b: candidate.stops[index + 1])
            }
            guard path.allSatisfy({ $0.a != $0.b && edges.contains($0) }),
                  zip(candidate.lines, candidate.lines.dropFirst()).filter({ $0 != $1 }).count <= 1 else { continue }

            for line in Set(candidate.lines) where localGraphs[line] == nil {
                localGraphs[line] = Dictionary(grouping: network.localEdges(for: line), by: \.a)
            }
            let expanded = path.flatMap { network.expandDirectedEdge($0, localGraphByLine: localGraphs) }
            for segment in Set(expanded.map(key)) { result[segment, default: 0] += 1 }
        }
        return result
    }
}
