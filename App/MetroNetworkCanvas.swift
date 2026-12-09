import SwiftUI

struct MetroNetworkCanvas: View {
    let transport: AtlasTransport
    let regional: [RegionalRail.Line]
    let geometry: MetroMapGeometry
    let catalogue: SegmentCatalogue
    let totals: [SegmentKey: Int]
    let directed: [DirectedSegmentKey: Int]
    let line: String?
    let selected: SegmentKey?
    let visitedOnly: Bool
    let onHit: ([SegmentKey]) -> Void

    private var displayedRail: [RegionalRail.Line] {
        regional.filter { line == nil || $0.id == line }
    }
    @Environment(\.colorScheme) private var scheme

    private struct Camera {
        var zoom: CGFloat = 1
        var offset = CGSize.zero
    }
    @State private var camera = Camera()
    @GestureState private var live: Camera?
    private var current: Camera { live ?? camera }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let transform = projection(size)
            Canvas { context, canvasSize in
                let metroTracks = transport.showsMetro ? geometry.tracks : []
                let visible = metroTracks.filter { line == nil || line == $0.line }
                let baseTone = scheme == .dark ? Color(red: 0.24, green: 0.34, blue: 0.35) : Color(red: 0.60, green: 0.66, blue: 0.68)
                for track in metroTracks {
                    let path = track.path.applying(shifted(transform, track))
                    let tone = line == track.line ? (geometry.colors[track.line] ?? baseTone).opacity(0.48) : baseTone.opacity(line == nil ? 1 : 0.3)
                    context.stroke(path, with: .color(tone), lineWidth: 1.4)
                }
                for rail in regional {
                    let isFocused = rail.id == line
                    let neutral = isFocused ? rail.color.opacity(0.48) : baseTone.opacity(line == nil ? 1 : 0.3)
                    context.stroke(rail.path.applying(transform), with: .color(neutral), lineWidth: 1.4)
                }
                for track in visible {
                    let count = track.count(totals: totals, directed: directed)
                    if count > 0 || track.key == selected && selected != nil {
                        drawSegment(track.path.applying(shifted(transform, track)), color: geometry.colors[track.line] ?? .mint,
                                    count: count, isSelected: track.key == selected, isFocused: track.line == line, in: context)
                    }
                }
                for rail in displayedRail {
                    for segment in rail.segments {
                        let count = totals[segment.key, default: 0]
                        if count > 0 || segment.key == selected {
                            drawSegment(segment.path.applying(transform), color: rail.color, count: count,
                                        isSelected: segment.key == selected, isFocused: rail.id == line, in: context)
                        }
                    }
                }
                regionalMarkers(in: context, size: canvasSize, transform: transform)
                labels(in: context, size: canvasSize, transform: transform)
            }
            .background(AtlasStyle.mapBackground)
            .contentShape(Rectangle())
            .gesture(movement(size))
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                let keys = hits(at: tap.location, transform: transform)
                if !keys.isEmpty { onHit(keys) }
            })
            .accessibilityLabel("巴黎交通路网")
            .accessibilityHint(transport == .metro ? "使用区间列表查看各站之间的乘坐次数" : "点按线路或打开区间列表查看相邻站")
            .overlay(alignment: .trailing) {
                VStack(spacing: 8) {
                    cameraControl("放大地图", icon: "plus") { zoom(by: 1.4) }
                    cameraControl("缩小地图", icon: "minus") { zoom(by: 1 / 1.4) }
                    cameraControl("复位地图", icon: "scope") { camera = Camera() }
                }.padding(.trailing, 16)
            }
            .clipped()
        }
        .onChange(of: transport) { _, _ in camera = Camera() }
        .onChange(of: line) { previous, next in
            if regional.contains(where: { $0.id == previous || $0.id == next }) { camera = Camera() }
        }
    }

    private var field: Color {
        scheme == .dark ? Color(red: 0.045, green: 0.105, blue: 0.11) : Color(red: 238/255, green: 242/255, blue: 245/255)
    }

    private func zoom(by multiplier: CGFloat) {
        let next = min(16, max(1, camera.zoom * multiplier))
        let ratio = next / camera.zoom
        camera = next == 1 ? Camera() : Camera(
            zoom: next, offset: CGSize(width: camera.offset.width * ratio, height: camera.offset.height * ratio)
        )
    }

    private func cameraControl(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .atlasGlass(radius: 22)
        .accessibilityLabel(title)
    }

    private func movement(_ size: CGSize) -> some Gesture {
        let gesture = DragGesture(minimumDistance: 4).simultaneously(with: MagnifyGesture())
        func updated(_ value: SimultaneousGesture<DragGesture, MagnifyGesture>.Value) -> Camera {
            let zoom = min(16, max(1, camera.zoom * (value.second?.magnification ?? 1)))
            let ratio = zoom / camera.zoom
            let anchor = value.second?.startAnchor ?? .center
            let delta = value.first?.translation ?? .zero
            let dx = size.width * (anchor.x - 0.5)
            let dy = size.height * (anchor.y - 0.5)
            return Camera(zoom: zoom, offset: CGSize(width: camera.offset.width * ratio + dx * (1-ratio) + delta.width,
                                                     height: camera.offset.height * ratio + dy * (1-ratio) + delta.height))
        }
        return gesture.updating($live) { value, state, _ in state = updated(value) }
            .onEnded { value in camera = updated(value) }
    }

    private var mapBounds: CGRect {
        let selected = regional.first { $0.id == line }
        return selected?.path.boundingRect ?? regional.reduce(transport.showsMetro ? geometry.bounds : .null) {
            $0.union($1.path.boundingRect)
        }
    }

    private func fitScale(_ size: CGSize) -> CGFloat {
        let bounds = mapBounds
        guard bounds.width > 0, bounds.height > 0, !bounds.isNull else { return 1 }
        return min(max(1, size.width - 30) / bounds.width, max(1, size.height - 36) / bounds.height)
    }

    private func projection(_ size: CGSize) -> CGAffineTransform {
        let bounds = mapBounds
        guard !bounds.isNull else { return .identity }
        let scale = fitScale(size) * current.zoom
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: size.width/2 + current.offset.width - center.x * scale,
                                 ty: size.height/2 + current.offset.height - center.y * scale)
    }

    private func shifted(_ transform: CGAffineTransform, _ track: MetroMapGeometry.Track) -> CGAffineTransform {
        transform.concatenating(CGAffineTransform(translationX: track.offset.dx, y: track.offset.dy))
    }

    private func drawSegment(_ path: Path, color: Color, count recordedCount: Int, isSelected: Bool,
                             isFocused: Bool, in context: GraphicsContext) {
        let count = visitedOnly && recordedCount > 0 ? 2 : recordedCount
        let width: CGFloat = count == 0 ? 1.4 : (count == 1 ? 2 : min(5, 2.4 + log2(CGFloat(count)) * 0.45))
        if isSelected { context.stroke(path, with: .color(.primary), lineWidth: width + 3) }
        if count >= 5 {
            var glow = context
            glow.addFilter(.blur(radius: 2))
            glow.stroke(path, with: .color(color.opacity(0.42)), lineWidth: width+2)
        }
        let strength = 1 - 0.5 / sqrt(Double(max(1, count)))
        let base = scheme == .dark ? Color(red: 0.24, green: 0.34, blue: 0.35) : Color(red: 0.60, green: 0.66, blue: 0.68)
        var ink = count > 0 ? color.opacity(strength) : base
        if isFocused && count == 0 { ink = color.opacity(0.48) }
        if scheme == .light && count > 0 {
            context.stroke(path, with: .color(.black.opacity(0.65)), style: StrokeStyle(lineWidth: width + 0.6, lineCap: .round, lineJoin: .round, dash: count == 1 ? [4, 3] : []))
        }
        context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: count == 1 ? [4, 3] : []))
        if count >= 5 { context.stroke(path, with: .color(.white.opacity(strength)), lineWidth: 0.9) }
    }

    private func isSelectedStation(_ station: RegionalRail.Station, on rail: RegionalRail.Line) -> Bool {
        selected?.line == rail.id && (selected?.a == station.id || selected?.b == station.id)
    }

    private func shows(_ station: RegionalRail.Station, on rail: RegionalRail.Line) -> Bool {
        if isSelectedStation(station, on: rail) { return true }
        if transport == .all && line == nil { return current.zoom >= 2.5 && station.major }
        return station.major || rail.terminalIDs.contains(station.id) || current.zoom >= (line == nil ? 3 : 1.8)
    }

    private func regionalMarkers(in context: GraphicsContext, size: CGSize, transform: CGAffineTransform) {
        let visible = CGRect(origin: .zero, size: size)
        var occupied = Set<[Int]>()
        for rail in displayedRail {
            for station in rail.stations where shows(station, on: rail) {
                let point = station.anchor.applying(transform)
                guard visible.contains(point) else { continue }
                let selected = isSelectedStation(station, on: rail)
                let tile = [Int(point.x / 14), Int(point.y / 14)]
                guard occupied.insert(tile).inserted || selected else { continue }
                let radius: CGFloat = selected ? 6 : (line == nil ? 2 : 3)
                let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                                                   width: radius * 2, height: radius * 2))
                context.fill(circle, with: .color(selected ? AtlasStyle.accent : field))
                context.stroke(circle, with: .color(selected ? .white : .white.opacity(line == nil ? 0.62 : 0.9)),
                               lineWidth: selected ? 2 : 1)
            }
        }
    }

    private func labels(in context: GraphicsContext, size: CGSize, transform: CGAffineTransform) {
        let visible = CGRect(origin: .zero, size: size)
        var occupied = [CGRect]()
        var names = Set<String>()
        let metroLabels = transport.showsMetro ? catalogue.anchors.compactMap { item -> (String, CGPoint, Bool)? in
            guard line.map(item.lines.contains) != false, current.zoom >= 1.8 || item.major,
                  let anchor = geometry.stations[item.station.id] else { return nil }
            return (item.station.name, anchor, true)
        } : []
        let railLabels = displayedRail.flatMap { rail in
            rail.stations.filter { shows($0, on: rail) }.map { ($0.name, $0.anchor, false, isSelectedStation($0, on: rail)) }
        }
        let selectedLabels = railLabels.filter { $0.3 }.map { ($0.0, $0.1, $0.2) }
        let otherLabels = railLabels.filter { !$0.3 }.map { ($0.0, $0.1, $0.2) }
        for (name, anchor, drawsMetroMarker) in selectedLabels + metroLabels + otherLabels where !names.contains(name) {
            let point = anchor.applying(transform)
            guard visible.contains(point) else { continue }
            let text = context.resolve(Text(verbatim: name).font(.caption2.weight(.medium)))
            let extent = text.measure(in: size)
            let x = point.x + 5 + extent.width < size.width ? point.x + 5 : point.x - 5 - extent.width
            let rect = CGRect(origin: CGPoint(x: x, y: point.y - extent.height/2), size: extent)
            guard visible.contains(rect), !occupied.contains(where: { $0.intersects(rect) }) else { continue }
            occupied.append(rect.insetBy(dx: -3, dy: -2))
            names.insert(name)
            if drawsMetroMarker {
                context.fill(Path(ellipseIn: CGRect(x: point.x-2, y: point.y-2, width: 4, height: 4)), with: .color(.primary))
            }
            context.fill(Path(roundedRect: rect.insetBy(dx: -1, dy: 0), cornerRadius: 2), with: .color(field.opacity(0.86)))
            context.draw(text, in: rect)
        }
    }

    private func hits(at tap: CGPoint, transform: CGAffineTransform) -> [SegmentKey] {
        var distances = [SegmentKey: CGFloat]()
        func evaluate(_ key: SegmentKey, points: [CGPoint], using transform: CGAffineTransform) {
            let point = tap.applying(transform.inverted())
            for (a, b) in zip(points, points.dropFirst()) {
                let dx = b.x - a.x, dy = b.y - a.y
                let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / max(0.0000001, dx * dx + dy * dy)))
                let distance = hypot(point.x - a.x - t * dx, point.y - a.y - t * dy) * transform.a
                if distance <= 12 { distances[key] = min(distances[key] ?? .infinity, distance) }
            }
        }
        if transport.showsMetro {
            for track in geometry.tracks where line == nil || line == track.line {
                if let key = track.key { evaluate(key, points: track.points, using: shifted(transform, track)) }
            }
        }
        for rail in displayedRail {
            for segment in rail.segments { evaluate(segment.key, points: segment.points, using: transform) }
        }
        guard let closest = distances.values.min() else { return [] }
        return distances.filter { $0.value <= closest + 4 }.sorted {
            if $0.value != $1.value { return $0.value < $1.value }
            return ($0.key.line, $0.key.a, $0.key.b) < ($1.key.line, $1.key.a, $1.key.b)
        }.map(\.key)
    }
}
