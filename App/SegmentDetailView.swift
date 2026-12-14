import SwiftUI

final class SegmentCatalogue: ObservableObject {
    struct LabelAnchor {
        let station: Station
        let lines: Set<String>
        let major: Bool
        let interchangeCount: Int
        let isTerminal: Bool
    }

    let anchors: [LabelAnchor]
    let names: [String: String]
    let byLine: [String: [SegmentKey]]
    let stationsByLine: [String: [Station]]
    let lines: [String]
    private let localGraphByLine: [String: [String: [Edge]]]

    init(network: Network) {
        let stationMap = Dictionary(uniqueKeysWithValues: network.stations.map { ($0.id, $0) })
        let names = stationMap.mapValues(\.name)
        self.names = names
        let majors = [
            "Châtelet", "Gare de Lyon", "Saint-Lazare", "République", "Gare du Nord",
            "Montparnasse - Bienvenüe", "Nation", "Charles de Gaulle - Étoile",
            "Bastille", "La Défense", "Saint-Denis Pleyel", "Aéroport d’Orly",
            "Aéroport d'Orly", "Place d'Italie", "Place d’Italie", "Opéra",
            "Concorde", "Strasbourg - Saint-Denis", "Gare de l'Est", "Gare de l’Est",
            "Bercy", "Château de Vincennes"
        ]
        var stationLines = [String: Set<String>]()
        var lineStationIDs = [String: Set<String>]()
        var metroNeighbors = [String: [String: Set<String>]]()
        for edge in network.edges {
            stationLines[edge.a, default: []].insert(edge.line)
            stationLines[edge.b, default: []].insert(edge.line)
            lineStationIDs[edge.line, default: []].insert(edge.a)
            lineStationIDs[edge.line, default: []].insert(edge.b)
            if AtlasTransport.mode(for: edge.line) == .metro {
                metroNeighbors[edge.line, default: [:]][edge.a, default: []].insert(edge.b)
                metroNeighbors[edge.line, default: [:]][edge.b, default: []].insert(edge.a)
            }
        }
        var terminalIDs = Set<String>()
        for (_, adjacency) in metroNeighbors {
            for (stationID, neighbors) in adjacency where neighbors.count == 1 {
                terminalIDs.insert(stationID)
            }
        }
        let rawAnchors = network.stations.map { station -> LabelAnchor in
            let allLines = stationLines[station.id] ?? []
            let metroLineCount = allLines.filter { AtlasTransport.mode(for: $0) == .metro }.count
            return LabelAnchor(
                station: station,
                lines: allLines,
                major: majors.contains(station.name),
                interchangeCount: metroLineCount,
                isTerminal: terminalIDs.contains(station.id)
            )
        }
        anchors = rawAnchors.sorted { lhs, rhs in
            let leftMajor = majors.firstIndex(of: lhs.station.name) ?? .max
            let rightMajor = majors.firstIndex(of: rhs.station.name) ?? .max
            if leftMajor != rightMajor { return leftMajor < rightMajor }
            if lhs.interchangeCount != rhs.interchangeCount { return lhs.interchangeCount > rhs.interchangeCount }
            if lhs.isTerminal != rhs.isTerminal { return lhs.isTerminal && !rhs.isTerminal }
            return (lhs.station.name, lhs.station.id) < (rhs.station.name, rhs.station.id)
        }

        let allLines = Set(network.edges.map(\.line))
        var localGraphByLine = [String: [String: [Edge]]]()
        var grouped = [String: [SegmentKey]]()
        for lineID in allLines {
            let local = network.localEdges(for: lineID)
            localGraphByLine[lineID] = Dictionary(grouping: local, by: \.a)
            let keys = Set(local.map { SegmentKey(line: $0.line, a: $0.a, b: $0.b) })
            if !keys.isEmpty {
                grouped[lineID] = Array(keys)
            }
        }
        self.localGraphByLine = localGraphByLine
        for rail in RegionalRail.bundled.lines {
            let existing = Set(grouped[rail.id] ?? [])
            let combined = existing.union(rail.segments.map(\.key))
            if !combined.isEmpty {
                grouped[rail.id] = Array(combined)
            }
        }
        byLine = grouped.mapValues { keys in
            keys.sorted { (names[$0.a] ?? $0.a, names[$0.b] ?? $0.b) < (names[$1.a] ?? $1.a, names[$1.b] ?? $1.b) }
        }
        stationsByLine = lineStationIDs.mapValues { ids in
            ids.compactMap { stationMap[$0] }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        lines = byLine.keys.sorted(by: MetroMapGeometry.lineOrder)
    }

    func stationName(_ id: String) -> String {
        names[id] ?? id
    }

    func title(_ key: SegmentKey) -> String {
        "\(stationName(key.a)) ↔ \(stationName(key.b))"
    }

    func segments(for line: String) -> [SegmentKey] {
        byLine[line] ?? []
    }

    func endpoints(_ candidate: Candidate) -> String {
        guard let first = candidate.stops.first, let last = candidate.stops.last else {
            return L10n.t(zh: "未知站点", en: "Unknown station", fr: "Station inconnue")
        }
        return "\(stationName(first)) → \(stationName(last))"
    }

    func itinerary(_ candidate: Candidate) -> String {
        guard let first = candidate.lines.first else {
            return L10n.t(zh: "未知线路", en: "Unknown line", fr: "Ligne inconnue")
        }
        var result = [AtlasStyle.displayName(for: first)]
        for index in candidate.lines.indices.dropFirst()
        where candidate.lines[index] != candidate.lines[index - 1] && candidate.stops.indices.contains(index) {
            let stopName = stationName(candidate.stops[index])
            result += [
                L10n.t(zh: "\(stopName) 换乘", en: "Transfer at \(stopName)", fr: "Corresp. \(stopName)"),
                AtlasStyle.displayName(for: candidate.lines[index])
            ]
        }
        return result.joined(separator: " · ")
    }

    func matchingRides(for key: SegmentKey, in entries: [RideEntry], network: Network, period: RidePeriod, now: Date) -> [RideEntry] {
        var seen = Set<UUID>()
        var matches = [RideEntry]()
        for entry in entries.reversed() where seen.insert(entry.id).inserted {
            guard period.includes(entry.ride.end.date, now: now),
                  let index = entry.selectedIndex,
                  entry.ride.candidates.indices.contains(index),
                  entry.userConfirmed || (entry.ride.confirmed && index == 0) else { continue }
            let candidate = entry.ride.candidates[index]
            guard candidate.stops.count == candidate.lines.count + 1 else { continue }
            let traverses = candidate.lines.enumerated().contains { idx, line in
                let directed = DirectedSegmentKey(line: line, a: candidate.stops[idx], b: candidate.stops[idx + 1])
                return network.expandDirectedEdge(directed, localGraphByLine: localGraphByLine).contains { $0.segment == key }
            }
            if traverses {
                matches.append(entry)
            }
        }
        return matches.sorted { $0.ride.end.date > $1.ride.end.date }
    }
}

struct SegmentDetailView: View {
    let key: SegmentKey
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter
    var inSheet: Bool = false
    var onOpenLineDetail: ((String) -> Void)? = nil
    var onOpenRide: ((UUID) -> Void)? = nil

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = tick.date
            let counts = SegmentStatistics.counts(entries: model.entries, network: model.network, period: router.period, now: now)
            let directed = SegmentStatistics.directedCounts(entries: model.entries, network: model.network, period: router.period, now: now)
            let total = counts[key, default: 0]
            let forward = directed[DirectedSegmentKey(line: key.line, a: key.a, b: key.b), default: 0]
            let backward = directed[DirectedSegmentKey(line: key.line, a: key.b, b: key.a), default: 0]
            let related = catalogue.matchingRides(for: key, in: model.entries, network: model.network, period: router.period, now: now)
            let color = AtlasStyle.color(for: key.line)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heroCard(color: color, total: total)

