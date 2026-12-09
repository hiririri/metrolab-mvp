import SwiftUI

struct FleetView: View {
    @ObservedObject var model: Recorder
    @Binding var period: RidePeriod
    let openLine: (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    private let geometry = MetroMapGeometry.bundled
    private let regional = RegionalRail.bundled.lines

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let summary = AtlasJourneySummary(entries: model.entries, period: period, now: tick.date)
            let metro = Set(model.network.edges.map(\.line)).union(geometry.lines).subtracting(regional.map(\.id))
            let metroLines = metro.sorted(by: MetroMapGeometry.lineOrder).map {
                FleetLine(id: $0, color: geometry.colors[$0] ?? AtlasStyle.accent)
            }
            let total = metro.count + regional.count
            let visited = metro.union(regional.map(\.id)).intersection(summary.rideCountsByLine.keys).count
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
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
                    Text("线路点亮记录 · \(period.mapTitle)")
                        .font(.subheadline)
                        .foregroundStyle(AtlasStyle.muted)
                    if total == 0 {
                        ContentUnavailableView("暂无线路数据", systemImage: "tram")
                    } else {
                        fleetSection(.metro, lines: metroLines, counts: summary.rideCountsByLine)
                        ForEach([AtlasTransport.rer, .tram], id: \.self) { transport in
                            fleetSection(transport, lines: regional.filter { transport.includes($0.id) }.map {
                                FleetLine(id: $0.id, color: $0.color)
                            }, counts: summary.rideCountsByLine)
                        }
                        Text("各线路展示代表车型，列车外观为示意。")
                            .font(.footnote)
                            .foregroundStyle(AtlasStyle.muted)
                    }
                }
                .atlasCollectionContent()
            }
        }
        .atlasCollectionScreen()
    }

    @ViewBuilder
    private func fleetSection(_ transport: AtlasTransport, lines: [FleetLine], counts: [String: Int]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(transport.rawValue)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 155 : 90),
                                             spacing: 8)], spacing: 8) {
                    ForEach(lines) { line in
                        Button {
                            openLine(line.id)
                        } label: {
                            FleetLineTile(line: line, count: counts[line.id, default: 0], transport: transport)
                        }
                        .buttonStyle(.plain)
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
    let count: Int?
    let transport: AtlasTransport

    var body: some View {
        let regionalFleet = RegionalFleet.lines[line.id]
        let modelName = regionalFleet?.model ?? AtlasStyle.models[line.id]
        VStack(spacing: 7) {
            Group {
                if let regionalFleet {
                    RegionalTrainPortrait(line: line.id, color: line.color, cab: regionalFleet.cab)
                } else {
                    AtlasTrainPortrait(line: line.id, color: line.color)
                }
            }
            .frame(width: 68, height: 78)
            .opacity(count == 0 ? 0.32 : 1)
            HStack(spacing: 6) {
                CollectionLineBadge(line: line.id, color: line.color)
                if let count {
                    Text(count, format: .number)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(count == 0 ? AtlasStyle.muted : .white)
                }
            }
            if let modelName {
                Text(modelName)
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.13)).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(transport == .metro ? Text("\(line.id) 号线") : Text(line.id))
        .accessibilityValue(accessibilityValue(model: modelName))
        .accessibilityHint("在地图中查看此线路")
    }
    private func accessibilityValue(model: String?) -> Text {
        if let model, let count { return Text("\(count) 次乘坐，代表车型 \(model)") }
        if let model { return Text("代表车型 \(model)") }
        if let count { return Text("\(count) 次乘坐") }
        return Text("")
    }

}

struct AtlasInsightsView: View {
    @ObservedObject var model: Recorder
    @Binding var period: RidePeriod
    let openLine: (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var rideCountSize = 76.0
    private let geometry = MetroMapGeometry.bundled

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let summary = AtlasJourneySummary(entries: model.entries, period: period, now: tick.date)
            let lines = Set(model.network.edges.map(\.line)).union(geometry.lines)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("出行节奏")
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if typeSize.isAccessibilitySize {
                        Menu {
                            periodPicker
                        } label: {
                            Label(period.mapTitle, systemImage: "calendar").frame(minHeight: 44)
                        }
                    } else {
                        periodPicker.pickerStyle(.segmented).frame(minHeight: 44)
                    }
                    totals(summary, lineCount: lines.count)
                    Divider()
                    VStack(alignment: .leading, spacing: 9) {
                        Text("乘车时段").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        Text("按巴黎当地时间统计每次行程的出发时段。")
                            .font(.subheadline)
                            .foregroundStyle(AtlasStyle.muted)
                        RideHoursChart(counts: summary.hourlyCounts)
                            .id(period)
                            .padding(.top, 5)
                    }
                    Divider()
                    favouriteLines(summary)
                }
                .atlasCollectionContent()
            }
        }
        .atlasCollectionScreen()
    }

    private var periodPicker: some View {
        Picker("时间范围", selection: $period) {
            Text("7 天").tag(RidePeriod.week)
            Text("30 天").tag(RidePeriod.month)
            Text("全部").tag(RidePeriod.all)
        }
    }

    private func totals(_ summary: AtlasJourneySummary, lineCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("已确认行程")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AtlasStyle.muted)
                Text(summary.rideCount, format: .number)
                    .font(.system(size: rideCountSize, weight: .light).monospacedDigit())
                    .foregroundStyle(AtlasStyle.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
            }
            .accessibilityElement(children: .combine)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    durationMetric(summary.duration).fixedSize()
                    Spacer(minLength: 0)
                    lineMetric(summary.rideCountsByLine.count, lineCount: lineCount).fixedSize()
                }
                VStack(alignment: .leading, spacing: 12) {
                    durationMetric(summary.duration)
                    lineMetric(summary.rideCountsByLine.count, lineCount: lineCount)
                }
            }
        }
    }

    private func durationMetric(_ duration: TimeInterval) -> some View {
        metric("乘车时长",
               value: Text(duration / 3600, format: .number.precision(.fractionLength(1))),
               unit: Text(" 小时"))
    }

    private func lineMetric(_ visited: Int, lineCount: Int) -> some View {
        metric("乘坐线路", value: Text(visited, format: .number), unit: Text(" / \(lineCount)"))
    }

    private func metric(_ label: LocalizedStringKey, value: Text, unit: Text) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                value.font(.title.weight(.medium).monospacedDigit())
                unit.font(.subheadline).foregroundStyle(AtlasStyle.muted)
            }
            Text(label).font(.subheadline).foregroundStyle(AtlasStyle.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func favouriteLines(_ summary: AtlasJourneySummary) -> some View {
        let ranked = summary.rideCountsByLine.keys.sorted { lhs, rhs in
            let left = summary.rideCountsByLine[lhs, default: 0]
            let right = summary.rideCountsByLine[rhs, default: 0]
            return left == right ? MetroMapGeometry.lineOrder(lhs, rhs) : left > right
        }
        return VStack(alignment: .leading, spacing: 9) {
            Text("常乘线路").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if ranked.isEmpty {
                Text("此时间段暂无已确认行程。")
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
            }
            ForEach(ranked, id: \.self) { line in
                let color = geometry.colors[line] ?? AtlasStyle.accent
                let count = summary.rideCountsByLine[line, default: 0]
                Button {
                    openLine(line)
                } label: {
                    HStack(spacing: 10) {
                        AtlasTrainPortrait(line: line, color: color).frame(width: 37, height: 42)
                        CollectionLineBadge(line: line, color: color).accessibilityHidden(true)
                        Text("\(line) 号线").font(.body.weight(.medium))
                        Spacer(minLength: 4)
                        Text("\(count) 次").monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .foregroundStyle(AtlasStyle.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("在地图中查看此线路")
                }
                .buttonStyle(.plain)
                Divider()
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
        VStack(alignment: .leading, spacing: 9) {
            VStack(spacing: 5) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: 32, height: 1)
                    ForEach(days, id: \.self) { day in
                        Text(day).frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(0..<24) { hour in
                            Color.clear
                                .overlay(alignment: .leading) {
                                    if hour.isMultiple(of: 4) {
                                        Text(hour, format: .number.precision(.integerLength(2)))
                                    }
                                }
                        }
                    }
                    .frame(width: 32)
                    GeometryReader { proxy in
                        Canvas { context, size in
                            drawCells(in: context, size: size)
                        }
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { tap in
                            select(tap.location, in: proxy.size)
                        })
                    }
                }
                .frame(height: 360)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(AtlasStyle.muted)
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
            if let selected {
                detail(selected).accessibilityHidden(true)
            } else if active.isEmpty {
                Text("此时间段暂无乘车记录。").accessibilityHidden(true)
            } else {
                Text("点按时段查看乘车次数。").accessibilityHidden(true)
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
            let rect = CGRect(x: Double(slot % 7) * width, y: Double(slot / 7) * height,
                              width: width, height: height).insetBy(dx: 2, dy: 2)
            let shape = Path(roundedRect: rect, cornerRadius: 3)
            let color = counts[slot] == 0 ? Color.white.opacity(0.08) :
                AtlasStyle.accent.opacity(0.28 + 0.72 * Double(counts[slot]) / maximum)
            context.fill(shape, with: .color(color))
            if selected == slot {
                context.stroke(shape, with: .color(.white), lineWidth: 1.5)
            }
        }
    }

    private func select(_ point: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let day = min(6, max(0, Int(point.x / size.width * 7)))
        let hour = min(23, max(0, Int(point.y / size.height * 24)))
        selected = hour * 7 + day
    }

    private func detail(_ slot: Int) -> Text {
        let hour = (slot / 7).formatted(.number.precision(.integerLength(2)))
        return Text("星期\(days[slot % 7]) \(hour):00 · \(counts[slot]) 次")
    }
}

private struct CollectionLineBadge: View {
    let line: String
    let color: Color

    @Environment(\.self) private var environment

    var body: some View {
        let resolved = color.resolve(in: environment)
        let luminance = 0.2126 * resolved.linearRed + 0.7152 * resolved.linearGreen + 0.0722 * resolved.linearBlue
        Text(line)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .frame(minWidth: 25, minHeight: 25)
            .background(color, in: Capsule())
            .foregroundStyle(luminance > 0.179 ? Color.black : Color.white)
    }
}

private extension View {
    func atlasCollectionContent() -> some View {
        padding(.horizontal, 23)
            .padding(.top, 20)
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
    private(set) var duration: TimeInterval = 0
    private(set) var hourlyCounts = [Int](repeating: 0, count: 24 * 7)

    init(entries: [RideEntry], period: RidePeriod, now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        var seen = Set<UUID>()
        for entry in entries.reversed() where seen.insert(entry.id).inserted {
            let ride = entry.ride
            guard period.includes(ride.end.date, now: now),
                  let index = entry.selectedIndex, ride.candidates.indices.contains(index),
                  entry.userConfirmed || (ride.confirmed && index == 0) else { continue }
            let candidate = ride.candidates[index]
            guard !candidate.lines.isEmpty, candidate.stops.count == candidate.lines.count + 1 else { continue }

            rideCount += 1
            duration += max(0, ride.end.date.timeIntervalSince(ride.start.date))
            for line in Set(candidate.lines) {
                rideCountsByLine[line, default: 0] += 1
            }
            let hour = calendar.component(.hour, from: ride.start.date)
            let day = (calendar.component(.weekday, from: ride.start.date) + 5) % 7
            hourlyCounts[hour * 7 + day] += 1
        }
    }
}
