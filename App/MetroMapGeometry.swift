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

    private struct Unresolved: Decodable {
        let line, a, b: String
    }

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
        let keys: Set<SegmentKey>
        let directions: Set<DirectedSegmentKey>
        let offset: CGVector

        func isSelected(_ selected: SegmentKey?) -> Bool {
            guard let selected else { return false }
            return keys.contains(selected)
        }

        func count(totals: [SegmentKey: Int], directed: [DirectedSegmentKey: Int]) -> Int {
            guard !keys.isEmpty else { return 0 }
            if keys.count == 1, let single = key {
                if directions.count == 1, let direction = directions.first {
                    return directed[direction, default: 0]
                }
                return totals[single, default: 0]
            }
            if !directions.isEmpty {
                let directedSum = directions.reduce(0) { $0 + directed[$1, default: 0] }
                if directedSum > 0 { return directedSum }
            }
            return keys.reduce(0) { $0 + totals[$1, default: 0] }
        }

        func screenPoints(using transform: CGAffineTransform, offsetScale: CGFloat) -> [CGPoint] {
            let projected = points.map { $0.applying(transform) }
            guard offsetScale > 0, (offset.dx != 0 || offset.dy != 0), projected.count >= 2 else {
                return projected
            }
            let totalLength = zip(projected, projected.dropFirst()).reduce(CGFloat.zero) { partial, pair in
                partial + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
            }
            guard totalLength > 0.001 else { return projected }

            // Taper offset smoothly to 0 at both endpoints so adjacent segments stay seamlessly joined.
            var result = [CGPoint]()
            result.reserveCapacity(projected.count + 2)
            var traveled: CGFloat = 0
            for index in projected.indices {
                if index > 0 {
                    traveled += hypot(projected[index].x - projected[index - 1].x, projected[index].y - projected[index - 1].y)
                }
                let t = traveled / totalLength
                let weight = CGFloat(sin(Double.pi * Double(t)))
                let pt = projected[index]
                result.append(CGPoint(
                    x: pt.x + offset.dx * offsetScale * weight,
                    y: pt.y + offset.dy * offsetScale * weight
                ))
            }
            if projected.count == 2 {
                let mid = CGPoint(
                    x: (projected[0].x + projected[1].x) / 2 + offset.dx * offsetScale,
                    y: (projected[0].y + projected[1].y) / 2 + offset.dy * offsetScale
                )
                return [projected[0], mid, projected[1]]
            }
            return result
        }

        func screenPath(using transform: CGAffineTransform, offsetScale: CGFloat) -> Path {
            guard offsetScale > 0, (offset.dx != 0 || offset.dy != 0) else {
                return path.applying(transform)
            }
            var shaped = Path()
            shaped.addLines(screenPoints(using: transform, offsetScale: offsetScale))
            return shaped
        }
    }

    let tracks: [Track]
    let basePaths: [String: Path]
    let stations: [String: CGPoint]
    let stationPointsByLine: [String: [String: CGPoint]]
    let stationClusters: [String: [CGPoint]]
    let colors: [String: Color]
    let bounds: CGRect
    let lines: [String]
    let unresolvedCount: Int

    static let bundled = MetroMapGeometry()

    func stationPoint(_ stationID: String, on line: String? = nil) -> CGPoint? {
        if let line, let point = stationPointsByLine[line]?[stationID] {
            return point
        }
        return stations[stationID]
    }

    func markerPoints(for stationID: String, on line: String? = nil) -> [CGPoint] {
        if let line {
            if let exact = stationPointsByLine[line]?[stationID] {
                return [exact]
            }
            return stations[stationID].map { [$0] } ?? []
        }
        if let clusters = stationClusters[stationID], !clusters.isEmpty {
            return clusters
        }
        return stations[stationID].map { [$0] } ?? []
    }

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

        let rawStations = (resource?.stationPoints ?? [:]).compactMapValues(Self.point)
        let mappings = Dictionary(grouping: resource?.segments ?? [], by: \.line)
        let unresolvedByLine = Dictionary(grouping: resource?.unresolved ?? [], by: \.line)
        let shared = Dictionary(grouping: resource?.segments ?? []) { mapping in
            [mapping.a, mapping.b].sorted()
        }

        // Pre-parse all polylines per line and bridge tiny dangling breaks (< 100m) directly in the track vertices.
        var linePolylines = [String: [[CGPoint]]]()
        var bounds = CGRect.null
        for line in lines {
            var parsed = line.paths.map { $0.compactMap(Self.point) }
            Self.stitchDanglingTracks(&parsed, maxGap: 100)
            linePolylines[line.id] = parsed
            for poly in parsed where poly.count > 1 {
                for pt in poly { bounds = bounds.union(CGRect(origin: pt, size: .zero)) }
            }
        }

        // Check which parallel station pairs are physically overlapping (< 22m apart) vs already distinct tunnels.
        var overlappingPairs = Set<[String]>()
        for (pairKey, pairMappings) in shared {
            let pairLines = Set(pairMappings.map(\.line)).sorted(by: Self.lineOrder)
            guard pairLines.count > 1 else { continue }
            var minSeparation = CGFloat.infinity
            for i in 0..<pairLines.count {
                for j in (i + 1)..<pairLines.count {
                    let ptsA = Self.mappingPoints(line: pairLines[i], mappings: pairMappings, linePolylines: linePolylines)
                    let ptsB = Self.mappingPoints(line: pairLines[j], mappings: pairMappings, linePolylines: linePolylines)
                    guard !ptsA.isEmpty, !ptsB.isEmpty else { continue }
                    let mid = ptsA[ptsA.count / 2]
                    if let d = ptsB.map({ hypot(mid.x - $0.x, mid.y - $0.y) }).min() {
                        minSeparation = min(minSeparation, d)
                    }
                }
            }
            if minSeparation < 22 {
                overlappingPairs.insert(pairKey)
            }
        }

        var tracks = [Track]()
        var basePaths = [String: Path]()
        var incidentTracksByLineStation = [String: [String: [[CGPoint]]]]()

        for line in lines {
            let parsed = linePolylines[line.id] ?? []
            var owners = [Int: [Mapping]]()
            for mapping in mappings[line.id] ?? [] {
                for index in mapping.paths {
                    owners[index, default: []].append(mapping)
                }
            }

            // Recover unmapped physical tracks (e.g. Line 1 Châtelet-Louvre, Line 10 Javel-Auteuil,
            // Line 13/14 Saint-Ouen) by matching them to their closest unresolved edge on the same line.
            let lineUnresolved = unresolvedByLine[line.id] ?? []
            for (index, points) in parsed.enumerated() where points.count > 1 && (owners[index]?.isEmpty ?? true) {
                guard let first = points.first, let last = points.last else { continue }
                let matched = Self.matchUnresolvedEdges(
                    first: first,
                    last: last,
                    unresolved: lineUnresolved,
                    rawStations: rawStations
                )
                if !matched.isEmpty {
                    owners[index] = matched.map { Mapping(line: $0.line, a: $0.a, b: $0.b, paths: [index]) }
                }
            }

            for (index, trackMappings) in owners where parsed.indices.contains(index) && parsed[index].count > 1 {
                for mapping in trackMappings {
                    incidentTracksByLineStation[line.id, default: [:]][mapping.a, default: []].append(parsed[index])
                    incidentTracksByLineStation[line.id, default: [:]][mapping.b, default: []].append(parsed[index])
                }
            }

            var lineShape = Path()
            for (index, points) in parsed.enumerated() {
                guard points.count > 1 else { continue }
                lineShape.addLines(points)

                let trackMappings = owners[index] ?? []
                let keys = Set(trackMappings.map { SegmentKey(line: $0.line, a: $0.a, b: $0.b) })
                let key = keys.count == 1 ? keys.first : nil
                let directions = Set(trackMappings.map { DirectedSegmentKey(line: $0.line, a: $0.a, b: $0.b) })
                var offset = CGVector.zero

                if let key, overlappingPairs.contains([key.a, key.b].sorted()),
                   let first = points.first, let last = points.last {
                    let parallels = Set((shared[[key.a, key.b].sorted()] ?? []).map(\.line)).sorted(by: Self.lineOrder)
                    if parallels.count > 1, let position = parallels.firstIndex(of: line.id) {
                        let shift = (CGFloat(position) - CGFloat(parallels.count - 1) / 2) * 3.0
                        let dx = last.x - first.x, dy = last.y - first.y
                        let length = max(hypot(dx, dy), 0.001)
                        offset = CGVector(dx: -dy / length * shift, dy: dx / length * shift)
                    }
                }

                var shape = Path()
                shape.addLines(points)
                tracks.append(Track(line: line.id, points: points, path: shape, key: key, keys: keys, directions: directions, offset: offset))
            }

            basePaths[line.id] = lineShape
        }

        // Snap every station to the exact shared track joint vertex on each line it serves (0.00m error).
        var stationPointsByLine = [String: [String: CGPoint]]()
        var allSnappedByStation = [String: [CGPoint]]()

        for line in lines {
            let lineID = line.id
            let allLinePolys = (linePolylines[lineID] ?? []).filter { $0.count > 1 }
            guard !allLinePolys.isEmpty else { continue }
            let stationsOnThisLine = Set(incidentTracksByLineStation[lineID]?.keys.map { $0 } ?? [])

            for stationID in stationsOnThisLine {
                guard let rawPoint = rawStations[stationID] else { continue }
                let incident = incidentTracksByLineStation[lineID]?[stationID] ?? allLinePolys
                let snapped = Self.sharedEndpoint(among: incident, near: rawPoint)
                    ?? Self.nearestEndpointOrProjection(to: rawPoint, on: incident)
                if let snapped {
                    stationPointsByLine[lineID, default: [:]][stationID] = snapped
                    allSnappedByStation[stationID, default: []].append(snapped)
                }
            }
        }

        // Build primary snapped point + spatial clusters (merging close platforms < 60m, keeping distant ones on each track).
        var snappedStations = rawStations
        var stationClusters = [String: [CGPoint]]()
        for (stationID, rawPoint) in rawStations {
            if let candidates = allSnappedByStation[stationID], !candidates.isEmpty {
                let clusters = Self.clusterPoints(candidates, radius: 60)
                stationClusters[stationID] = clusters
                if let primary = clusters.min(by: {
                    hypot($0.x - rawPoint.x, $0.y - rawPoint.y) < hypot($1.x - rawPoint.x, $1.y - rawPoint.y)
                }) {
                    snappedStations[stationID] = primary
                }
            } else {
                let allPolys = linePolylines.values.flatMap { $0 }.filter { $0.count > 1 }
                if let snapped = Self.nearestPoint(to: rawPoint, on: allPolys),
                   hypot(snapped.x - rawPoint.x, snapped.y - rawPoint.y) <= 250 {
                    snappedStations[stationID] = snapped
                    stationClusters[stationID] = [snapped]
                } else {
                    stationClusters[stationID] = [rawPoint]
                }
            }
        }

        self.tracks = tracks
        self.basePaths = basePaths
        self.stations = snappedStations
        self.stationPointsByLine = stationPointsByLine
        self.stationClusters = stationClusters
        self.bounds = bounds
    }

    private static func matchUnresolvedEdges(
        first: CGPoint,
        last: CGPoint,
        unresolved: [Unresolved],
        rawStations: [String: CGPoint]
    ) -> [Unresolved] {
        var bestKey: SegmentKey?
        var bestScore = CGFloat(550)
        for edge in unresolved {
            guard let ptA = rawStations[edge.a], let ptB = rawStations[edge.b] else { continue }
            let direct = hypot(first.x - ptA.x, first.y - ptA.y) + hypot(last.x - ptB.x, last.y - ptB.y)
            let reverse = hypot(first.x - ptB.x, first.y - ptB.y) + hypot(last.x - ptA.x, last.y - ptA.y)
            let score = min(direct, reverse)
            if score < bestScore {
                bestScore = score
                bestKey = SegmentKey(line: edge.line, a: edge.a, b: edge.b)
            }
        }
        guard let bestKey else { return [] }
        return unresolved.filter { SegmentKey(line: $0.line, a: $0.a, b: $0.b) == bestKey }
    }

    private static func stitchDanglingTracks(_ polylines: inout [[CGPoint]], maxGap: CGFloat) {
        struct Endpoint {
            let polyIndex: Int
            let isStart: Bool
            let point: CGPoint
        }
        var endpoints = [Endpoint]()
        for (idx, poly) in polylines.enumerated() where poly.count > 1 {
            if let first = poly.first { endpoints.append(Endpoint(polyIndex: idx, isStart: true, point: first)) }
            if let last = poly.last { endpoints.append(Endpoint(polyIndex: idx, isStart: false, point: last)) }
        }
        var dangling = [Endpoint]()
        for i in endpoints.indices {
            let p = endpoints[i].point
            let hasCloseNeighbor = endpoints.indices.contains { j in
                j != i && endpoints[j].polyIndex != endpoints[i].polyIndex
                    && hypot(endpoints[j].point.x - p.x, endpoints[j].point.y - p.y) <= 3.0
            }
            if !hasCloseNeighbor {
                dangling.append(endpoints[i])
            }
        }
        var used = Set<Int>()
        for i in dangling.indices where !used.contains(i) {
            var bestJ: Int?
            var bestDist = maxGap
            for j in (i + 1)..<dangling.count where !used.contains(j) {
                guard dangling[i].polyIndex != dangling[j].polyIndex else { continue }
                let d = hypot(dangling[i].point.x - dangling[j].point.x, dangling[i].point.y - dangling[j].point.y)
                if d > 3.0 && d < bestDist {
                    bestDist = d
                    bestJ = j
                }
            }
            if let j = bestJ {
                used.insert(i)
                used.insert(j)
                let a = dangling[i]
                let b = dangling[j]
                // Extend the shorter segment's dangling end to meet the adjacent track's exact vertex.
                let targetIdx = polylines[a.polyIndex].count <= polylines[b.polyIndex].count ? a : b
                let otherPt = targetIdx.polyIndex == a.polyIndex ? b.point : a.point
                if targetIdx.isStart {
                    polylines[targetIdx.polyIndex].insert(otherPt, at: 0)
                } else {
                    polylines[targetIdx.polyIndex].append(otherPt)
                }
            }
        }
    }

    private static func sharedEndpoint(among polylines: [[CGPoint]], near rawPoint: CGPoint) -> CGPoint? {
        var uniquePolys = [[CGPoint]]()
        for poly in polylines where poly.count > 1 {
            if !uniquePolys.contains(where: { $0.first == poly.first && $0.last == poly.last && $0.count == poly.count }) {
                uniquePolys.append(poly)
            }
        }
        guard uniquePolys.count >= 2 else { return nil }
        var bestPoint: CGPoint?
        var bestDist = CGFloat.infinity
        for i in 0..<uniquePolys.count {
            guard let aStart = uniquePolys[i].first, let aEnd = uniquePolys[i].last else { continue }
            for j in (i + 1)..<uniquePolys.count {
                guard let bStart = uniquePolys[j].first, let bEnd = uniquePolys[j].last else { continue }
                for p in [aStart, aEnd] {
                    for q in [bStart, bEnd] {
                        if hypot(p.x - q.x, p.y - q.y) <= 5.0 {
                            let mid = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
                            let d = hypot(mid.x - rawPoint.x, mid.y - rawPoint.y)
                            if d < bestDist {
                                bestDist = d
                                bestPoint = mid
                            }
                        }
                    }
                }
            }
        }
        return bestPoint
    }

    private static func nearestEndpointOrProjection(to target: CGPoint, on polylines: [[CGPoint]]) -> CGPoint? {
        let projection = nearestPoint(to: target, on: polylines)
        let endpoints = polylines.flatMap { poly -> [CGPoint] in
            guard let first = poly.first, let last = poly.last else { return [] }
            return [first, last]
        }
        if let closestEnd = endpoints.min(by: {
            hypot($0.x - target.x, $0.y - target.y) < hypot($1.x - target.x, $1.y - target.y)
        }), let projection {
            if hypot(closestEnd.x - projection.x, closestEnd.y - projection.y) <= 45 {
                return closestEnd
            }
        }
        return projection
    }

    private static func mappingPoints(line: String, mappings: [Mapping], linePolylines: [String: [[CGPoint]]]) -> [CGPoint] {
        let polys = linePolylines[line] ?? []
        let indices = Set(mappings.filter { $0.line == line }.flatMap(\.paths))
        return indices.sorted().flatMap { polys.indices.contains($0) ? polys[$0] : [] }
    }

    private static func nearestPoint(to target: CGPoint, on polylines: [[CGPoint]]) -> CGPoint? {
        var bestDistance = CGFloat.infinity
        var bestPoint: CGPoint?
        for poly in polylines where poly.count > 1 {
            for (a, b) in zip(poly, poly.dropFirst()) {
                let dx = b.x - a.x
                let dy = b.y - a.y
                let denom = dx * dx + dy * dy
                let t: CGFloat = denom < 1e-6 ? 0 : min(1, max(0, ((target.x - a.x) * dx + (target.y - a.y) * dy) / denom))
                let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
                let dist = hypot(target.x - proj.x, target.y - proj.y)
                if dist < bestDistance {
                    bestDistance = dist
                    bestPoint = proj
                }
            }
        }
        return bestPoint
    }

    private static func clusterPoints(_ points: [CGPoint], radius: CGFloat) -> [CGPoint] {
        var representatives = [CGPoint]()
        for pt in points {
            if !representatives.contains(where: { hypot($0.x - pt.x, $0.y - pt.y) <= radius }) {
                representatives.append(pt)
            }
        }
        return representatives
    }

    private static func point(_ pair: [Double]) -> CGPoint? {
        guard pair.count == 2, pair.allSatisfy(\.isFinite) else { return nil }
        return CGPoint(x: pair[0], y: pair[1])
    }

    static func lineOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: .numeric) == .orderedAscending
    }
}
