import SwiftUI

enum AtlasTransport: String, CaseIterable {
    case metro = "地铁"
    case rer = "RER"
    case tram = "Tramway"
    case all = "全部线路"

    var showsMetro: Bool { self == .metro || self == .all }

    static func mode(for id: String) -> Self {
        if id.hasPrefix("RER ") { return .rer }
        if id.hasPrefix("T") { return .tram }
        return .metro
    }

    func includes(_ id: String) -> Bool {
        switch self {
        case .metro: false
        case .rer: id.hasPrefix("RER ")
        case .tram: id.hasPrefix("T")
        case .all: true
        }
    }
}

struct RegionalRail {
    struct Station: Decodable, Identifiable, Hashable {
        let id, name: String
        let point: [Double]
        let major: Bool
        var anchor: CGPoint { CGPoint(x: point[0], y: point[1]) }
    }

    struct Segment {
        let key: SegmentKey
        let points: [CGPoint]
        let path: Path
    }

    struct Line: Identifiable {
        let id: String
        let color: Color
        let path: Path
        let stations: [Station]
        let segments: [Segment]
        let terminalIDs: Set<String>
    }

    private struct Resource: Decodable {
        struct RailSegment: Decodable {
            let a, b: String
            let points: [[Double]]
        }

        struct RailLine: Decodable {
            let id, color: String
            let paths: [[[Double]]]
            let stations: [Station]
            let segments: [RailSegment]
        }

        let lines: [RailLine]
        let network: Network
    }

    static let bundled = RegionalRail()
    let lines: [Line]
    let network: Network

    func line(for id: String) -> Line? { lines.first { $0.id == id } }

    private static func points(_ pieces: [[Double]]) -> [CGPoint] {
        pieces.compactMap { coordinates in
            guard coordinates.count == 2, coordinates.allSatisfy(\.isFinite) else { return nil }
            return CGPoint(x: coordinates[0], y: coordinates[1])
        }
    }

    private init() {
        let resource = networkResources.url(forResource: "regional-rail", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Resource.self, from: $0) }
        network = resource?.network ?? Network(stations: [], edges: [])
        lines = (resource?.lines ?? []).map { line in
            var path = Path()
            for piece in line.paths {
                path.addLines(Self.points(piece))
            }
            let hex = Int(line.color, radix: 16) ?? 0x78ADA3
            let color = Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                              blue: Double(hex & 255) / 255)
            let stations = line.stations.filter { $0.point.count == 2 && $0.point.allSatisfy(\.isFinite) }
            let ids = Dictionary(uniqueKeysWithValues: stations.map { ($0.name, $0.id) })
            let segments = line.segments.compactMap { segment -> Segment? in
                let points = Self.points(segment.points)
                guard points.count > 1, let a = ids[segment.a], let b = ids[segment.b] else { return nil }
                var path = Path()
                path.addLines(points)
                return Segment(key: SegmentKey(line: line.id, a: a, b: b), points: points, path: path)
            }
            let incident = Dictionary(grouping: segments.flatMap { [$0.key.a, $0.key.b] }, by: { $0 })
            let terminals = Set(incident.keys.filter { incident[$0]?.count == 1 })
            return Line(id: line.id, color: color, path: path, stations: stations, segments: segments, terminalIDs: terminals)
        }.sorted { MetroMapGeometry.lineOrder($0.id, $1.id) }
    }
}
