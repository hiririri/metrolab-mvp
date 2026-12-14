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
    let labelDensity: AtlasLabelDensity
    let resetToken: Int
    let onHit: ([SegmentKey]) -> Void

    private var displayedRail: [RegionalRail.Line] {
        regional.filter { line == nil || $0.id == line }
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Camera: Equatable {
        var zoom: CGFloat = 1
        var offset = CGSize.zero
    }

    @State private var camera = Camera()
    @State private var live: Camera?
    @GestureState private var isGestureActive = false

    @State private var dragStartCamera: Camera?
    @State private var didMoveInGesture = false
    @State private var isOneHandZoomArmed = false
    @State private var isOneHandZoomDragging = false
    @State private var oneHandAnchor = CGPoint.zero
    @State private var lastTapDate: Date?
    @State private var lastTapLocation: CGPoint?
    @State private var pendingSingleTapTask: Task<Void, Never>?
    @State private var oneHandFeedback = 0

    private var current: Camera { live ?? camera }

    private var isCameraModified: Bool {
        current.zoom > 1.02 || abs(current.offset.width) > 2 || abs(current.offset.height) > 2
    }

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
                    let tone = line == track.line ? (geometry.colors[track.line] ?? baseTone).opacity(0.48) : baseTone.opacity(line == nil ? 1 : 0.26)
                    context.stroke(path, with: .color(tone), lineWidth: line == track.line ? 2.0 : 1.4)
                }

                for rail in regional {
                    let isFocused = rail.id == line
                    let neutral = isFocused ? rail.color.opacity(0.48) : baseTone.opacity(line == nil ? 1 : 0.26)
                    context.stroke(rail.path.applying(transform), with: .color(neutral), lineWidth: isFocused ? 2.0 : 1.4)
                }

                for track in visible {
                    let count = track.count(totals: totals, directed: directed)
                    if count > 0 || (track.key == selected && selected != nil) {
                        drawSegment(
                            track.path.applying(shifted(transform, track)),
                            color: geometry.colors[track.line] ?? .mint,
                            count: count,
                            isSelected: track.key == selected,
                            isFocused: track.line == line,
                            in: context
                        )
                    }
                }

                for rail in displayedRail {
                    for segment in rail.segments {
                        let count = totals[segment.key, default: 0]
                        if count > 0 || segment.key == selected {
                            drawSegment(
                                segment.path.applying(transform),
                                color: rail.color,
                                count: count,
                                isSelected: segment.key == selected,
                                isFocused: rail.id == line,
                                in: context
                            )
                        }
                    }
                }

                regionalMarkers(in: context, size: canvasSize, transform: transform)
                labels(in: context, size: canvasSize, transform: transform)
            }
            .background(AtlasStyle.mapBackground)
            .contentShape(Rectangle())
            .gesture(mapInteraction(size: size, transform: transform))
            .sensoryFeedback(.selection, trigger: oneHandFeedback)
            .accessibilityLabel("巴黎交通路网")
            .accessibilityHint("单指拖动平移，双指捏合或双击后上下滑动缩放，点按线路查看区间次数")
            .accessibilityAction(named: "放大地图") { zoom(by: 1.6, in: size) }
            .accessibilityAction(named: "缩小地图") { zoom(by: 1 / 1.6, in: size) }
            .accessibilityAction(named: "复位地图") { resetCamera() }
            .overlay(alignment: .trailing) {
                VStack(spacing: 8) {
                    if isOneHandZoomDragging {
                        Text(String(format: "%.1f×", current.zoom))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AtlasStyle.accent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .atlasGlass(radius: 16)
                            .transition(.opacity)
                            .accessibilityHidden(true)
                    }
                    if isCameraModified {
                        cameraControl("复位地图", icon: "scope", highlighted: true) {
                            resetCamera()
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isCameraModified)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isOneHandZoomDragging)
                .padding(.trailing, 14)
            }
            .clipped()
        }
        .onChange(of: isGestureActive) { _, active in
            if !active && dragStartCamera != nil {
                cancelTransientGesture()
            }
        }
        .onChange(of: transport) { _, _ in resetCamera() }
        .onChange(of: line) { _, _ in resetCamera() }
        .onChange(of: resetToken) { _, _ in resetCamera() }
        .onDisappear {
            pendingSingleTapTask?.cancel()
            pendingSingleTapTask = nil
            cancelTransientGesture()
        }
    }

    private var field: Color {
        scheme == .dark ? Color(red: 0.045, green: 0.105, blue: 0.11) : Color(red: 238/255, green: 242/255, blue: 245/255)
    }

    private func resetCamera() {
        pendingSingleTapTask?.cancel()
        pendingSingleTapTask = nil
        cancelTransientGesture()
        applyCamera(Camera())
    }

    private func cancelTransientGesture() {
        live = nil
        dragStartCamera = nil
        didMoveInGesture = false
        isOneHandZoomArmed = false
        isOneHandZoomDragging = false
    }

    private func applyCamera(_ next: Camera) {
        if reduceMotion {
            camera = next
        } else {
            withAnimation(.easeOut(duration: 0.24)) {
                camera = next
            }
        }
    }

    private func visualCenter(in size: CGSize) -> CGPoint {
        let insets = viewportInsets(for: size)
        let centerY = insets.top + (size.height - insets.top - insets.bottom) / 2
        return CGPoint(x: size.width / 2, y: centerY)
    }

    private func clamped(_ target: Camera, in size: CGSize) -> Camera {
        let zoom = min(16, max(1, target.zoom))
        if zoom <= 1.01 {
            return Camera(zoom: 1, offset: .zero)
        }
        let maxX = size.width * (zoom - 0.6) * 0.55
        let maxY = size.height * (zoom - 0.6) * 0.55
        let width = min(maxX, max(-maxX, target.offset.width))
        let height = min(maxY, max(-maxY, target.offset.height))
        return Camera(zoom: zoom, offset: CGSize(width: width, height: height))
    }

    private func zoom(by multiplier: CGFloat, in size: CGSize) {
        let nextZoom = min(16, max(1, camera.zoom * multiplier))
        let ratio = nextZoom / camera.zoom
        let next = Camera(
            zoom: nextZoom,
            offset: CGSize(width: camera.offset.width * ratio, height: camera.offset.height * ratio)
        )
        applyCamera(clamped(next, in: size))
    }

    private func zoomed(from base: Camera, factor: CGFloat, around anchor: CGPoint, in size: CGSize) -> Camera {
        let nextZoom = min(16, max(1, base.zoom * factor))
        let ratio = nextZoom / base.zoom
        let center = visualCenter(in: size)
        let dx = anchor.x - center.x
        let dy = anchor.y - center.y
        let raw = Camera(
            zoom: nextZoom,
            offset: CGSize(
                width: base.offset.width * ratio + dx * (1 - ratio),
                height: base.offset.height * ratio + dy * (1 - ratio)
            )
        )
        return clamped(raw, in: size)
    }

    private func handleDoubleTap(at location: CGPoint, size: CGSize) {
        if camera.zoom >= 2.6 {
            resetCamera()
            return
        }
        applyCamera(zoomed(from: camera, factor: 2.2, around: location, in: size))
    }

    private func cameraControl(_ title: String, icon: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(highlighted ? AtlasStyle.accent : .white.opacity(0.92))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .atlasGlass(radius: 22)
        .accessibilityLabel(title)
    }

    private func mapInteraction(size: CGSize, transform: CGAffineTransform) -> some Gesture {
        let gesture = DragGesture(minimumDistance: 0).simultaneously(with: MagnifyGesture())
        return gesture
            .updating($isGestureActive) { _, state, _ in
                state = true
            }
            .onChanged { value in
                handleGestureChanged(value, size: size)
            }
            .onEnded { value in
                handleGestureEnded(value, size: size, transform: transform)
            }
    }

    private func handleGestureChanged(_ value: SimultaneousGesture<DragGesture, MagnifyGesture>.Value, size: CGSize) {
        let drag = value.first
        let pinch = value.second

        if dragStartCamera == nil {
            dragStartCamera = camera
            didMoveInGesture = false
            isOneHandZoomDragging = false

            if pinch == nil, let start = drag?.startLocation, let lastDate = lastTapDate, let lastLoc = lastTapLocation {
                let withinTime = Date.now.timeIntervalSince(lastDate) <= 0.34
                let withinDistance = hypot(start.x - lastLoc.x, start.y - lastLoc.y) <= 52
                if withinTime && withinDistance {
                    pendingSingleTapTask?.cancel()
                    pendingSingleTapTask = nil
                    isOneHandZoomArmed = true
                    oneHandAnchor = start
                } else {
                    isOneHandZoomArmed = false
                }
            } else {
                isOneHandZoomArmed = false
            }
        }

        let base = dragStartCamera ?? camera

        if let pinch {
            pendingSingleTapTask?.cancel()
            pendingSingleTapTask = nil
            lastTapDate = nil
            isOneHandZoomArmed = false
            isOneHandZoomDragging = false
            didMoveInGesture = true

            let anchorPoint = CGPoint(x: size.width * pinch.startAnchor.x, y: size.height * pinch.startAnchor.y)
            var next = zoomed(from: base, factor: pinch.magnification, around: anchorPoint, in: size)
            let delta = drag?.translation ?? .zero
            next.offset.width += delta.width
            next.offset.height += delta.height
            live = clamped(next, in: size)
            return
        }

        guard let drag else { return }
        let distance = hypot(drag.translation.width, drag.translation.height)

        if isOneHandZoomArmed {
            guard distance >= 6 || isOneHandZoomDragging else { return }
            if !isOneHandZoomDragging {
                isOneHandZoomDragging = true
                oneHandFeedback += 1
            }
            didMoveInGesture = true
            let factor = CGFloat(pow(2.0, Double(drag.translation.height) / 140.0))
            live = zoomed(from: base, factor: factor, around: oneHandAnchor, in: size)
            return
        }

        guard distance >= 6 || didMoveInGesture else { return }
        if !didMoveInGesture {
            didMoveInGesture = true
            pendingSingleTapTask?.cancel()
            pendingSingleTapTask = nil
            lastTapDate = nil
        }

        let raw = Camera(
            zoom: base.zoom,
            offset: CGSize(
                width: base.offset.width + drag.translation.width,
                height: base.offset.height + drag.translation.height
            )
        )
        live = clamped(raw, in: size)
    }

    private func handleGestureEnded(
        _ value: SimultaneousGesture<DragGesture, MagnifyGesture>.Value,
        size: CGSize,
        transform: CGAffineTransform
    ) {
        let wasArmed = isOneHandZoomArmed
        let wasMoved = didMoveInGesture
        let anchor = oneHandAnchor
        let finalCamera = live
        let tapLocation = value.first?.location

        cancelTransientGesture()

        if let finalCamera {
            camera = finalCamera
            lastTapDate = nil
            lastTapLocation = nil
            return
        }

        if wasArmed && !wasMoved {
            lastTapDate = nil
            lastTapLocation = nil
            handleDoubleTap(at: anchor, size: size)
            return
        }

        if !wasMoved, value.second == nil, let tapLocation {
            lastTapDate = .now
            lastTapLocation = tapLocation
            pendingSingleTapTask?.cancel()
            pendingSingleTapTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(270))
                guard !Task.isCancelled else { return }
                let keys = hits(at: tapLocation, transform: transform)
                if !keys.isEmpty {
                    onHit(keys)
                }
            }
        }
    }

    private var mapBounds: CGRect {
        if let line {
            if let rail = regional.first(where: { $0.id == line }) {
                return rail.path.boundingRect
            }
            if transport.showsMetro {
                let lineBounds = geometry.tracks
                    .filter { $0.line == line }
                    .reduce(CGRect.null) { $0.union($1.path.boundingRect) }
                if !lineBounds.isNull, lineBounds.width > 0 || lineBounds.height > 0 {
                    return lineBounds
                }
            }
        }
        return regional.reduce(transport.showsMetro ? geometry.bounds : .null) {
            $0.union($1.path.boundingRect)
        }
    }

    private func viewportInsets(for size: CGSize) -> (top: CGFloat, bottom: CGFloat) {
        let top = min(145, size.height * 0.21)
        let bottom = min(185, size.height * 0.26)
        return (top, bottom)
    }

    private func fitScale(_ size: CGSize) -> CGFloat {
        let bounds = mapBounds
        guard bounds.width > 0, bounds.height > 0, !bounds.isNull else { return 1 }
        let insets = viewportInsets(for: size)
        let usableWidth = max(40, size.width - 56)
        let usableHeight = max(60, size.height - insets.top - insets.bottom - 24)
        return min(usableWidth / bounds.width, usableHeight / bounds.height)
    }

    private func projection(_ size: CGSize) -> CGAffineTransform {
        let bounds = mapBounds
        guard !bounds.isNull else { return .identity }
        let insets = viewportInsets(for: size)
        let scale = fitScale(size) * current.zoom
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let visualCenterY = insets.top + (size.height - insets.top - insets.bottom) / 2
        return CGAffineTransform(
            a: scale, b: 0, c: 0, d: scale,
            tx: size.width / 2 + current.offset.width - center.x * scale,
            ty: visualCenterY + current.offset.height - center.y * scale
        )
    }

    private func shifted(_ transform: CGAffineTransform, _ track: MetroMapGeometry.Track) -> CGAffineTransform {
        transform.concatenating(CGAffineTransform(translationX: track.offset.dx, y: track.offset.dy))
    }

    private func drawSegment(_ path: Path, color: Color, count recordedCount: Int, isSelected: Bool,
                             isFocused: Bool, in context: GraphicsContext) {
        let count = visitedOnly && recordedCount > 0 ? 2 : recordedCount
        let width: CGFloat = count == 0 ? 1.8 : (count == 1 ? 2.4 : min(5.2, 2.5 + log2(CGFloat(count)) * 0.45))
        if isSelected {
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: width + 4, lineCap: .round, lineJoin: .round))
        }
        if count >= 5 {
            var glow = context
            glow.addFilter(.blur(radius: 2.2))
            glow.stroke(path, with: .color(color.opacity(0.45)), lineWidth: width + 2.5)
        }
        let strength = 1 - 0.5 / sqrt(Double(max(1, count)))
        let base = scheme == .dark ? Color(red: 0.24, green: 0.34, blue: 0.35) : Color(red: 0.60, green: 0.66, blue: 0.68)
        var ink = count > 0 ? color.opacity(strength) : base
        if isFocused && count == 0 { ink = color.opacity(0.55) }
        if scheme == .light && count > 0 {
            context.stroke(path, with: .color(.black.opacity(0.65)), style: StrokeStyle(lineWidth: width + 0.6, lineCap: .round, lineJoin: .round, dash: count == 1 ? [4, 3] : []))
        }
        context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: count == 1 ? [4, 3] : []))
        if count >= 5 { context.stroke(path, with: .color(.white.opacity(strength)), lineWidth: 0.9) }
    }

    private func isSelectedStation(_ station: RegionalRail.Station, on rail: RegionalRail.Line) -> Bool {
        selected?.line == rail.id && (selected?.a == station.id || selected?.b == station.id)
    }

    private func isSelectedMetroStation(_ stationID: String) -> Bool {
        guard let selected, AtlasTransport.mode(for: selected.line) == .metro else { return false }
        return selected.a == stationID || selected.b == stationID
    }

    private func shows(_ station: RegionalRail.Station, on rail: RegionalRail.Line) -> Bool {
        if isSelectedStation(station, on: rail) { return true }
        switch labelDensity {
        case .hidden:
            return false
        case .hubsOnly:
            return station.major || rail.terminalIDs.contains(station.id)
        case .auto:
            if transport == .all && line == nil { return current.zoom >= 2.5 && station.major }
            return station.major || rail.terminalIDs.contains(station.id) || current.zoom >= (line == nil ? 3 : 1.8)
        }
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
                let radius: CGFloat = selected ? 6 : (line == nil ? 2.2 : 3)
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

        let metroLabels: [(String, CGPoint, Bool, Bool)] = transport.showsMetro ? catalogue.anchors.compactMap { item in
            let isEndpoint = isSelectedMetroStation(item.station.id)
            guard line.map(item.lines.contains) != false || isEndpoint,
                  let anchor = geometry.stations[item.station.id] else { return nil }
            if !isEndpoint {
                switch labelDensity {
                case .hidden: return nil
                case .hubsOnly: guard item.major else { return nil }
                case .auto: guard current.zoom >= 1.8 || item.major || (line != nil && current.zoom >= 1.25) else { return nil }
                }
            }
            return (item.station.name, anchor, true, isEndpoint)
        } : []

        let railLabels: [(String, CGPoint, Bool, Bool)] = displayedRail.flatMap { rail in
            rail.stations.filter { shows($0, on: rail) }.map {
                ($0.name, $0.anchor, false, isSelectedStation($0, on: rail))
            }
        }

        let prioritized = (metroLabels + railLabels).filter(\.3)
        let standard = (metroLabels + railLabels).filter { !$0.3 }

        for (name, anchor, drawsMetroMarker, isEndpoint) in prioritized + standard where !names.contains(name) {
            let point = anchor.applying(transform)
            guard visible.contains(point) else { continue }
            let text = context.resolve(
                Text(verbatim: name)
                    .font(.caption2.weight(isEndpoint ? .bold : .medium))
                    .foregroundStyle(isEndpoint ? AtlasStyle.accent : .primary)
            )
            let extent = text.measure(in: size)
            let x = point.x + 6 + extent.width < size.width ? point.x + 6 : point.x - 6 - extent.width
            let rect = CGRect(origin: CGPoint(x: x, y: point.y - extent.height / 2), size: extent)
            guard visible.contains(rect), !occupied.contains(where: { $0.intersects(rect) }) else { continue }
            occupied.append(rect.insetBy(dx: -3, dy: -2))
            names.insert(name)
            if drawsMetroMarker {
                let r: CGFloat = isEndpoint ? 4 : 2.2
                context.fill(
                    Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                    with: .color(isEndpoint ? AtlasStyle.accent : .primary)
                )
            }
            context.fill(Path(roundedRect: rect.insetBy(dx: -2, dy: -1), cornerRadius: 3), with: .color(field.opacity(0.88)))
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
                if distance <= 16 { distances[key] = min(distances[key] ?? .infinity, distance) }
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
        return distances.filter { $0.value <= closest + 5 }.sorted {
            if $0.value != $1.value { return $0.value < $1.value }
            return ($0.key.line, $0.key.a, $0.key.b) < ($1.key.line, $1.key.a, $1.key.b)
        }.map(\.key)
    }
}
