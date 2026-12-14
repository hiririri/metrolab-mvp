import SwiftUI

extension RidePeriod {
    var mapTitle: String {
        switch self {
        case .week: return L10n.t(zh: "最近 7 天", en: "Last 7 Days", fr: "7 derniers jours")
        case .month: return L10n.t(zh: "最近 30 天", en: "Last 30 Days", fr: "30 derniers jours")
        case .all: return L10n.t(zh: "全部记录", en: "All Time", fr: "Tout l'historique")
        }
    }

    var compactTitle: String {
        switch self {
        case .week: return L10n.t(zh: "7 天", en: "7D", fr: "7 j")
        case .month: return L10n.t(zh: "30 天", en: "30D", fr: "30 j")
        case .all: return L10n.t(zh: "全部", en: "All", fr: "Tout")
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

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum MapSheet: Identifiable {
        case layers
        case details([SegmentKey])

        var id: String {
            switch self {
            case .layers: return "layers"
            case .details(let keys): return "details-\(keys.map { "\($0.line)-\($0.a)-\($0.b)" }.joined(separator: ","))"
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

            GeometryReader { geo in
                let safeTop = geo.safeAreaInsets.top
                let safeBottom = geo.safeAreaInsets.bottom
                let topClearance = safeTop + 114
                let hasExtraDockRow = router.selectedLine != nil || (model.entries.isEmpty && !model.recording)
                let hasGtfsNotice = router.transport.showsMetro && !model.hasFeed
                let bottomClearance = safeBottom + 76 + 50 + (hasExtraDockRow ? 52 : 0) + (hasGtfsNotice ? 40 : 0) + 20

                ZStack {
                    map(counts, directed, topClearance: topClearance, bottomClearance: bottomClearance)
                        .ignoresSafeArea()

                    VStack(spacing: 0) {
                        topChrome(counts: counts, rides: rides.count)
                        Spacer(minLength: 0)
                        bottomDock(counts: counts)
                    }
                    .padding(.bottom, 76)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    private func map(
        _ counts: [SegmentKey: Int],
        _ directed: [DirectedSegmentKey: Int],
        topClearance: CGFloat,
        bottomClearance: CGFloat
    ) -> some View {
        if (geometry.tracks.isEmpty || !router.transport.showsMetro) && regionalLines.isEmpty {
            ContentUnavailableView(
                L10n.t(zh: "缺少地铁底图", en: "Transit Map Unavailable", fr: "Plan indisponible"),
                systemImage: "map",
                description: Text(L10n.t(zh: "可在区间列表查看次数。", en: "View segment counts from the segment list.", fr: "Consultez les fréquences dans la liste des tronçons."))
            )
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
                resetToken: resetToken,
                topClearance: topClearance,
                bottomClearance: bottomClearance
            ) { hits in
                router.highlightedSegment = hits.count == 1 ? hits.first : nil
                sheet = .details(hits)
            }
        }
    }

    // MARK: - Minimal Floating Top Chrome

    private func topChrome(counts: [SegmentKey: Int], rides: Int) -> some View {
        let totalLines = (router.transport.showsMetro ? geometry.lines.count : 0) + regionalLines.count
        let litLines = Set(counts.keys.map(\.line).filter(showsLine)).count

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("metroscope\(Text(".").foregroundStyle(AtlasStyle.accent))")
                        .font(.title2.weight(.semibold))
                        .tracking(-0.8)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.t(
                        zh: "\(rides) 趟 · 已点亮 \(litLines)/\(totalLines) 线",
                        en: "\(L10n.rides(rides)) · \(litLines)/\(totalLines) lines lit",
                        fr: "\(L10n.rides(rides)) · \(litLines)/\(totalLines) lignes"
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AtlasStyle.muted)
                }
                .accessibilityElement(children: .combine)

                Spacer(minLength: 4)

                headerActions
            }

            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    transportMenuPill
                    periodMenuPill
                    segmentListPill
                    if model.pendingCount > 0 {
                        pendingPill
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private var headerActions: some View {
        HStack(spacing: 2) {
            Button {
                sheet = .layers
            } label: {
                Label(L10n.t(zh: "地图图层", en: "Map Layers", fr: "Calques"), systemImage: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }

            Button {
                router.presentSettings()
            } label: {
                Label(
                    model.recording
                        ? L10n.t(zh: "已开启记录，打开记录设置", en: "Recording active, open settings", fr: "Enregistrement actif, ouvrir les réglages")
                        : L10n.t(zh: "打开记录设置", en: "Open recording settings", fr: "Ouvrir les réglages"),
                    systemImage: model.recording
                        ? "record.circle.fill"
                        : (model.wantsRecording ? "exclamationmark.circle" : "record.circle")
                )
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(
                    model.recording
                        ? AtlasStyle.accent
                        : (model.wantsRecording ? AtlasStyle.warning : .white)
                )
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .background {
            Color.clear
                .atlasGlass(radius: 22)
                .allowsHitTesting(false)
        }
    }

    private var transportMenuPill: some View {
        Menu {
            Picker(L10n.t(zh: "交通方式", en: "Transit Mode", fr: "Mode de transport"), selection: $router.transport) {
                ForEach(AtlasTransport.allCases, id: \.self) { type in
                    Text(type.title).tag(type)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(router.transport.compactTitle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(AtlasStyle.muted)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .contentShape(Capsule())
            .background {
                Color.clear
                    .atlasGlass(radius: 17)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(L10n.t(
            zh: "交通方式：\(router.transport.title)",
            en: "Transit mode: \(router.transport.title)",
            fr: "Mode : \(router.transport.title)"
        ))
    }

    private var periodMenuPill: some View {
        Menu {
            Picker(L10n.t(zh: "时间范围", en: "Time Range", fr: "Période"), selection: $router.period) {
                Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AtlasStyle.accent)
                Text(router.period.compactTitle)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .contentShape(Capsule())
            .background {
                Color.clear
                    .atlasGlass(radius: 17)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(L10n.t(
            zh: "时间范围：\(router.period.mapTitle)",
            en: "Time range: \(router.period.mapTitle)",
            fr: "Période : \(router.period.mapTitle)"
        ))
    }

    private var segmentListPill: some View {
        Button {
            router.openSegmentList(transport: router.transport, line: router.selectedLine)
        } label: {
            Label(L10n.t(zh: "区间", en: "Segments", fr: "Tronçons"), systemImage: "list.bullet")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .contentShape(Capsule())
                .background {
                    Color.clear
                        .atlasGlass(radius: 17)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t(zh: "打开区间列表", en: "Open segment list", fr: "Ouvrir la liste des tronçons"))
    }

    private var pendingPill: some View {
        Button {
            router.openJournal(pendingOnly: true)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(AtlasStyle.accent)
                    .frame(width: 6, height: 6)
                Text(L10n.t(
                    zh: "\(model.pendingCount) 待确认",
                    en: "\(model.pendingCount) Pending",
                    fr: "\(model.pendingCount) à confirmer"
                ))
                .font(.caption.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(AtlasStyle.accent)
            .padding(.horizontal, 11)
            .frame(minHeight: 34)
            .contentShape(Capsule())
            .background {
                Color.clear
                    .atlasGlass(radius: 17)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t(
            zh: "前往确认 \(model.pendingCount) 趟待确认行程",
            en: "Review \(model.pendingCount) pending rides",
            fr: "Confirmer \(model.pendingCount) trajets en attente"
        ))
    }

    // MARK: - Minimal Bottom Dock

    private func bottomDock(counts: [SegmentKey: Int]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if router.transport.showsMetro && !model.hasFeed {
                Label(L10n.t(zh: "缺少 GTFS 数据", en: "Missing GTFS data", fr: "Données GTFS manquantes"), systemImage: "info.circle")
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .atlasGlass(radius: 16)
            }

            if let selectedLine = router.selectedLine {
                selectedLinePill(selectedLine, counts: counts)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if model.entries.isEmpty && !model.recording {
                compactOnboardingPill
            }

            compactLineStrip(counts: counts)
        }
        .padding(.horizontal, 16)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8), value: router.selectedLine)
    }

    private var compactOnboardingPill: some View {
        HStack(spacing: 10) {
            Text(L10n.t(
                zh: "开启自动记录以点亮巴黎路线",
                en: "Enable auto-recording to light up Paris lines",
                fr: "Activez le suivi auto pour éclairer le réseau"
            ))
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
            .lineLimit(1)
            Spacer(minLength: 4)
            Button(L10n.t(zh: "开启", en: "Enable", fr: "Activer")) {
                router.presentSettings()
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
            .background(AtlasStyle.accent, in: Capsule())
            .foregroundStyle(AtlasStyle.canvas)
            .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(minHeight: 40)
        .background {
            Color.clear
                .atlasGlass(radius: 20)
                .allowsHitTesting(false)
        }
    }

    private func selectedLinePill(_ lineID: String, counts: [SegmentKey: Int]) -> some View {
        let color = AtlasStyle.color(for: lineID)
        let totalSegments = catalogue.segments(for: lineID).count
        let litSegments = catalogue.segments(for: lineID).filter { counts[$0, default: 0] > 0 }.count

        return HStack(spacing: 9) {
            AtlasLineBadge(line: lineID, color: color)
            Text(AtlasStyle.displayName(for: lineID))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
            Text("\(litSegments)/\(totalSegments)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(AtlasStyle.muted)
            Spacer(minLength: 4)
            Button {
                router.openLineDetail(lineID)
            } label: {
                Text(L10n.t(zh: "详情 ›", en: "Details ›", fr: "Détails ›"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AtlasStyle.accent)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 30)
                    .background(AtlasStyle.accent.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            Button {
                toggleLine(lineID)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t(zh: "退出单线预览", en: "Exit line preview", fr: "Quitter l'aperçu de ligne"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 7)
        .frame(minHeight: 42)
        .background {
            Color.clear
                .atlasGlass(radius: 21)
                .allowsHitTesting(false)
        }
    }

    private func compactLineStrip(counts: [SegmentKey: Int]) -> some View {
        let visitedLines = Set(counts.keys.map(\.line))
        return ScrollViewReader { scrollProxy in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(carouselLines, id: \.self) { id in
                        let color = AtlasStyle.color(for: id)
                        let isSelected = router.selectedLine == id
                        let isVisited = visitedLines.contains(id)

                        Button {
                            toggleLine(id)
                        } label: {
                            lineBarItem(
                                id: id,
                                color: color,
                                isSelected: isSelected,
                                isVisited: isVisited,
                                hasActiveSelection: router.selectedLine != nil
                            )
                        }
                        .buttonStyle(.plain)
                        .id(id)
                        .accessibilityLabel(AtlasStyle.displayName(for: id))
                        .accessibilityValue(isVisited
                            ? L10n.t(zh: "已点亮", en: "Lit", fr: "Éclairée")
                            : L10n.t(zh: "未点亮", en: "Unvisited", fr: "Non parcourue"))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 5)
            }
            .contentMargins(.horizontal, 8, for: .scrollContent)
            .scrollIndicators(.hidden)
            .frame(height: 50)
            .clipShape(Capsule())
            .background {
                Color.clear
                    .atlasGlass(radius: 25)
                    .allowsHitTesting(false)
            }
            .sensoryFeedback(.selection, trigger: router.selectedLine)
            .onChange(of: router.selectedLine) { _, next in
                guard let next else { return }
                if reduceMotion {
                    scrollProxy.scrollTo(next, anchor: .center)
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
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

    @ViewBuilder
    private func lineBarItem(
        id: String,
        color: Color,
        isSelected: Bool,
        isVisited: Bool,
        hasActiveSelection: Bool
    ) -> some View {
        if isSelected {
            HStack(spacing: 6) {
                AtlasTrainIcon(line: id, color: color)
                    .frame(width: 22, height: 26)
                AtlasLineBadge(line: id, color: color)
                if let modelName = AtlasStyle.modelName(for: id) {
                    Text(modelName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 11)
            .frame(height: 38)
            .background(
                AtlasStyle.surfaceElevated.opacity(0.92),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .fill(color.opacity(0.14))
                    .allowsHitTesting(false)
            }
            .overlay {
                Capsule()
                    .strokeBorder(color.opacity(0.62), lineWidth: 1.1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
            .transition(.scale(scale: 0.92).combined(with: .opacity))
        } else {
            ZStack(alignment: .bottomTrailing) {
                AtlasLineBadge(line: id, color: color)
                    .opacity(hasActiveSelection ? (isVisited ? 0.58 : 0.34) : (isVisited ? 1.0 : 0.72))
                if isVisited {
                    Circle()
                        .fill(AtlasStyle.accent)
                        .frame(width: 5.5, height: 5.5)
                        .overlay {
                            Circle().strokeBorder(AtlasStyle.canvas, lineWidth: 1)
                        }
                        .offset(x: 1, y: 1)
                }
            }
            .padding(.horizontal, 4)
            .frame(minWidth: 34, minHeight: 38)
            .contentShape(Capsule())
        }
    }

    private func toggleLine(_ id: String) {
        let next = router.selectedLine == id ? nil : id
        if reduceMotion {
            router.selectedLine = next
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                router.selectedLine = next
            }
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
                            Text(L10n.t(
                                zh: "此位置包含多条重叠线路，请选择要查看的区间。",
                                en: "Multiple overlapping lines here. Choose a segment to inspect.",
                                fr: "Plusieurs lignes se superposent ici. Choisissez un tronçon."
                            ))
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
                                        Text(L10n.times(count))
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
                    .navigationTitle(L10n.t(zh: "选择区间", en: "Select Segment", fr: "Choisir un tronçon"))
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
                    Button(L10n.t(zh: "完成", en: "Done", fr: "Terminer"), action: onDismissSheet)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
