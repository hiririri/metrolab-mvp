import SwiftUI

struct FleetView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedMode: AtlasTransport = .all
    @State private var visitedOnly = false

    private let geometry = MetroMapGeometry.bundled
    private let regional = RegionalRail.bundled.lines

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = tick.date
            let summary = AtlasJourneySummary(entries: model.entries, period: router.period, now: now)
            let segmentCounts = SegmentStatistics.counts(entries: model.entries, network: model.network, period: router.period, now: now)
            let metro = Set(model.network.edges.map(\.line)).union(geometry.lines).subtracting(regional.map(\.id))
            let metroLines = metro.sorted(by: MetroMapGeometry.lineOrder).map {
                FleetLine(id: $0, color: AtlasStyle.color(for: $0))
            }
            let rerLines = regional.filter { AtlasTransport.rer.includes($0.id) }.map {
                FleetLine(id: $0.id, color: $0.color)
            }
            let tramLines = regional.filter { AtlasTransport.tram.includes($0.id) }.map {
                FleetLine(id: $0.id, color: $0.color)
            }
            let total = metro.count + regional.count
            let visited = metro.union(regional.map(\.id)).intersection(summary.rideCountsByLine.keys).count

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(visited: visited, total: total)
                    filterBar

                    if total == 0 {
                        ContentUnavailableView("暂无线路数据", systemImage: "tram")
                    } else {
                        let sections = visibleSections(metro: metroLines, rer: rerLines, tram: tramLines, counts: summary.rideCountsByLine)
                        if sections.isEmpty {
                            ContentUnavailableView {
                                Label("此筛选下暂无已点亮线路", systemImage: "tram")
                            } description: {
                                Text("切换时间范围或关闭「仅看已点亮」查看全部车队。")
                            } actions: {
                                Button("查看全部线路") {
                                    visitedOnly = false
                                    selectedMode = .all
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(AtlasStyle.accent)
                                .foregroundStyle(AtlasStyle.canvas)
                            }
                            .padding(.top, 20)
                        } else {
                            ForEach(sections, id: \.transport) { section in
                                fleetSection(
                                    section.transport,
                                    lines: section.lines,
                                    allCount: section.totalCount,
                                    litCount: section.litCount,
                                    rideCounts: summary.rideCountsByLine,
                                    segmentCounts: segmentCounts
                                )
                            }
                            Text("点按线路查看区间覆盖与近期行程，长按可直达地图。各线路展示代表车型，外观为示意。")
                                .font(.footnote)
                                .foregroundStyle(AtlasStyle.muted)
                        }
                    }
                }
                .atlasCollectionContent()
            }
        }
        .atlasCollectionScreen()
    }

    private func header(visited: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title.fixedSize()
                    Spacer(minLength: 0)
                    progress(visited: visited, total: total).fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    title
                    progress(visited: visited, total: total)
                }
            }

            HStack(spacing: 10) {
                Menu {
                    Picker("时间范围", selection: $router.period) {
                        Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                        Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                        Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
                    }
                } label: {
                    Label(router.period.mapTitle, systemImage: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .atlasCard(radius: 17)
                }

                Spacer(minLength: 0)

                Button {
                    visitedOnly.toggle()
                } label: {
                    Label("仅看已点亮", systemImage: visitedOnly ? "checkmark.circle.fill" : "circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(visitedOnly ? AtlasStyle.canvas : .white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(visitedOnly ? AtlasStyle.accent : AtlasStyle.surface.opacity(0.9), in: Capsule())
                        .overlay {
                            if !visitedOnly {
                                Capsule().strokeBorder(AtlasStyle.border, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach([AtlasTransport.all, .metro, .rer, .tram], id: \.self) { mode in
                    let selected = selectedMode == mode
                    Button {
                        selectedMode = mode
                    } label: {
                        Text(mode == .all ? "全部网络" : mode.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .foregroundStyle(selected ? AtlasStyle.canvas : .white)
                            .background(selected ? AtlasStyle.accent : AtlasStyle.surface.opacity(0.86), in: Capsule())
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
        }
        .scrollIndicators(.hidden)
    }

    private struct FleetSectionData {
        let transport: AtlasTransport
        let lines: [FleetLine]
        let litCount: Int
        let totalCount: Int
    }

    private func visibleSections(
        metro: [FleetLine],
        rer: [FleetLine],
        tram: [FleetLine],
        counts: [String: Int]
    ) -> [FleetSectionData] {
        let candidates: [(AtlasTransport, [FleetLine])] = [(.metro, metro), (.rer, rer), (.tram, tram)]
        return candidates.compactMap { mode, lines in
            guard selectedMode == .all || selectedMode == mode, !lines.isEmpty else { return nil }
            let litCount = lines.filter { counts[$0.id, default: 0] > 0 }.count
            let displayed = visitedOnly ? lines.filter { counts[$0.id, default: 0] > 0 } : lines
            guard !displayed.isEmpty else { return nil }
            return FleetSectionData(transport: mode, lines: displayed, litCount: litCount, totalCount: lines.count)
        }
    }

    @ViewBuilder
    private func fleetSection(
        _ transport: AtlasTransport,
        lines: [FleetLine],
        allCount: Int,
        litCount: Int,
        rideCounts: [String: Int],
        segmentCounts: [SegmentKey: Int]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(transport.rawValue)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("已点亮 \(litCount) / \(allCount)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(litCount > 0 ? AtlasStyle.accent : AtlasStyle.muted)
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 155 : 98), spacing: 10)],
                spacing: 10
            ) {
                ForEach(lines) { line in
                    let segments = catalogue.segments(for: line.id)
                    let litSegments = segments.filter { segmentCounts[$0, default: 0] > 0 }.count
                    let coverage = segments.isEmpty ? 0.0 : Double(litSegments) / Double(segments.count)
                    NavigationLink(value: AtlasDestination.lineDetail(line.id)) {
                        FleetLineTile(
                            line: line,
                            count: rideCounts[line.id, default: 0],
                            coverage: coverage,
                            transport: transport
                        )
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("在地图中聚焦", systemImage: "map") {
                            router.openLineOnMap(line.id)
                        }
                        Button("补记此线路行程", systemImage: "plus") {
                            router.presentManualEntry(line: line.id)
                        }
                    }
                }
            }
        }
    }

    private var title: some View {
        Text("我的车队")
            .font(.largeTitle.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private func progress(visited: Int, total: Int) -> some View {
        Text("\(visited) / \(total)")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .atlasGlass(radius: 18)
            .accessibilityLabel("已点亮 \(visited) 条线路，共 \(total) 条")
    }
}

private struct FleetLine: Identifiable {
    let id: String
    let color: Color
}

private struct FleetLineTile: View {
    let line: FleetLine
    let count: Int
    let coverage: Double
    let transport: AtlasTransport

    var body: some View {
        let modelName = AtlasStyle.modelName(for: line.id)
        let visited = count > 0

        VStack(spacing: 7) {
            AtlasTrainIcon(line: line.id, color: line.color)
                .frame(width: 66, height: 74)
                .opacity(visited ? 1 : 0.32)

            HStack(spacing: 6) {
                AtlasLineBadge(line: line.id, color: line.color)
                Text(count, format: .number)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(visited ? .white : AtlasStyle.muted)
            }

            if let modelName {
                Text(modelName)
                    .font(.caption2)
                    .foregroundStyle(AtlasStyle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(line.color)
                        .frame(width: coverage > 0 ? max(4, proxy.size.width * CGFloat(coverage)) : 0)
                }
            }
            .frame(height: 3.5)
            .padding(.horizontal, 10)
            .padding(.top, 2)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(
            (visited ? AtlasStyle.surfaceElevated.opacity(0.72) : AtlasStyle.surface.opacity(0.45)),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(visited ? line.color.opacity(0.42) : AtlasStyle.border, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AtlasStyle.displayName(for: line.id))
        .accessibilityValue(accessibilityValue(model: modelName))
        .accessibilityHint("查看此线路详情")
    }

    private func accessibilityValue(model: String?) -> Text {
        if let model { return Text("\(count) 次乘坐，代表车型 \(model)") }
        return Text("\(count) 次乘坐")
    }
}

struct AtlasInsightsView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var rideCountSize = 68.0
    private let geometry = MetroMapGeometry.bundled

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let summary = AtlasJourneySummary(entries: model.entries, period: router.period, now: tick.date)
            let totalLineCount = Set(model.network.edges.map(\.line))
                .union(geometry.lines)
                .union(RegionalRail.bundled.lines.map(\.id))
                .count
            let hasAnyConfirmed = !AtlasJourneySummary(entries: model.entries, period: .all, now: tick.date).rideCountsByLine.isEmpty

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("出行节奏")
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)

                    if typeSize.isAccessibilitySize {
                        Menu {
                            periodPicker
                        } label: {
                            Label(router.period.mapTitle, systemImage: "calendar")
                                .frame(minHeight: 44)
                        }
                    } else {
                        periodPicker.pickerStyle(.segmented).frame(minHeight: 40)
                    }

                    totalsCard(summary, lineCount: totalLineCount)

                    if summary.rideCount == 0 {
                        emptyInsightCard(hasAnyConfirmed: hasAnyConfirmed)
                    } else {
                        modeBreakdownCard(summary)
                    }

                    heatmapCard(summary)
                    favouriteLinesSection(summary)
                }
                .atlasCollectionContent()
            }
        }
        .atlasCollectionScreen()
    }

    private var periodPicker: some View {
        Picker("时间范围", selection: $router.period) {
            Text("7 天").tag(RidePeriod.week)
            Text("30 天").tag(RidePeriod.month)
            Text("全部").tag(RidePeriod.all)
        }
    }

    private func totalsCard(_ summary: AtlasJourneySummary, lineCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已确认行程")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AtlasStyle.muted)
                    Text(summary.rideCount, format: .number)
                        .font(.system(size: rideCountSize, weight: .light).monospacedDigit())
                        .foregroundStyle(AtlasStyle.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                }
                Spacer(minLength: 8)
                if summary.rideCount > 0 {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("平均 \(AtlasTime.durationText(summary.averageDuration))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                        if summary.transferRideCount > 0 {
                            Text("含换乘 \(summary.transferRideCount) 次")
                                .font(.caption)
                                .foregroundStyle(AtlasStyle.muted)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)

            Divider().overlay(AtlasStyle.border)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                metric(
                    "乘车时长",
                    value: Text(summary.duration / 3600, format: .number.precision(.fractionLength(1))),
                    unit: Text(" 小时")
                )
                metric(
                    "覆盖线路",
                    value: Text(summary.rideCountsByLine.count, format: .number),
                    unit: Text(" / \(lineCount)")
                )
                metric(
                    "到访车站",
                    value: Text(summary.visitedStationCount, format: .number),
                    unit: Text(" 站")
                )
            }
        }
        .padding(18)
        .atlasCard(radius: 22)
    }

    private func emptyInsightCard(hasAnyConfirmed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(hasAnyConfirmed ? "此时间段暂无已确认行程" : "还没有出行统计数据")
                .font(.headline)
                .foregroundStyle(.white)
            Text(hasAnyConfirmed ? "切换到「全部」可查看历史统计，或在行程页确认待核对记录。" : "开启自动记录或手动补记行程后，这里会生成你的巴黎通勤节律。")
                .font(.subheadline)
                .foregroundStyle(AtlasStyle.muted)
            HStack(spacing: 10) {
                if hasAnyConfirmed && router.period != .all {
                    Button("查看全部记录") {
                        router.period = .all
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(AtlasStyle.accent, in: Capsule())
                    .foregroundStyle(AtlasStyle.canvas)
                    .buttonStyle(.plain)
                } else {
                    Button("开启自动记录") {
                        router.presentSettings()
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(AtlasStyle.accent, in: Capsule())
                    .foregroundStyle(AtlasStyle.canvas)
                    .buttonStyle(.plain)

                    Button("补记行程") {
                        router.presentManualEntry()
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .foregroundStyle(.white)
                    .atlasCard(radius: 20)
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .atlasCard(radius: 20)
    }

    private struct ModeShareItem: Identifiable {
        let mode: AtlasTransport
        let count: Int
        let color: Color
        var id: AtlasTransport { mode }
    }

    private func modeBreakdownCard(_ summary: AtlasJourneySummary) -> some View {
        let items: [ModeShareItem] = [
            ModeShareItem(mode: .metro, count: summary.ridesByTransport[.metro, default: 0], color: AtlasStyle.accent),
            ModeShareItem(mode: .rer, count: summary.ridesByTransport[.rer, default: 0], color: Color(red: 95/255, green: 162/255, blue: 248/255)),
            ModeShareItem(mode: .tram, count: summary.ridesByTransport[.tram, default: 0], color: Color(red: 244/255, green: 184/255, blue: 96/255)),
        ].filter { $0.count > 0 }
        let total = max(1, items.reduce(0) { $0 + $1.count })

        return VStack(alignment: .leading, spacing: 12) {
            Text("交通方式占比")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            GeometryReader { proxy in
                HStack(spacing: 3) {
                    ForEach(items) { item in
                        let width = max(8, (proxy.size.width - CGFloat(max(0, items.count - 1)) * 3) * CGFloat(item.count) / CGFloat(total))
                        Capsule()
                            .fill(item.color)
                            .frame(width: width)
                    }
                }
            }
            .frame(height: 10)

            HStack(spacing: 16) {
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        Circle().fill(item.color).frame(width: 8, height: 8)
                        Text(item.mode.rawValue)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                        Text("\(item.count) 次")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AtlasStyle.muted)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .atlasCard(radius: 20)
    }

    private func heatmapCard(_ summary: AtlasJourneySummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("乘车时段")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let peak = summary.peakSlot, summary.hourlyCounts[peak] > 0 {
                    let days = ["一", "二", "三", "四", "五", "六", "日"]
                    let hour = (peak / 7).formatted(.number.precision(.integerLength(2)))
                    Text("高峰：周\(days[peak % 7]) \(hour):00")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(AtlasStyle.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AtlasStyle.accent.opacity(0.14), in: Capsule())
                }
            }
            Text("按巴黎当地时间统计出发时段，点按或拖动格子查看精确次数。")
                .font(.subheadline)
                .foregroundStyle(AtlasStyle.muted)
            RideHoursChart(counts: summary.hourlyCounts)
                .id(router.period)
                .padding(.top, 4)
        }
        .padding(18)
        .atlasCard(radius: 20)
    }

    private func metric(_ label: LocalizedStringKey, value: Text, unit: Text) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                value.font(.title3.weight(.semibold).monospacedDigit())
                unit.font(.caption).foregroundStyle(AtlasStyle.muted)
            }
            Text(label).font(.caption).foregroundStyle(AtlasStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func favouriteLinesSection(_ summary: AtlasJourneySummary) -> some View {
        let ranked = summary.rideCountsByLine.keys.sorted { lhs, rhs in
            let left = summary.rideCountsByLine[lhs, default: 0]
            let right = summary.rideCountsByLine[rhs, default: 0]
            return left == right ? MetroMapGeometry.lineOrder(lhs, rhs) : left > right
        }
        let maxCount = max(1, ranked.first.flatMap { summary.rideCountsByLine[$0] } ?? 1)

        return VStack(alignment: .leading, spacing: 10) {
            Text("常乘线路")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            if ranked.isEmpty {
                Text("此时间段暂无已确认行程。")
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .atlasCard(radius: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(ranked, id: \.self) { line in
                        let color = AtlasStyle.color(for: line)
                        let count = summary.rideCountsByLine[line, default: 0]
                        NavigationLink(value: AtlasDestination.lineDetail(line)) {
                            HStack(spacing: 12) {
                                AtlasTrainIcon(line: line, color: color)
                                    .frame(width: 36, height: 42)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        AtlasLineBadge(line: line, color: color)
                                            .accessibilityHidden(true)
                                        Text(AtlasStyle.displayName(for: line))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                        Spacer(minLength: 4)
                                        Text("\(count) 次")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(AtlasStyle.accent)
                                    }
                                    GeometryReader { proxy in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.08))
                                            Capsule().fill(color)
                                                .frame(width: max(8, proxy.size.width * CGFloat(count) / CGFloat(maxCount)))
                                        }
                                    }
                                    .frame(height: 5)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AtlasStyle.muted)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(minHeight: 58)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                            .accessibilityHint("查看此线路详情")
                        }
                        .buttonStyle(.plain)
                        if line != ranked.last {
                            Divider().overlay(AtlasStyle.border)
                        }
                    }
                }
                .atlasCard(radius: 20)
            }
        }
    }
}

