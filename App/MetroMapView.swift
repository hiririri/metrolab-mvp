import SwiftUI

extension RidePeriod {
    var mapTitle: String {
        switch self {
        case .week: "最近 7 天"
        case .month: "最近 30 天"
        case .all: "全部记录"
        }
    }
}

struct MetroMapView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter

    private let geometry = MetroMapGeometry.bundled
    @State private var visitedOnly = false
    @State private var labelDensity = AtlasLabelDensity.auto
    @State private var resetToken = 0
    @State private var sheet: MapSheet?
    @State private var refreshDate = Date.now

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum MapSheet: Identifiable {
        case layers
        case details([SegmentKey])

        var id: String {
            switch self {
            case .layers: "layers"
            case .details(let keys): "details-\(keys.map { "\($0.line)-\($0.a)-\($0.b)" }.joined(separator: ","))"
            }
        }
    }

    private func showsLine(_ id: String) -> Bool {
        router.transport.includes(id) || (router.transport.showsMetro && AtlasTransport.mode(for: id) == .metro)
    }

    private var regionalLines: [RegionalRail.Line] {
        RegionalRail.bundled.lines.filter { router.transport.includes($0.id) }
    }

    private var carouselLines: [String] {
        (router.transport.showsMetro ? geometry.lines : []) + regionalLines.map(\.id)
    }

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = max(tick.date, refreshDate)
            let counts = SegmentStatistics.counts(entries: model.entries, network: model.network, period: router.period, now: now)
            let directed = SegmentStatistics.directedCounts(entries: model.entries, network: model.network, period: router.period, now: now)
            let rides = confirmedRides(in: router.period, now: now)

            GeometryReader { proxy in
                let scrollControls = proxy.size.height < 420 || typeSize.isAccessibilitySize
                Group {
                    if scrollControls {
                        ScrollView {
                            VStack(spacing: 0) {
                                header(counts: counts, rides: rides.count)
                                Spacer(minLength: 180)
                                footer(counts, rides: rides)
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            header(counts: counts, rides: rides.count)
                            Spacer(minLength: 0)
                            footer(counts, rides: rides)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    map(counts, directed)
                        .ignoresSafeArea(.container, edges: .top)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $sheet, onDismiss: { router.highlightedSegment = nil }) { activeSheet in
                switch activeSheet {
                case .layers:
                    MapLayersSheet(
                        transport: $router.transport,
                        visitedOnly: $visitedOnly,
                        labelDensity: $labelDensity,
                        countsByMode: modeCounts(from: counts),
                        onResetCamera: { resetToken += 1 }
                    )
                case .details(let hits):
                    MapSegmentSheet(
                        hits: hits,
                        model: model,
                        catalogue: catalogue,
                        router: router,
                        counts: counts,
                        onDismissSheet: { sheet = nil }
                    )
                }
            }
        }
        .onChange(of: router.transport) { _, mode in
            if let line = router.selectedLine, !mode.includes(line), !(mode.showsMetro && geometry.lines.contains(line)) {
                router.selectedLine = nil
            }
        }
        .onChange(of: router.selectedLine) { _, selection in
            guard let selection else { return }
            let mode = AtlasTransport.mode(for: selection)
            if router.transport != .all && router.transport != mode {
                router.transport = mode
            }
        }
        .onChange(of: router.pendingMapSegment) { _, pending in
            openPendingSegmentIfNeeded(pending)
        }
        .onAppear {
            openPendingSegmentIfNeeded(router.pendingMapSegment)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshDate = .now }
        }
    }

    private func openPendingSegmentIfNeeded(_ pending: SegmentKey?) {
        guard let pending else { return }
        router.highlightedSegment = pending
        router.pendingMapSegment = nil
        sheet = .details([pending])
    }

    private func confirmedRides(in period: RidePeriod, now: Date) -> [RideEntry] {
        model.entries.filter { entry in
            guard let index = entry.selectedIndex, entry.ride.candidates.indices.contains(index),
                  period.includes(entry.ride.end.date, now: now) else { return false }
            return entry.ride.candidates[index].lines.contains(where: showsLine)
        }
    }

    private func modeCounts(from counts: [SegmentKey: Int]) -> [AtlasTransport: (visited: Int, total: Int)] {
        let visitedLines = Set(counts.keys.map(\.line))
        let metroSet = Set(geometry.lines)
        let rerSet = Set(RegionalRail.bundled.lines.filter { AtlasTransport.rer.includes($0.id) }.map(\.id))
        let tramSet = Set(RegionalRail.bundled.lines.filter { AtlasTransport.tram.includes($0.id) }.map(\.id))
        let allSet = metroSet.union(rerSet).union(tramSet)
        return [
            .metro: (visitedLines.intersection(metroSet).count, metroSet.count),
            .rer: (visitedLines.intersection(rerSet).count, rerSet.count),
            .tram: (visitedLines.intersection(tramSet).count, tramSet.count),
            .all: (visitedLines.intersection(allSet).count, allSet.count),
        ]
    }

    @ViewBuilder
    private func map(_ counts: [SegmentKey: Int], _ directed: [DirectedSegmentKey: Int]) -> some View {
        if (geometry.tracks.isEmpty || !router.transport.showsMetro) && regionalLines.isEmpty {
            ContentUnavailableView("缺少地铁底图", systemImage: "map", description: Text("可在区间列表查看次数。"))
        } else {
            MetroNetworkCanvas(
                transport: router.transport,
                regional: regionalLines,
                geometry: geometry,
                catalogue: catalogue,
                totals: counts,
                directed: directed,
                line: router.selectedLine,
                selected: router.highlightedSegment,
                visitedOnly: visitedOnly,
                labelDensity: labelDensity,
                resetToken: resetToken
            ) { hits in
                router.highlightedSegment = hits.count == 1 ? hits.first : nil
                sheet = .details(hits)
            }
        }
    }

    private func header(counts: [SegmentKey: Int], rides: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    wordmark.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 4)
                    headerActions
                }
                VStack(alignment: .leading, spacing: 6) {
                    wordmark
                    headerActions
                }
            }
            if typeSize.isAccessibilitySize {
                transportMenu
            } else {
                transportPicker.pickerStyle(.segmented)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) {
                    summary(counts, rides)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        periodMenu
                        if model.pendingCount > 0 {
                            pendingChip
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    summary(counts, rides)
                    HStack(spacing: 8) {
                        periodMenu
                        if model.pendingCount > 0 {
                            pendingChip
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var wordmark: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("PARIS MÉTRO / JOURNEY ATLAS")
                .font(.caption2.weight(.semibold)).tracking(1.6).foregroundStyle(AtlasStyle.muted)
            Text("metroscope\(Text(".").foregroundStyle(AtlasStyle.accent))")
                .font(.largeTitle.weight(.semibold)).tracking(-1.4)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var headerActions: some View {
        HStack(spacing: 4) {
            Button {
                sheet = .layers
            } label: {
                Label("地图图层", systemImage: "square.3.layers.3d")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            recordingButton
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .atlasGlass(radius: 24)
    }

    private var pendingChip: some View {
        Button {
            router.openJournal(pendingOnly: true)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(AtlasStyle.accent)
                    .frame(width: 7, height: 7)
                Text("\(model.pendingCount) 趟待确认")
                    .font(.caption.weight(.semibold))
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(AtlasStyle.accent)
            .padding(.horizontal, 11)
            .frame(minHeight: 34)
            .atlasGlass(radius: 17)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("前往确认 \(model.pendingCount) 趟待确认行程")
    }

    private func summary(_ counts: [SegmentKey: Int], _ rides: Int) -> some View {
        let totalLines = (router.transport.showsMetro ? geometry.lines.count : 0) + regionalLines.count
        let litLines = Set(counts.keys.map(\.line).filter(showsLine)).count
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(rides, format: .number)
                    .font(.system(.largeTitle, design: .monospaced).weight(.medium))
                Text("趟行程")
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
            }
            Text("已点亮 \(litLines) / \(totalLines) 条线路")
                .font(.caption)
                .foregroundStyle(AtlasStyle.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private var transportPicker: some View {
        Picker("交通方式", selection: $router.transport) {
            ForEach(AtlasTransport.allCases, id: \.self) { type in
                Text(type == .all ? "全部" : type.rawValue).tag(type)
            }
        }
    }

    private var transportMenu: some View {
        Menu {
            transportPicker
        } label: {
            Label(router.transport.rawValue, systemImage: "tram")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .atlasGlass()
        }
        .accessibilityLabel("交通方式：\(router.transport.rawValue)")
    }

    private var periodMenu: some View {
        Menu {
            Picker("时间范围", selection: $router.period) {
                Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
            }
        } label: {
            Label(router.period.mapTitle, systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .atlasGlass(radius: 22)
        }
    }

    private var recordingButton: some View {
        Button {
            router.presentSettings()
        } label: {
            ZStack(alignment: .topTrailing) {
                Label(
                    model.recording ? "已开启记录，打开记录设置" : "打开记录设置",
                    systemImage: model.recording
                        ? "record.circle.fill"
                        : (model.wantsRecording ? "exclamationmark.circle" : "record.circle")
                )
                .foregroundStyle(
                    model.recording
                        ? AtlasStyle.accent
                        : (model.wantsRecording ? AtlasStyle.warning : .white)
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
        }
    }

    private func footer(_ counts: [SegmentKey: Int], rides: [RideEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if router.transport.showsMetro && !model.hasFeed {
                Label("缺少用于推断和点亮的 GTFS 数据", systemImage: "info.circle")
                    .font(.footnote)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .atlasGlass(radius: 14)
            }

            if let selectedLine = router.selectedLine {
                selectedLineCard(selectedLine, counts: counts)
            } else if model.entries.isEmpty && !model.recording {
                onboardingBanner
            } else if rides.isEmpty {
                emptyPeriodBanner
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    trackLegend
                    segmentLink
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 6) {
                    trackLegend
                    segmentLink
                }
            }

            lineCarousel(counts: counts)

            if let latest = rides.max(by: { $0.ride.end.date < $1.ride.end.date }),
               let selected = latest.selectedIndex, latest.ride.candidates.indices.contains(selected) {
                latestRideCard(latest, route: latest.ride.candidates[selected])
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private var onboardingBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("开始记录巴黎出行")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text("开启后台定位自动识别，或手动补记行程。")
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
            }
            Spacer(minLength: 4)
            Button("开启") {
                router.presentSettings()
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(AtlasStyle.accent, in: Capsule())
            .foregroundStyle(AtlasStyle.canvas)
            .buttonStyle(.plain)

            Button {
                router.presentManualEntry()
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14), in: Circle())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("手动补记行程")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .atlasGlass(radius: 18)
    }

    private var emptyPeriodBanner: some View {
        HStack(spacing: 10) {
            Label("此时间段暂无已确认行程", systemImage: "calendar.badge.exclamationmark")
                .font(.caption.weight(.medium))
                .foregroundStyle(AtlasStyle.muted)
            Spacer(minLength: 4)
            if router.period != .all {
                Button("查看全部") {
                    router.period = .all
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AtlasStyle.accent)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 38)
        .atlasGlass(radius: 16)
    }

    private func selectedLineCard(_ lineID: String, counts: [SegmentKey: Int]) -> some View {
        let color = AtlasStyle.color(for: lineID)
        let totalSegments = catalogue.segments(for: lineID).count
        let litSegments = catalogue.segments(for: lineID).filter { counts[$0, default: 0] > 0 }.count

        return HStack(spacing: 10) {
            AtlasLineBadge(line: lineID, color: color)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(AtlasStyle.displayName(for: lineID))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    if let modelName = AtlasStyle.modelName(for: lineID) {
                        Text(modelName)
                            .font(.caption)
                            .foregroundStyle(AtlasStyle.muted)
                    }
                }
                Text("已点亮 \(litSegments) / \(totalSegments) 区间")
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
                    .monospacedDigit()
            }
            Spacer(minLength: 4)
            NavigationLink(value: AtlasDestination.lineDetail(lineID)) {
                Text("详情")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AtlasStyle.accent)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(AtlasStyle.accent.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
            Button {
                toggleLine(lineID)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("退出单线筛选")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .atlasGlass(radius: 18)
    }

    private func lineCarousel(counts: [SegmentKey: Int]) -> some View {
        let visitedLines = Set(counts.keys.map(\.line))
        return ScrollViewReader { scrollProxy in
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach(carouselLines, id: \.self) { id in
                        let color = AtlasStyle.color(for: id)
                        let isSelected = router.selectedLine == id
                        let isVisited = visitedLines.contains(id)
                        Button {
                            toggleLine(id)
                        } label: {
                            VStack(spacing: 3) {
                                AtlasTrainIcon(line: id, color: color)
                                    .frame(height: 44)
                                    .opacity(isSelected || isVisited || router.selectedLine == nil ? 1 : 0.45)
                                AtlasLineBadge(line: id, color: color)
                                Circle()
                                    .fill(isVisited ? AtlasStyle.accent : .clear)
                                    .frame(width: 4, height: 4)
                            }
                            .frame(minWidth: 54, minHeight: 74)
                            .background(
                                isSelected ? AtlasStyle.accent.opacity(0.2) : .clear,
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(color.opacity(0.8), lineWidth: 1.5)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .id(id)
                        .accessibilityLabel(AtlasStyle.displayName(for: id))
                        .accessibilityValue(isVisited ? "已点亮" : "未点亮")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollIndicators(.hidden)
            .padding(.vertical, 4)
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .atlasGlass(radius: 26)
            .onChange(of: router.selectedLine) { _, next in
                guard let next else { return }
                if reduceMotion {
                    scrollProxy.scrollTo(next, anchor: .center)
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        scrollProxy.scrollTo(next, anchor: .center)
                    }
                }
            }
            .onAppear {
                if let current = router.selectedLine {
                    scrollProxy.scrollTo(current, anchor: .center)
                }
            }
        }
    }

    private func toggleLine(_ id: String) {
        let next = router.selectedLine == id ? nil : id
        if reduceMotion {
            router.selectedLine = next
        } else {
            withAnimation(.snappy(duration: 0.22)) {
                router.selectedLine = next
            }
        }
    }

    @ViewBuilder
    private func latestRideCard(_ latest: RideEntry, route: Candidate) -> some View {
        if let first = route.stops.first, let last = route.stops.last {
            NavigationLink(value: AtlasDestination.ride(latest.id)) {
                HStack(spacing: 10) {
                    if let firstLine = route.lines.first {
                        AtlasLineBadge(line: firstLine)
                    } else {
                        Image(systemName: "ticket")
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(catalogue.names[first] ?? first) → \(catalogue.names[last] ?? last)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("最近 · \(latest.ride.end.date.formatted(Date.FormatStyle().month(.defaultDigits).day(.defaultDigits).hour().minute().paris))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(AtlasStyle.canvas.opacity(0.68))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(AtlasStyle.canvas)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .frame(minHeight: 48)
                .background(AtlasStyle.ticketPaper, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("最近行程，\(catalogue.names[first] ?? first)到\(catalogue.names[last] ?? last)")
        }
    }

    private var trackLegend: some View {
        Button { sheet = .layers } label: {
            Group {
                if visitedOnly {
                    Label("探索点亮", systemImage: "sparkles")
                        .font(.caption.weight(.medium))
                } else {
                    HStack(spacing: 8) { legendItems }
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .atlasGlass(radius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开地图图层设置")
    }

    private var segmentLink: some View {
        NavigationLink(value: AtlasDestination.segmentList(transport: router.transport, line: router.selectedLine)) {
            Label("区间列表", systemImage: "list.bullet")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .atlasGlass(radius: 22)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var legendItems: some View {
        legend("0 次", count: 0)
        legend("1 次", count: 1)
        legend("2–4", count: 2)
        legend("5+", count: 5)
    }

    private func legend(_ title: String, count: Int) -> some View {
        HStack(spacing: 4) {
            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(
                    path,
                    with: .color(count == 0 ? .secondary : AtlasStyle.accent),
                    style: StrokeStyle(lineWidth: count >= 5 ? 4.5 : 2, dash: count == 1 ? [3, 2] : [])
                )
                if count >= 5 { context.stroke(path, with: .color(.white), lineWidth: 1) }
            }
            .frame(width: 16, height: 10)
            .accessibilityHidden(true)
            Text(verbatim: title).font(.caption2)
        }
    }
}

private struct MapSegmentSheet: View {
    let hits: [SegmentKey]
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter
    let counts: [SegmentKey: Int]
    let onDismissSheet: () -> Void

    @State private var path: [AtlasDestination] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if hits.count == 1, let key = hits.first {
                    SegmentDetailView(
                        key: key,
                        model: model,
                        catalogue: catalogue,
                        router: router,
                        inSheet: true,
                        onOpenLineDetail: { lineID in
                            onDismissSheet()
                            router.atlasPath.append(.lineDetail(lineID))
                        },
                        onOpenRide: { rideID in
                            onDismissSheet()
                            router.atlasPath.append(.ride(rideID))
                        }
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("此位置包含多条重叠线路，请选择要查看的区间。")
                                .font(.footnote)
                                .foregroundStyle(AtlasStyle.muted)
                                .padding(.bottom, 4)

                            ForEach(hits, id: \.self) { key in
                                let count = counts[key, default: 0]
                                Button {
                                    router.highlightedSegment = key
                                    path.append(.segmentDetail(key))
                                } label: {
                                    HStack(spacing: 12) {
                                        AtlasLineBadge(line: key.line)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(catalogue.title(key))
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .multilineTextAlignment(.leading)
                                            Text(AtlasStyle.displayName(for: key.line))
                                                .font(.caption)
                                                .foregroundStyle(AtlasStyle.muted)
                                        }
                                        Spacer()
                                        Text("\(count) 次")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(count > 0 ? AtlasStyle.accent : AtlasStyle.muted)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AtlasStyle.muted)
                                    }
                                    .padding(14)
                                    .atlasCard(radius: 16)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(18)
                    }
                    .background(AtlasStyle.background.ignoresSafeArea())
                    .navigationTitle("选择区间")
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .navigationDestination(for: AtlasDestination.self) { destination in
                switch destination {
                case .segmentDetail(let key):
                    SegmentDetailView(
                        key: key,
                        model: model,
                        catalogue: catalogue,
                        router: router,
                        inSheet: true,
                        onOpenLineDetail: { lineID in
                            onDismissSheet()
                            router.atlasPath.append(.lineDetail(lineID))
                        },
                        onOpenRide: { rideID in
                            onDismissSheet()
                            router.atlasPath.append(.ride(rideID))
                        }
                    )
                    .onAppear { router.highlightedSegment = key }
                default:
                    EmptyView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: onDismissSheet)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
