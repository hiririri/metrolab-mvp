import SwiftUI

enum AtlasTransport: String, CaseIterable {
    case metro = "metro"
    case rer = "rer"
    case tram = "tram"
    case all = "all"

    var title: String {
        switch self {
        case .metro: return L10n.t(zh: "地铁", en: "Metro", fr: "Métro")
        case .rer: return "RER"
        case .tram: return L10n.t(zh: "有轨电车", en: "Tramway", fr: "Tramway")
        case .all: return L10n.t(zh: "全部线路", en: "All Lines", fr: "Toutes les lignes")
        }
    }

    var compactTitle: String {
        switch self {
        case .metro: return L10n.t(zh: "地铁", en: "Metro", fr: "Métro")
        case .rer: return "RER"
        case .tram: return L10n.t(zh: "电车", en: "Tram", fr: "Tram")
        case .all: return L10n.t(zh: "全部", en: "All", fr: "Tout")
        }
    }

    var showsMetro: Bool { self == .metro || self == .all }

    static func mode(for id: String) -> Self {
        if id.hasPrefix("RER ") { return .rer }
        if id.hasPrefix("T") { return .tram }
        return .metro
    }

    func includes(_ id: String) -> Bool {
        switch self {
        case .metro: return false
        case .rer: return id.hasPrefix("RER ")
        case .tram: return id.hasPrefix("T")
        case .all: return true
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

    private static func snappedPoint(to target: CGPoint, on polylines: [[CGPoint]]) -> CGPoint {
        var bestDist = CGFloat.infinity
        var bestPoint = target
        for poly in polylines where poly.count > 1 {
            for (a, b) in zip(poly, poly.dropFirst()) {
                let dx = b.x - a.x
                let dy = b.y - a.y
                let denom = dx * dx + dy * dy
                let t: CGFloat = denom < 1e-6 ? 0 : min(1, max(0, ((target.x - a.x) * dx + (target.y - a.y) * dy) / denom))
                let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
                let d = hypot(target.x - proj.x, target.y - proj.y)
                if d < bestDist {
                    bestDist = d
                    bestPoint = proj
                }
            }
        }
        return bestDist <= 150 ? bestPoint : target
    }

    private init() {
        let resource = networkResources.url(forResource: "regional-rail", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Resource.self, from: $0) }
        network = resource?.network ?? Network(stations: [], edges: [])
        lines = (resource?.lines ?? []).map { line in
            var path = Path()
            var allPolys = [[CGPoint]]()
            for piece in line.paths {
                let pts = Self.points(piece)
                if pts.count > 1 {
                    allPolys.append(pts)
                    path.addLines(pts)
                }
            }
            let hex = Int(line.color, radix: 16) ?? 0x78ADA3
            let color = Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                              blue: Double(hex & 255) / 255)
            let rawStations = line.stations.filter { $0.point.count == 2 && $0.point.allSatisfy(\.isFinite) }
            let ids = Dictionary(uniqueKeysWithValues: rawStations.map { ($0.name, $0.id) })
            let segments = line.segments.compactMap { segment -> Segment? in
                let points = Self.points(segment.points)
                guard points.count > 1, let a = ids[segment.a], let b = ids[segment.b] else { return nil }
                var path = Path()
                path.addLines(points)
                return Segment(key: SegmentKey(line: line.id, a: a, b: b), points: points, path: path)
            }
            let segmentPolys = segments.map(\.points)
            let snapPolys = segmentPolys.isEmpty ? allPolys : segmentPolys
            let stations = rawStations.map { station -> Station in
                let snapped = Self.snappedPoint(to: station.anchor, on: snapPolys)
                return Station(id: station.id, name: station.name, point: [Double(snapped.x), Double(snapped.y)], major: station.major)
            }
            let incident = Dictionary(grouping: segments.flatMap { [$0.key.a, $0.key.b] }, by: { $0 })
            let terminals = Set(incident.keys.filter { incident[$0]?.count == 1 })
            return Line(id: line.id, color: color, path: path, stations: stations, segments: segments, terminalIDs: terminals)
        }.sorted { MetroMapGeometry.lineOrder($0.id, $1.id) }
    }
}