private struct RideHoursChart: View {
    let counts: [Int]
    @State private var selected: Int?
    private let days = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        let active = counts.indices.filter { counts[$0] > 0 }
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 5) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: 30, height: 1)
                    ForEach(days, id: \.self) { day in
                        Text(day).frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(0..<24, id: \.self) { hour in
                            Color.clear
                                .overlay(alignment: .leading) {
                                    if hour.isMultiple(of: 4) {
                                        Text(hour, format: .number.precision(.integerLength(2)))
                                    }
                                }
                        }
                    }
                    .frame(width: 30)
                    GeometryReader { proxy in
                        Canvas { context, size in
                            drawCells(in: context, size: size)
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    select(value.location, in: proxy.size)
                                }
                        )
                    }
                }
                .frame(height: 336)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(AtlasStyle.muted)
            .sensoryFeedback(.selection, trigger: selected)
            .accessibilityRepresentation {
                VStack(alignment: .leading) {
                    if active.isEmpty {
                        Text("此时间段暂无乘车记录。")
                    }
                    ForEach(active, id: \.self) { slot in
                        detail(slot)
                    }
                }
            }

            HStack {
                if let selected {
                    detail(selected)
                        .foregroundStyle(AtlasStyle.accent)
                        .fontWeight(.semibold)
                        .accessibilityHidden(true)
                } else if active.isEmpty {
                    Text("此时间段暂无乘车记录。").accessibilityHidden(true)
                } else {
                    Text("点按或拖动格子查看精确次数。").accessibilityHidden(true)
                }
                Spacer(minLength: 8)
                HStack(spacing: 3) {
                    Text("少").font(.caption2)
                    ForEach([0.08, 0.35, 0.65, 1.0], id: \.self) { alpha in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(alpha < 0.1 ? Color.white.opacity(0.08) : AtlasStyle.accent.opacity(alpha))
                            .frame(width: 9, height: 9)
                    }
                    Text("多").font(.caption2)
                }
                .accessibilityHidden(true)
            }
        }
        .font(.footnote)
        .foregroundStyle(AtlasStyle.muted)
    }

    private func drawCells(in context: GraphicsContext, size: CGSize) {
        let maximum = Double(max(1, counts.max() ?? 0))
        let width = size.width / 7
        let height = size.height / 24
        for slot in counts.indices {
            let rect = CGRect(
                x: Double(slot % 7) * width,
                y: Double(slot / 7) * height,
                width: width,
                height: height
            ).insetBy(dx: 1.8, dy: 1.8)
            let shape = Path(roundedRect: rect, cornerRadius: 3)
            let color = counts[slot] == 0
                ? Color.white.opacity(0.08)
                : AtlasStyle.accent.opacity(0.28 + 0.72 * Double(counts[slot]) / maximum)
            context.fill(shape, with: .color(color))
            if selected == slot {
                context.stroke(shape, with: .color(.white), lineWidth: 1.6)
            }
        }
    }

    private func select(_ point: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let day = min(6, max(0, Int(point.x / size.width * 7)))
        let hour = min(23, max(0, Int(point.y / size.height * 24)))
        let next = hour * 7 + day
        if selected != next {
            selected = next
        }
    }

    private func detail(_ slot: Int) -> Text {
        let hour = (slot / 7).formatted(.number.precision(.integerLength(2)))
        return Text("星期\(days[slot % 7]) \(hour):00 · \(counts[slot]) 次")
    }
}

