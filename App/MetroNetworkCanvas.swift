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
    var topClearance: CGFloat = 120
    var bottomClearance: CGFloat = 180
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
                let strokeScale = zoomStrokeScale
                let colorHint = zoomColorHint
                let parallelOffsetScale: CGFloat = line == nil ? (1 + (strokeScale - 1) * 0.75) : 0

                // Pass 1: Draw all base track casings strictly underneath all strokes so station joints stay seamless.
                if current.zoom >= 2.2 {
                    if transport.showsMetro {
                        for lineID in geometry.lines where line == nil || line == lineID {
                            guard let basePath = geometry.basePaths[lineID] else { continue }
                            let isFocused = line == lineID
                            let baseWidth: CGFloat = (isFocused ? 2.3 : 1.5) * strokeScale
                            context.stroke(
                                basePath.applying(transform),
                                with: .color(field.opacity(0.62)),
                                style: StrokeStyle(lineWidth: baseWidth + 1.8, lineCap: .round, lineJoin: .round)
                            )
                        }
                    }
                    for rail in regional where line == nil || line == rail.id {
                        let isFocused = rail.id == line
                        let railWidth: CGFloat = (isFocused ? 2.2 : 1.5) * strokeScale
                        context.stroke(
                            rail.path.applying(transform),
                            with: .color(field.opacity(0.62)),
                            style: StrokeStyle(lineWidth: railWidth + 1.8, lineCap: .round, lineJoin: .round)
                        )
                    }
                }

                // Pass 2: Draw continuous per-line base strokes (unfocused lines first, focused line on top).
                if transport.showsMetro {
                    let orderedMetroLines = geometry.lines.sorted { ($0 == line ? 1 : 0) < ($1 == line ? 1 : 0) }
                    for lineID in orderedMetroLines {
                        guard let basePath = geometry.basePaths[lineID] else { continue }
                        let transformed = basePath.applying(transform)
                        let isFocused = line == lineID
                        let trackColor = geometry.colors[lineID] ?? baseTone
                        let baseWidth: CGFloat = (isFocused ? 2.5 : 1.5) * strokeScale
                        let tone: Color = isFocused
                            ? trackColor.opacity(0.58)
                            : (line != nil ? baseTone.opacity(0.15) : baseTone.opacity(0.95))
                        context.stroke(transformed, with: .color(tone), style: StrokeStyle(lineWidth: baseWidth, lineCap: .round, lineJoin: .round))
                        if line == nil && colorHint > 0.01 {
                            context.stroke(transformed, with: .color(trackColor.opacity(colorHint)), style: StrokeStyle(lineWidth: baseWidth, lineCap: .round, lineJoin: .round))
                        }
                    }
                }

                let orderedRegional = regional.sorted { ($0.id == line ? 1 : 0) < ($1.id == line ? 1 : 0) }
                for rail in orderedRegional {
                    let isFocused = rail.id == line
                    let neutral = isFocused ? rail.color.opacity(0.58) : baseTone.opacity(line == nil ? 0.95 : 0.15)
                    let railWidth: CGFloat = (isFocused ? 2.4 : 1.5) * strokeScale
                    context.stroke(rail.path.applying(transform), with: .color(neutral), style: StrokeStyle(lineWidth: railWidth, lineCap: .round, lineJoin: .round))
                }

                // Pass 3: Draw visited/selected segment casings together before colored strokes
                // so matte enamel lines separate cleanly from unvisited crossings at all zoom levels.
                for track in visible {
                    let count = track.count(totals: totals, directed: directed)
                    if count > 0 || track.isSelected(selected) {
                        let path = track.screenPath(using: transform, offsetScale: parallelOffsetScale)
                        drawSegmentCasing(path, count: count, strokeScale: strokeScale, zoom: current.zoom, in: context)
                    }
                }
                for rail in displayedRail {
                    for segment in rail.segments {
                        let count = totals[segment.key, default: 0]
                        if count > 0 || segment.key == selected {
                            drawSegmentCasing(segment.path.applying(transform), count: count, strokeScale: strokeScale, zoom: current.zoom, in: context)
                        }
                    }
                }

                // Pass 4: Draw visited/selected matte enamel segment strokes cleanly on top.
                for track in visible {
                    let count = track.count(totals: totals, directed: directed)
                    if count > 0 || track.isSelected(selected) {
                        let path = track.screenPath(using: transform, offsetScale: parallelOffsetScale)
                        drawSegment(
                            path,
                            color: geometry.colors[track.line] ?? .mint,
                            count: count,
                            isSelected: track.isSelected(selected),
                            isFocused: track.line == line,
                            strokeScale: strokeScale,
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
                                strokeScale: strokeScale,
                                in: context
                            )
                        }
                    }
                }

                // Pass 5 & 6: Zero-flicker track-snapped station markers and minimal cartographic labels.
                let visitedStations = visitedStationIDs
                metroMarkers(in: context, size: canvasSize, transform: transform, strokeScale: strokeScale, visitedStations: visitedStations)
                regionalMarkers(in: context, size: canvasSize, transform: transform, strokeScale: strokeScale, visitedStations: visitedStations)
                labels(in: context, size: canvasSize, transform: transform)
            }
            .background(AtlasStyle.mapBackground)
            .contentShape(Rectangle())
            .gesture(mapInteraction(size: size, transform: transform))
            .sensoryFeedback(.selection, trigger: oneHandFeedback)
            .accessibilityLabel(L10n.t(zh: "巴黎交通路网", en: "Paris Transit Network", fr: "Réseau de transport parisien"))
            .accessibilityHint(L10n.t(
                zh: "单指拖动平移，双指捏合或双击后上下滑动缩放，点按线路查看区间次数",
                en: "Drag to pan, pinch or double-tap and drag vertically to zoom, tap a line to inspect segment counts",
                fr: "Glissez pour déplacer, pincez ou touchez deux fois puis glissez pour zoomer, touchez une ligne pour voir les tronçons"
            ))
            .accessibilityAction(named: L10n.t(zh: "放大地图", en: "Zoom In", fr: "Zoomer")) { zoom(by: 1.6, in: size) }
            .accessibilityAction(named: L10n.t(zh: "缩小地图", en: "Zoom Out", fr: "Dézoomer")) { zoom(by: 1 / 1.6, in: size) }
            .accessibilityAction(named: L10n.t(zh: "复位地图", en: "Reset Map", fr: "Réinitialiser la carte")) { resetCamera() }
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
                        cameraControl(L10n.t(zh: "复位地图", en: "Reset Map", fr: "Réinitialiser la carte"), icon: "scope", highlighted: true) {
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
        let maxX = max(size.width * 0.28, size.width * (zoom - 0.6) * 0.55)
        let maxY = max(size.height * 0.28, size.height * (zoom - 0.6) * 0.55)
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
        let rawTop = max(topClearance, size.height * 0.14)
        let rawBottom = max(bottomClearance, size.height * 0.19)
        let maxCombined = size.height * 0.68
        let combined = rawTop + rawBottom
        if combined > maxCombined && combined > 0 {
            let ratio = maxCombined / combined
            return (rawTop * ratio, rawBottom * ratio)
        }
        return (rawTop, rawBottom)
    }

    private func fitScale(_ size: CGSize) -> CGFloat {
        let bounds = mapBounds
        guard bounds.width > 0, bounds.height > 0, !bounds.isNull else { return 1 }
        let insets = viewportInsets(for: size)
        let horizontalPadding: CGFloat = line != nil ? 76 : 56
        let verticalPadding: CGFloat = line != nil ? 36 : 24
        let usableWidth = max(40, size.width - horizontalPadding)
        let usableHeight = max(60, size.height - insets.top - insets.bottom - verticalPadding)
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

    private var zoomStrokeScale: CGFloat {
        CGFloat(min(2.35, pow(max(1.0, Double(current.zoom)), 0.36)))
    }

    private var zoomColorHint: Double {
        let ramp = (Double(current.zoom) - 1.5) / 3.5
        return min(0.32, max(0.0, ramp * 0.32))
    }

    private func drawSegmentCasing(_ path: Path, count recordedCount: Int, strokeScale: CGFloat, zoom: CGFloat, in context: GraphicsContext) {
        let count = visitedOnly && recordedCount > 0 ? 2 : recordedCount
        let baseWidth: CGFloat = count == 0 ? 1.6 : (count == 1 ? 2.1 : (count < 5 ? min(3.8, 2.7 + log2(CGFloat(count)) * 0.42) : min(5.0, 3.8 + log2(CGFloat(count)) * 0.32)))
        let width = baseWidth * strokeScale
        let extra: CGFloat = zoom >= 1.8
            ? (count >= 5 ? 2.8 : 2.0)
            : (count >= 5 ? 1.8 : 1.2)
        context.stroke(
            path,
            with: .color(field.opacity(count >= 5 ? 0.9 : 0.78)),
            style: StrokeStyle(lineWidth: width + extra, lineCap: .round, lineJoin: .round)
        )
    }

    private func drawSegment(_ path: Path, color: Color, count recordedCount: Int, isSelected: Bool,
                             isFocused: Bool, strokeScale: CGFloat, in context: GraphicsContext) {
        let count = visitedOnly && recordedCount > 0 ? 2 : recordedCount
        let baseWidth: CGFloat
        if count == 0 {
            baseWidth = 1.6
        } else if count == 1 {
            baseWidth = 2.1
        } else if count < 5 {
            baseWidth = min(3.8, 2.7 + log2(CGFloat(count)) * 0.42)
        } else {
            baseWidth = min(5.0, 3.8 + log2(CGFloat(count)) * 0.32)
        }
        let width = baseWidth * strokeScale
        let dash: [CGFloat] = count == 1 ? [4.5 * strokeScale, 3.5 * strokeScale] : []

        if isSelected {
            context.stroke(
                path,
                with: .color(AtlasStyle.ticketPaper.opacity(0.92)),
                style: StrokeStyle(lineWidth: width + 3.2, lineCap: .round, lineJoin: .round)
            )
        }

        let base = scheme == .dark ? Color(red: 0.23, green: 0.32, blue: 0.34) : Color(red: 0.60, green: 0.66, blue: 0.68)
        let inkAlpha: Double = count == 1 ? 0.78 : (count < 5 ? 0.92 : 1.0)
        var ink = count > 0 ? color.opacity(inkAlpha) : base
        if isFocused && count == 0 { ink = color.opacity(0.46) }

        if scheme == .light && count > 0 {
            context.stroke(
                path,
                with: .color(.black.opacity(0.55)),
                style: StrokeStyle(lineWidth: width + 0.6, lineCap: .round, lineJoin: .round, dash: dash)
            )
        }

        // Matte enamel track band (no neon blur bloom).
        context.stroke(
            path,
            with: .color(ink),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash)
        )

        // For 5+ rides, add a restrained warm parchment center groove like an embossed enamel double-rail.
        if count >= 5 {
            context.stroke(
                path,
                with: .color(AtlasStyle.ticketPaper.opacity(0.42)),
                style: StrokeStyle(lineWidth: 0.85 * strokeScale, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func isSelectedStation(_ station: RegionalRail.Station, on rail: RegionalRail.Line) -> Bool {
        selected?.line == rail.id && (selected?.a == station.id || selected?.b == station.id)
    }

    private func isSelectedMetroStation(_ stationID: String) -> Bool {
        guard let selected, AtlasTransport.mode(for: selected.line) == .metro else { return false }
        return selected.a == stationID || selected.b == stationID
    }

    private var visitedStationIDs: Set<String> {
        var ids = Set<String>()
        for (key, count) in totals where count > 0 {
            ids.insert(key.a)
            ids.insert(key.b)
        }
        return ids
    }

    private func smoothStep(from edge0: CGFloat, to edge1: CGFloat, value: CGFloat) -> Double {
        guard edge1 > edge0 else { return value >= edge1 ? 1 : 0 }
        let t = min(1, max(0, (value - edge0) / (edge1 - edge0)))
        return Double(t * t * (3 - 2 * t))
    }

    private func shows(_ station: RegionalRail.Station, on rail: RegionalRail.Line) -> Bool {
        if isSelectedStation(station, on: rail) { return true }
        switch labelDensity {
        case .hidden:
            return false
        case .hubsOnly:
            return station.major || rail.terminalIDs.contains(station.id)
        case .auto:
            if transport == .all && line == nil { return current.zoom >= 2.8 && station.major }
            return station.major || rail.terminalIDs.contains(station.id) || current.zoom >= (line == nil ? 3.8 : 2.2)
        }
    }

    private func metroMarkers(
        in context: GraphicsContext,
        size: CGSize,
        transform: CGAffineTransform,
        strokeScale: CGFloat,
        visitedStations: Set<String>
    ) {
        guard transport.showsMetro else { return }
        let visible = CGRect(origin: .zero, size: size).insetBy(dx: -18, dy: -18)
        let scale = max(transform.a, 0.0001)
        // World-space spacing is 100% invariant under panning -> eliminates all marker flickering.
        let minScreenSpacing: CGFloat = current.zoom >= 3.4 ? 14 : (current.zoom >= 2.0 ? 18 : 26)
        let minWorldSpacing = minScreenSpacing / scale
        var placedWorld = [CGPoint]()

        let interchangeAlpha = line != nil ? 1.0 : smoothStep(from: 1.55, to: 2.25, value: current.zoom)
        let terminalAlpha = line != nil ? 1.0 : smoothStep(from: 1.85, to: 2.55, value: current.zoom)
        let regularAlpha = line != nil
            ? smoothStep(from: 1.25, to: 1.85, value: current.zoom)
            : smoothStep(from: 2.85, to: 3.65, value: current.zoom)

        for item in catalogue.anchors {
            let isEndpoint = isSelectedMetroStation(item.station.id)
            guard line.map(item.lines.contains) != false || isEndpoint else { continue }
            let targetLine = isEndpoint ? selected?.line : line
            let anchors = geometry.markerPoints(for: item.station.id, on: targetLine)
            guard !anchors.isEmpty else { continue }

            let isVisited = visitedStations.contains(item.station.id)
            let isInterchange = item.interchangeCount >= 2

            let alpha: Double
            if isEndpoint {
                alpha = 1.0
            } else if item.major {
                alpha = 1.0
            } else if isVisited {
                alpha = max(isInterchange ? 0.95 : 0.85, regularAlpha)
            } else if isInterchange {
                alpha = interchangeAlpha
            } else if item.isTerminal {
                alpha = terminalAlpha
            } else {
                alpha = regularAlpha
            }
            guard alpha > 0.03 else { continue }

            for anchor in anchors {
                if !isEndpoint {
                    let tooClose = placedWorld.contains { existing in
                        hypot(existing.x - anchor.x, existing.y - anchor.y) < minWorldSpacing
                    }
                    if tooClose { continue }
                    placedWorld.append(anchor)
                }

                let point = anchor.applying(transform)
                guard visible.contains(point) else { continue }

                if isEndpoint {
                    // Clean architectural double-ring pin (no neon aura blur).
                    let outerR: CGFloat = 6.2 * min(1.22, strokeScale)
                    let outer = Path(ellipseIn: CGRect(x: point.x - outerR, y: point.y - outerR, width: outerR * 2, height: outerR * 2))
                    context.fill(outer, with: .color(field))
                    context.stroke(outer, with: .color(AtlasStyle.ticketPaper), lineWidth: 1.8)

                    let innerR: CGFloat = 2.8 * min(1.22, strokeScale)
                    let inner = Path(ellipseIn: CGRect(x: point.x - innerR, y: point.y - innerR, width: innerR * 2, height: innerR * 2))
                    let pinColor = selected.flatMap { geometry.colors[$0.line] } ?? AtlasStyle.accent
                    context.fill(inner, with: .color(pinColor))
                } else if isInterchange || item.major {
                    let radius: CGFloat = (isInterchange ? 3.2 : 2.7) * min(1.36, strokeScale)
                    let outerRadius = radius + 1.4
                    let halo = Path(ellipseIn: CGRect(x: point.x - outerRadius, y: point.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2))
                    context.fill(halo, with: .color(field.opacity(0.88 * alpha)))

                    let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    context.fill(circle, with: .color(field.opacity(alpha)))
                    context.stroke(
                        circle,
                        with: .color((isVisited ? AtlasStyle.ticketPaper : Color.white.opacity(0.68)).opacity(alpha)),
                        lineWidth: (isVisited ? 1.55 : 1.15) * min(1.25, strokeScale)
                    )
                    if isVisited {
                        let coreR = max(1.1, radius * 0.42)
                        let core = Path(ellipseIn: CGRect(x: point.x - coreR, y: point.y - coreR, width: coreR * 2, height: coreR * 2))
                        let coreColor = line.flatMap { geometry.colors[$0] } ?? AtlasStyle.ticketPaper
                        context.fill(core, with: .color(coreColor.opacity(alpha)))
                    }
                } else {
                    let radius: CGFloat = (isVisited ? 2.4 : 1.85) * min(1.3, strokeScale)
                    let outerRadius = radius + 1.1
                    let halo = Path(ellipseIn: CGRect(x: point.x - outerRadius, y: point.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2))
                    context.fill(halo, with: .color(field.opacity(0.84 * alpha)))

                    let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    let accentTone: Color = line.flatMap { geometry.colors[$0] } ?? AtlasStyle.ticketPaper
                    if isVisited {
                        context.fill(circle, with: .color(accentTone.opacity(alpha)))
                        context.stroke(circle, with: .color(AtlasStyle.ticketPaper.opacity(0.75 * alpha)), lineWidth: 0.85)
                    } else {
                        context.fill(circle, with: .color(field.opacity(alpha)))
                        context.stroke(circle, with: .color(Color.white.opacity(0.48 * alpha)), lineWidth: 0.95)
                    }
                }
            }
        }
    }

    private func regionalMarkers(
        in context: GraphicsContext,
        size: CGSize,
        transform: CGAffineTransform,
        strokeScale: CGFloat,
        visitedStations: Set<String>
    ) {
        guard !displayedRail.isEmpty else { return }
        let visible = CGRect(origin: .zero, size: size).insetBy(dx: -18, dy: -18)
        let scale = max(transform.a, 0.0001)
        let minScreenSpacing: CGFloat = current.zoom >= 3.0 ? 15 : 22
        let minWorldSpacing = minScreenSpacing / scale
        var placedWorld = [CGPoint]()

        for rail in displayedRail {
            for station in rail.stations where shows(station, on: rail) {
                let selected = isSelectedStation(station, on: rail)
                let isVisited = visitedStations.contains(station.id)
                if !selected {
                    let tooClose = placedWorld.contains { existing in
                        hypot(existing.x - station.anchor.x, existing.y - station.anchor.y) < minWorldSpacing
                    }
                    if tooClose { continue }
                    placedWorld.append(station.anchor)
                }

                let point = station.anchor.applying(transform)
                guard visible.contains(point) else { continue }

                if selected {
                    let outerR: CGFloat = 6.2
                    let outer = Path(ellipseIn: CGRect(x: point.x - outerR, y: point.y - outerR, width: outerR * 2, height: outerR * 2))
                    context.fill(outer, with: .color(field))
                    context.stroke(outer, with: .color(AtlasStyle.ticketPaper), lineWidth: 1.8)
                    let innerR: CGFloat = 2.8
                    let inner = Path(ellipseIn: CGRect(x: point.x - innerR, y: point.y - innerR, width: innerR * 2, height: innerR * 2))
                    context.fill(inner, with: .color(rail.color))
                } else {
                    let radius: CGFloat = (isVisited ? 2.6 : (line == nil ? 2.0 : 2.4)) * min(1.32, strokeScale)
                    let outerR = radius + 1.2
                    let halo = Path(ellipseIn: CGRect(x: point.x - outerR, y: point.y - outerR, width: outerR * 2, height: outerR * 2))
                    context.fill(halo, with: .color(field.opacity(0.84)))
                    let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    context.fill(circle, with: .color(isVisited ? rail.color : field))
                    context.stroke(circle, with: .color(AtlasStyle.ticketPaper.opacity(isVisited ? 0.82 : 0.55)), lineWidth: isVisited ? 1.1 : 0.95)
                }
            }
        }
    }

    private struct LabelCandidate {
        let name: String
        let normalizedName: String
        let point: CGPoint
        let priority: Int
        let rank: Int
        let alpha: Double
        let emphasized: Bool
    }

    private func normalizeStationName(_ name: String) -> String {
        name.replacingOccurrences(of: "’", with: "'")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func labels(in context: GraphicsContext, size: CGSize, transform: CGAffineTransform) {
        let visible = CGRect(origin: .zero, size: size)
        // Compute label collision across a generously padded region so panning does not cause edge pops.
        let layoutBounds = visible.insetBy(dx: -160, dy: -110)
        let insets = viewportInsets(for: size)
        let safeTop = min(insets.top * 0.85, max(0, size.height - 120))
        let safeBottom = min(insets.bottom * 0.88, max(0, size.height - safeTop - 80))
        let safeRect = CGRect(
            x: 10,
            y: safeTop,
            width: max(0, size.width - 20),
            height: max(0, size.height - safeTop - safeBottom)
        )

        var candidates = [LabelCandidate]()

        if transport.showsMetro {
            let interchangeAlpha = line != nil
                ? smoothStep(from: 1.05, to: 1.5, value: current.zoom)
                : smoothStep(from: 2.35, to: 3.1, value: current.zoom)
            let regularAlpha = line != nil
                ? smoothStep(from: 1.95, to: 2.55, value: current.zoom)
                : smoothStep(from: 3.8, to: 4.6, value: current.zoom)

            for (index, item) in catalogue.anchors.enumerated() {
                let isEndpoint = isSelectedMetroStation(item.station.id)
                let targetLine = isEndpoint ? selected?.line : line
                guard line.map(item.lines.contains) != false || isEndpoint,
                      let anchor = geometry.stationPoint(item.station.id, on: targetLine) else { continue }

                let priority: Int
                let alpha: Double
                if isEndpoint {
                    priority = 0
                    alpha = 1.0
                } else {
                    switch labelDensity {
                    case .hidden:
                        continue
                    case .hubsOnly:
                        guard item.major else { continue }
                        priority = 1
                        alpha = 1.0
                    case .auto:
                        if item.major {
                            priority = 1
                            alpha = 1.0
                        } else if (item.interchangeCount >= 2 || item.isTerminal) && interchangeAlpha > 0.04 {
                            priority = 2
                            alpha = interchangeAlpha
                        } else if regularAlpha > 0.04 {
                            priority = 3
                            alpha = regularAlpha
                        } else {
                            continue
                        }
                    }
                }

                let point = anchor.applying(transform)
                guard layoutBounds.contains(point) else { continue }
                candidates.append(
                    LabelCandidate(
                        name: item.station.name,
                        normalizedName: normalizeStationName(item.station.name),
                        point: point,
                        priority: priority,
                        rank: index,
                        alpha: alpha,
                        emphasized: isEndpoint || priority == 1
                    )
                )
            }
        }

        var railRank = 10_000
        for rail in displayedRail {
            for station in rail.stations where shows(station, on: rail) {
                let isEndpoint = isSelectedStation(station, on: rail)
                let point = station.anchor.applying(transform)
                guard layoutBounds.contains(point) else { continue }
                let priority: Int
                if isEndpoint {
                    priority = 0
                } else if station.major {
                    priority = 1
                } else if rail.terminalIDs.contains(station.id) {
                    priority = 2
                } else {
                    priority = 3
                }
                candidates.append(
                    LabelCandidate(
                        name: station.name,
                        normalizedName: normalizeStationName(station.name),
                        point: point,
                        priority: priority,
                        rank: railRank,
                        alpha: 1.0,
                        emphasized: isEndpoint || station.major
                    )
                )
                railRank += 1
            }
        }

        candidates.sort { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.name < rhs.name
        }

        let protectedDots: [CGRect] = candidates
            .filter { $0.priority <= 2 }
            .map { CGRect(x: $0.point.x - 5, y: $0.point.y - 5, width: 10, height: 10) }

        var occupied = [CGRect]()
        var placedNames = Set<String>()
        let baseFontSize: CGFloat = current.zoom >= 3.2 ? 11.5 : 10.5
        let dotGap: CGFloat = max(7.0, 5.6 * min(1.4, zoomStrokeScale))
        let clearX: CGFloat = current.zoom >= 3.2 ? 11 : 15
        let clearY: CGFloat = current.zoom >= 3.2 ? 8 : 11

        var haloContext = context
        haloContext.addFilter(.shadow(color: field.opacity(0.98), radius: 2.2, x: 0, y: 0))

        for candidate in candidates where !placedNames.contains(candidate.normalizedName) {
            let isEndpoint = candidate.priority == 0
            let fontSize = candidate.emphasized ? baseFontSize + 0.5 : baseFontSize
            let weight: Font.Weight = isEndpoint ? .bold : (candidate.priority <= 1 ? .semibold : .medium)
            let foreground: Color = isEndpoint
                ? AtlasStyle.accent
                : (candidate.priority <= 1 ? Color.white.opacity(0.94 * candidate.alpha) : Color.white.opacity(0.78 * candidate.alpha))

            let text = context.resolve(
                Text(verbatim: candidate.name)
                    .font(.system(size: fontSize, weight: weight))
                    .foregroundStyle(foreground)
            )
            let extent = text.measure(in: size)
            let w = extent.width
            let h = extent.height
            let p = candidate.point

            let positions: [CGPoint] = [
                CGPoint(x: p.x + dotGap, y: p.y - h / 2),
                CGPoint(x: p.x - dotGap - w, y: p.y - h / 2),
                CGPoint(x: p.x + dotGap * 0.75, y: p.y - h - dotGap * 0.55),
                CGPoint(x: p.x + dotGap * 0.75, y: p.y + dotGap * 0.55),
                CGPoint(x: p.x - w / 2, y: p.y - h - dotGap),
                CGPoint(x: p.x - w / 2, y: p.y + dotGap),
            ]

            var chosenRect: CGRect?
            for origin in positions {
                let textRect = CGRect(origin: origin, size: extent)
                let box = textRect.insetBy(dx: -4, dy: -2)
                guard layoutBounds.contains(box) else { continue }
                if occupied.contains(where: { $0.intersects(box) }) { continue }
                let hitsOtherDot = protectedDots.contains { dot in
                    let dist = hypot(dot.midX - p.x, dot.midY - p.y)
                    return dist > 3 && dot.intersects(box)
                }
                if !isEndpoint && hitsOtherDot { continue }
                chosenRect = textRect
                break
            }

            guard let rect = chosenRect else { continue }
            let box = rect.insetBy(dx: -4, dy: -2)
            occupied.append(box.insetBy(dx: -clearX, dy: -clearY))
            placedNames.insert(candidate.normalizedName)

            let drawBounds = isEndpoint ? visible.insetBy(dx: 6, dy: 6) : safeRect
            guard drawBounds.contains(box) else { continue }

            if isEndpoint {
                let pillRect = rect.insetBy(dx: -6, dy: -2.5)
                let pillPath = Path(roundedRect: pillRect, cornerRadius: 7)
                context.fill(pillPath, with: .color(field.opacity(0.92)))
                context.stroke(pillPath, with: .color(AtlasStyle.accent.opacity(0.7)), lineWidth: 1)
                context.draw(text, in: rect)
            } else {
                // Airy cartographic text with subtle dark halo — zero heavy background boxes.
                haloContext.draw(text, in: rect)
                context.draw(text, in: rect)
            }
        }
    }

    private func hits(at tap: CGPoint, transform: CGAffineTransform) -> [SegmentKey] {
        var distances = [SegmentKey: CGFloat]()
        let parallelOffsetScale: CGFloat = line == nil ? (1 + (zoomStrokeScale - 1) * 0.75) : 0

        func evaluateScreen(_ key: SegmentKey, screenPoints: [CGPoint]) {
            for (a, b) in zip(screenPoints, screenPoints.dropFirst()) {
                let dx = b.x - a.x, dy = b.y - a.y
                let t = min(1, max(0, ((tap.x - a.x) * dx + (tap.y - a.y) * dy) / max(0.0000001, dx * dx + dy * dy)))
                let distance = hypot(tap.x - a.x - t * dx, tap.y - a.y - t * dy)
                if distance <= 16 { distances[key] = min(distances[key] ?? .infinity, distance) }
            }
        }

        if transport.showsMetro {
            for track in geometry.tracks where line == nil || line == track.line {
                guard !track.keys.isEmpty else { continue }
                let pts = track.screenPoints(using: transform, offsetScale: parallelOffsetScale)
                for key in track.keys {
                    evaluateScreen(key, screenPoints: pts)
                }
            }
        }
        for rail in displayedRail {
            for segment in rail.segments {
                evaluateScreen(segment.key, screenPoints: segment.points.map { $0.applying(transform) })
            }
        }
        guard let closest = distances.values.min() else { return [] }
        return distances.filter { $0.value <= closest + 5 }.sorted {
            if $0.value != $1.value { return $0.value < $1.value }
            return ($0.key.line, $0.key.a, $0.key.b) < ($1.key.line, $1.key.a, $1.key.b)
        }.map(\.key)
    }
}