                    if total > 0 {
                        directionCard(color: color, forward: forward, backward: backward)
                    }

                    actionRow

                    relatedRidesSection(related)
                }
                .padding(18)
            }
            .background(AtlasStyle.background.ignoresSafeArea())
            .navigationTitle(L10n.t(zh: "区间详情", en: "Segment Details", fr: "Détail du tronçon"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func heroCard(color: Color, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(AtlasStyle.modeTitle(for: key.line))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AtlasStyle.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(key.line)
                            .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                            .foregroundStyle(color)
                            .accessibilityLabel(AtlasStyle.displayName(for: key.line))
                        if let modelName = AtlasStyle.modelName(for: key.line) {
                            Text(modelName)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AtlasStyle.muted)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.08), in: Capsule())
                        }
                    }
                }
                Spacer()
                AtlasTrainIcon(line: key.line, color: color)
                    .frame(height: 74)
            }

            Text(catalogue.title(key))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            Capsule()
                .fill(color)
                .frame(height: 2.5)
                .accessibilityHidden(true)

            HStack {
                Menu {
                    Picker(L10n.t(zh: "时间范围", en: "Time Range", fr: "Période"), selection: $router.period) {
                        Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                        Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                        Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
                    }
                } label: {
                    Label(router.period.mapTitle, systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AtlasStyle.muted)
                }

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(total, format: .number)
                        .font(.system(.title, design: .monospaced).weight(.semibold))
                        .foregroundStyle(total > 0 ? AtlasStyle.accent : .white)
                    Text(L10n.t(zh: "次", en: total == 1 ? "ride" : "rides", fr: "fois"))
                        .font(.subheadline)
                        .foregroundStyle(AtlasStyle.muted)
                }
            }
        }
        .padding(20)
        .atlasGlass(radius: 26)
    }

    private func directionCard(color: Color, forward: Int, backward: Int) -> some View {
        let sum = max(1, forward + backward)
        return VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t(zh: "分方向统计", en: "BY DIRECTION", fr: "PAR DIRECTION"))
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .tracking(1)
                .foregroundStyle(AtlasStyle.muted)
                .accessibilityAddTraits(.isHeader)

            directionRow(
                from: catalogue.stationName(key.a),
                to: catalogue.stationName(key.b),
                count: forward,
                ratio: CGFloat(forward) / CGFloat(sum),
                color: color
            )
            directionRow(
                from: catalogue.stationName(key.b),
                to: catalogue.stationName(key.a),
                count: backward,
                ratio: CGFloat(backward) / CGFloat(sum),
                color: color.opacity(0.75)
            )
        }
        .padding(16)
        .atlasCard(radius: 20)
    }

    private func directionRow(from: String, to: String, count: Int, ratio: CGFloat, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(from) → \(to)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(L10n.times(count))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(count > 0 ? AtlasStyle.accent : AtlasStyle.muted)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(color)
                        .frame(width: count > 0 ? max(8, proxy.size.width * ratio) : 0)
                }
            }
            .frame(height: 6)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            if let onOpenLineDetail {
                Button {
                    onOpenLineDetail(key.line)
                } label: {
                    Label(L10n.t(zh: "线路详情", en: "Line Details", fr: "Détails ligne"), systemImage: "tram")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.white)
                        .atlasCard(radius: 14)
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: AtlasDestination.lineDetail(key.line)) {
                    Label(L10n.t(zh: "线路详情", en: "Line Details", fr: "Détails ligne"), systemImage: "tram")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.white)
                        .atlasCard(radius: 14)
                }
                .buttonStyle(.plain)
            }

            if !inSheet {
                Button {
                    router.openLineOnMap(key.line, segment: key)
                } label: {
                    Label(L10n.t(zh: "在地图查看", en: "Show on Map", fr: "Voir sur le plan"), systemImage: "map")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(AtlasStyle.canvas)
                        .background(AtlasStyle.accent, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func relatedRidesSection(_ rides: [RideEntry]) -> some View {
        let displayed = Array(rides.prefix(10))
        return VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t(zh: "经过此区间的行程", en: "RIDES ON THIS SEGMENT", fr: "TRAJETS SUR CE TRONÇON"))
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .tracking(1)
                .foregroundStyle(AtlasStyle.muted)
                .accessibilityAddTraits(.isHeader)

            if displayed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t(zh: "此时间段尚未经过该区间", en: "Not ridden in this period", fr: "Non parcouru sur cette période"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                    Text(L10n.t(
                        zh: "乘车点亮后，相关行程记录会展示在这里。",
                        en: "Matching rides will appear here once you travel this segment.",
                        fr: "Les trajets correspondants apparaîtront ici dès que vous l'emprunterez."
                    ))
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .atlasCard(radius: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(displayed) { entry in
                        let candidate = entry.selectedIndex.flatMap {
                            entry.ride.candidates.indices.contains($0) ? entry.ride.candidates[$0] : nil
                        } ?? entry.ride.candidates.first
                        if let onOpenRide {
                            Button {
                                onOpenRide(entry.id)
                            } label: {
                                relatedRideRow(entry, candidate: candidate)
                            }
                            .buttonStyle(.plain)
                        } else {
                            NavigationLink(value: AtlasDestination.ride(entry.id)) {
                                relatedRideRow(entry, candidate: candidate)
                            }
                            .buttonStyle(.plain)
                        }
                        if entry.id != displayed.last?.id {
                            Divider().overlay(AtlasStyle.border)
                        }
                    }
                }
                .atlasCard(radius: 18)
            }
        }
    }

    private func relatedRideRow(_ entry: RideEntry, candidate: Candidate?) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.map(catalogue.endpoints) ?? L10n.t(zh: "已记录行程", en: "Recorded ride", fr: "Trajet enregistré"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(entry.ride.end.date.formatted(Date.FormatStyle().month(.defaultDigits).day(.defaultDigits).hour().minute().paris)) · \(AtlasTime.durationText(entry.ride.end.date.timeIntervalSince(entry.ride.start.date)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AtlasStyle.muted)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AtlasStyle.muted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct SegmentListView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter
    let transport: AtlasTransport
    let initialLine: String?

    private struct SegmentSection: Identifiable {
        let line: String
        let segments: [SegmentKey]
        var id: String { line }
    }

    private enum VisitFilter: String, CaseIterable {
        case all
        case visited
        case unvisited

        var title: String {
            switch self {
            case .all: return L10n.t(zh: "全部", en: "All", fr: "Tous")
            case .visited: return L10n.t(zh: "已点亮", en: "Lit", fr: "Éclairés")
            case .unvisited: return L10n.t(zh: "未乘坐", en: "Unvisited", fr: "Non parcourus")
            }
        }
    }

    private enum SortOrder: String, CaseIterable {
        case byLine
        case byCount

        var title: String {
            switch self {
            case .byLine: return L10n.t(zh: "按线路", en: "By Line", fr: "Par ligne")
            case .byCount: return L10n.t(zh: "按次数", en: "By Count", fr: "Par fréquence")
            }
        }
    }

    @State private var query = ""
    @State private var filter: VisitFilter = .all
    @State private var sortOrder: SortOrder = .byLine

    private var targetLines: [String] {
        if let initialLine { return [initialLine] }
        let metro = transport.showsMetro ? MetroMapGeometry.bundled.lines : []
        let regional = RegionalRail.bundled.lines
            .filter { transport.includes($0.id) }
            .map(\.id)
        return metro + regional
    }

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let counts = SegmentStatistics.counts(entries: model.entries, network: model.network, period: router.period, now: tick.date)
            let allLineSegments = targetLines.map { line in
                SegmentSection(line: line, segments: catalogue.segments(for: line))
            }
            let totalSegments = allLineSegments.reduce(0) { $0 + $1.segments.count }
            let litSegments = allLineSegments.reduce(0) { partial, item in
                partial + item.segments.filter { counts[$0, default: 0] > 0 }.count
            }
            let filteredSections = buildSections(from: allLineSegments, counts: counts)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    progressHeader(lit: litSegments, total: totalSegments)
                    filterControls

                    if sortOrder == .byCount {
                        let flat = filteredSections.flatMap(\.segments).sorted { lhs, rhs in
                            let lCount = counts[lhs, default: 0]
                            let rCount = counts[rhs, default: 0]
                            if lCount != rCount { return lCount > rCount }
                            return (lhs.line, catalogue.title(lhs)) < (rhs.line, catalogue.title(rhs))
                        }
                        if !flat.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(flat, id: \.self) { key in
                                    segmentRow(key, count: counts[key, default: 0], showLineBadge: true)
                                    if key != flat.last {
                                        Divider().overlay(AtlasStyle.border)
                                    }
                                }
                            }
                            .atlasCard(radius: 18)
                        }
                    } else {
                        ForEach(filteredSections) { section in
                            sectionView(line: section.line, segments: section.segments, counts: counts)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .background(AtlasStyle.background.ignoresSafeArea())
            .navigationTitle(
                initialLine.map {
                    let name = AtlasStyle.displayName(for: $0)
                    return L10n.t(zh: "\(name)区间", en: "\(name) Segments", fr: "Tronçons · \(name)")
                } ?? L10n.t(zh: "区间列表", en: "Segments", fr: "Tronçons")
            )
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: L10n.t(zh: "搜索站名或线路", en: "Search stations or lines", fr: "Rechercher station ou ligne"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker(L10n.t(zh: "时间范围", en: "Time Range", fr: "Période"), selection: $router.period) {
                            Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                            Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                            Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
                        }
                    } label: {
                        Label(router.period.mapTitle, systemImage: "calendar")
                    }
                }
            }
            .overlay {
                if filteredSections.isEmpty {
                    if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView.search
                    } else if totalSegments == 0 {
                        ContentUnavailableView(
                            L10n.t(zh: "暂无区间数据", en: "No Segment Data", fr: "Aucun tronçon"),
                            systemImage: "tram"
                        )
                    } else {
                        ContentUnavailableView {
                            Label(
                                L10n.t(zh: "暂无符合筛选条件的区间", en: "No Matching Segments", fr: "Aucun tronçon correspondant"),
                                systemImage: "line.3.horizontal.decrease.circle"
                            )
                        } description: {
                            Text(L10n.t(zh: "可切换筛选条件或时间范围查看。", en: "Try changing the filter or time range.", fr: "Essayez un autre filtre ou une autre période."))
                        } actions: {
                            Button(L10n.t(zh: "显示全部区间", en: "Show All Segments", fr: "Tout afficher")) {
                                filter = .all
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AtlasStyle.accent)
                            .foregroundStyle(AtlasStyle.canvas)
                        }
                    }
                }
            }
        }
    }

    private func buildSections(from raw: [SegmentSection], counts: [SegmentKey: Int]) -> [SegmentSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return raw.compactMap { item in
            let lineMatches = !needle.isEmpty && AtlasStyle.displayName(for: item.line)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .contains(needle)
            let filtered = item.segments.filter { key in
                let count = counts[key, default: 0]
                switch filter {
                case .all: break
                case .visited: guard count > 0 else { return false }
                case .unvisited: guard count == 0 else { return false }
                }
                if needle.isEmpty || lineMatches { return true }
                let title = catalogue.title(key).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                return title.contains(needle)
            }
            return filtered.isEmpty ? nil : SegmentSection(line: item.line, segments: filtered)
        }
    }

    private func progressHeader(lit: Int, total: Int) -> some View {
        let ratio = total > 0 ? Double(lit) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.t(
                    zh: "已点亮 \(lit) / \(total) 个区间",
                    en: "\(lit) / \(total) segments lit",
                    fr: "\(lit) / \(total) tronçons éclairés"
                ))
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
                Spacer()
                Text(ratio, format: .percent.precision(.fractionLength(0)))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AtlasStyle.accent)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(AtlasStyle.accent)
                        .frame(width: ratio > 0 ? max(8, proxy.size.width * CGFloat(ratio)) : 0)
                }
            }
            .frame(height: 6)
            Text(L10n.t(
                zh: "时间范围：\(router.period.mapTitle)",
                en: "Period: \(router.period.mapTitle)",
                fr: "Période : \(router.period.mapTitle)"
            ))
            .font(.caption)
            .foregroundStyle(AtlasStyle.muted)
        }
        .padding(16)
        .atlasCard(radius: 18)
    }

    private var filterControls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(VisitFilter.allCases, id: \.self) { option in
                    let selected = filter == option
                    Button {
                        filter = option
                    } label: {
                        Text(option.title)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .foregroundStyle(selected ? AtlasStyle.canvas : .white)
                            .background(selected ? AtlasStyle.accent : AtlasStyle.surface.opacity(0.9), in: Capsule())
                            .overlay {
                                if !selected {
                                    Capsule().strokeBorder(AtlasStyle.border, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Spacer(minLength: 4)
            Menu {
                Picker(L10n.t(zh: "排序方式", en: "Sort By", fr: "Trier par"), selection: $sortOrder) {
                    ForEach(SortOrder.allCases, id: \.self) { order in
                        Text(order.title).tag(order)
                    }
                }
            } label: {
                Label(sortOrder.title, systemImage: "arrow.up.arrow.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 34)
                    .atlasCard(radius: 17)
            }
        }
    }

    private func sectionView(line: String, segments: [SegmentKey], counts: [SegmentKey: Int]) -> some View {
        let color = AtlasStyle.color(for: line)
        let total = catalogue.segments(for: line).count
        let lit = catalogue.segments(for: line).filter { counts[$0, default: 0] > 0 }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AtlasLineBadge(line: line, color: color)
                Text(AtlasStyle.displayName(for: line))
                    .font(.headline)
                    .foregroundStyle(.white)
                if let modelName = AtlasStyle.modelName(for: line) {
                    Text(modelName)
                        .font(.caption)
                        .foregroundStyle(AtlasStyle.muted)
                }
                Spacer()
                Text("\(lit) / \(total)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(lit > 0 ? AtlasStyle.accent : AtlasStyle.muted)
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(segments, id: \.self) { key in
                    segmentRow(key, count: counts[key, default: 0], showLineBadge: false)
                    if key != segments.last {
                        Divider().overlay(AtlasStyle.border)
                    }
                }
            }
            .atlasCard(radius: 18)
        }
    }

    private func segmentRow(_ key: SegmentKey, count: Int, showLineBadge: Bool) -> some View {
        let color = AtlasStyle.color(for: key.line)
        return NavigationLink(value: AtlasDestination.segmentDetail(key)) {
            HStack(spacing: 10) {
                if showLineBadge {
                    AtlasLineBadge(line: key.line, color: color)
                } else {
                    Circle()
                        .fill(count > 0 ? color : Color.white.opacity(0.18))
                        .frame(width: 8, height: 8)
                }
                Text(catalogue.title(key))
                    .font(.subheadline.weight(count > 0 ? .medium : .regular))
                    .foregroundStyle(count > 0 ? .white : AtlasStyle.muted)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(L10n.times(count))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(count > 0 ? AtlasStyle.accent : AtlasStyle.muted)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AtlasStyle.muted.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