private extension View {
    func atlasCollectionContent() -> some View {
        padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
    }

    func atlasCollectionScreen() -> some View {
        foregroundStyle(.white)
            .background { AtlasStyle.background.ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
    }
}

struct AtlasJourneySummary {
    private(set) var rideCount = 0
    private(set) var rideCountsByLine = [String: Int]()
    private(set) var ridesByTransport = [AtlasTransport: Int]()
    private(set) var duration: TimeInterval = 0
    private(set) var longestRideDuration: TimeInterval = 0
    private(set) var transferRideCount = 0
    private(set) var visitedStationCount = 0
    private(set) var totalSegmentsTraversed = 0
    private(set) var hourlyCounts = [Int](repeating: 0, count: 24 * 7)

    var averageDuration: TimeInterval {
        rideCount > 0 ? duration / Double(rideCount) : 0
    }

    var peakSlot: Int? {
        guard let maxVal = hourlyCounts.max(), maxVal > 0 else { return nil }
        return hourlyCounts.firstIndex(of: maxVal)
    }

    init(entries: [RideEntry], period: RidePeriod, now: Date) {
        let calendar = AtlasTime.parisCalendar
        var seen = Set<UUID>()
        var visitedStations = Set<String>()

        for entry in entries.reversed() where seen.insert(entry.id).inserted {
            let ride = entry.ride
            guard period.includes(ride.end.date, now: now),
                  let index = entry.selectedIndex, ride.candidates.indices.contains(index),
                  entry.userConfirmed || (ride.confirmed && index == 0) else { continue }
            let candidate = ride.candidates[index]
            guard !candidate.lines.isEmpty, candidate.stops.count == candidate.lines.count + 1 else { continue }

            let rideDuration = max(0, ride.end.date.timeIntervalSince(ride.start.date))
            rideCount += 1
            duration += rideDuration
            longestRideDuration = max(longestRideDuration, rideDuration)
            totalSegmentsTraversed += candidate.lines.count
            visitedStations.formUnion(candidate.stops)

            let uniqueLines = Set(candidate.lines)
            if uniqueLines.count > 1 {
                transferRideCount += 1
            }
            for line in uniqueLines {
                rideCountsByLine[line, default: 0] += 1
            }
            let modes = Set(candidate.lines.map { AtlasTransport.mode(for: $0) })
            for mode in modes {
                ridesByTransport[mode, default: 0] += 1
            }

            let hour = calendar.component(.hour, from: ride.start.date)
            let day = (calendar.component(.weekday, from: ride.start.date) + 5) % 7
            hourlyCounts[hour * 7 + day] += 1
        }
        visitedStationCount = visitedStations.count
    }
}
