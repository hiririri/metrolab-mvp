import SwiftUI

struct MetroMapGeometry {
    struct Line: Decodable {
        let id, color: String
        let paths: [[[Double]]]
    }

    private struct Mapping: Decodable {
        let line, a, b: String
        let paths: [Int]
    }

    private struct Unresolved: Decodable { let line: String }

    private struct Resource: Decodable {
        let lines: [Line]
        let segments: [Mapping]
        let stationPoints: [String: [Double]]?
        let unresolved: [Unresolved]?
    }

    struct Track {
        let line: String
        let points: [CGPoint]
        let path: Path
        let key: SegmentKey?
        let directions: Set<DirectedSegmentKey>
        let offset: CGVector

        func count(totals: [SegmentKey: Int], directed: [DirectedSegmentKey: Int]) -> Int {
            guard let key else { return 0 }
            if directions.count == 1, let direction = directions.first {
                return directed[direction, default: 0]
            }
            return totals[key, default: 0]
        }
    }

    let tracks: [Track]
    let stations: [String: CGPoint]
    let colors: [String: Color]
    let bounds: CGRect
    let lines: [String]
    let unresolvedCount: Int

    static let bundled = MetroMapGeometry()

    private init() {
        let resource = networkResources.url(forResource: "metro-geometry", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Resource.self, from: $0) }
        unresolvedCount = resource?.unresolved?.count ?? 0
        let lines = resource?.lines ?? []
        self.lines = lines.map(\.id).sorted(by: Self.lineOrder)
        colors = Dictionary(uniqueKeysWithValues: lines.map { line in
            let color = AtlasStyle.lineColors[line.id] ?? line.color.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            let hex = Int(color, radix: 16) ?? 0x5F9990
            return (line.id, Color(red: Double(hex >> 16 & 255) / 255,
                                   green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255))
        })
        stations = (resource?.stationPoints ?? [:]).compactMapValues(Self.point)
        var tracks = [Track]()
        var bounds = CGRect.null
        let mappings = Dictionary(grouping: resource?.segments ?? [], by: \.line)
        let shared = Dictionary(grouping: resource?.segments ?? []) { mapping in
            [mapping.a, mapping.b].sorted()
        }
        for line in lines {
            var owners = [Int: [Mapping]]()
            for mapping in mappings[line.id] ?? [] {
                for index in mapping.paths { owners[index, default: []].append(mapping) }
            }
            for (index, path) in line.paths.enumerated() {
                let points = path.compactMap(Self.point)
                guard points.count > 1 else { continue }
                for point in points { bounds = bounds.union(CGRect(origin: point, size: .zero)) }
                let mappings = owners[index] ?? []
                let keys = Set(mappings.map { SegmentKey(line: $0.line, a: $0.a, b: $0.b) })
                let key = keys.count == 1 ? keys.first : nil
                let directions = Set(mappings.map { DirectedSegmentKey(line: $0.line, a: $0.a, b: $0.b) })
                var offset = CGVector.zero
                if let key, let first = stations[key.a], let last = stations[key.b] {
                    let parallels = Set((shared[[key.a, key.b].sorted()] ?? []).map(\.line)).sorted(by: Self.lineOrder)
                    if parallels.count > 1, let position = parallels.firstIndex(of: line.id) {
                        let shift = (CGFloat(position) - CGFloat(parallels.count - 1) / 2) * 3.5
                        let dx = last.x - first.x, dy = last.y - first.y
                        let length = max(hypot(dx, dy), 0.001)
                        offset = CGVector(dx: -dy / length * shift, dy: dx / length * shift)
                    }
                }
                var shape = Path()
                shape.addLines(points)
                tracks.append(Track(line: line.id, points: points, path: shape, key: key, directions: directions, offset: offset))
            }
        }
        self.tracks = tracks
        self.bounds = bounds
    }

    private static func point(_ pair: [Double]) -> CGPoint? {
        guard pair.count == 2, pair.allSatisfy(\.isFinite) else { return nil }
        return CGPoint(x: pair[0], y: pair[1])
    }

    static func lineOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: .numeric) == .orderedAscending
    }
}
