import SwiftUI

struct LineDetailView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter
    let lineID: String

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = tick.date
            let counts = SegmentStatistics.counts(entries: model.entries, network: model.network, period: router.period, now: now)
            let lineSegments = catalogue.segments(for: lineID)
            let litSegments = lineSegments.filter { counts[$0, default: 0] > 0 }
            let rides = matchingRides(now: now)
            let totalDuration = rides.reduce(0.0) { $0 + max(0, $1.ride.end.date.timeIntervalSince($1.ride.start.date)) }
            let visitedStations = visitedStationCount(from: rides)
            let color = AtlasStyle.color(for: lineID)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroCard(color: color)
                    actionBar(color: color)
                    coverageCard(
                        color: color,
                        lit: litSegments.count,
                        total: lineSegments.count,
                        rideCount: rides.count,
                        duration: totalDuration,
                        stations: visitedStations
                    )
                    segmentsPreview(lineSegments: lineSegments, counts: counts, color: color)
                    recentRidesSection(rides)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(AtlasStyle.background.ignoresSafeArea())
            .navigationTitle(AtlasStyle.displayName(for: lineID))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("时间范围", selection: $router.period) {
                            Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                            Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                            Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
                        }
                    } label: {
                        Label(router.period.mapTitle, systemImage: "calendar")
                    }
                }
            }
        }
    }

    private func heroCard(color: Color) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.12))
                    .overlay(Circle().strokeBorder(color.opacity(0.32), lineWidth: 1))
                    .frame(width: 90, height: 90)
                AtlasTrainIcon(line: lineID, color: color)
                    .frame(width: 78, height: 88)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(AtlasStyle.modeTitle(for: lineID))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AtlasStyle.muted)
                HStack(spacing: 8) {
                    AtlasLineBadge(line: lineID, color: color)
                    Text(AtlasStyle.displayName(for: lineID))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                if let modelName = AtlasStyle.modelName(for: lineID) {
                    Label("代表车型：\(modelName)", systemImage: "tram")
                        .font(.subheadline)
                        .foregroundStyle(AtlasStyle.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .atlasGlass(radius: 24)
    }

    private func actionBar(color: Color) -> some View {
        HStack(spacing: 10) {
            Button {
                router.openLineOnMap(lineID)
            } label: {
                Label("在地图中聚焦", systemImage: "map")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(AtlasStyle.canvas)
                    .background(AtlasStyle.accent, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)

            Button {
                router.presentManualEntry(line: lineID)
            } label: {
                Label("补记行程", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(.white)
                    .atlasCard(radius: 15)
            }
            .buttonStyle(.plain)
        }
    }

    private func coverageCard(
        color: Color,
        lit: Int,
        total: Int,
        rideCount: Int,
        duration: TimeInterval,
        stations: Int
    ) -> some View {
        let ratio = total > 0 ? Double(lit) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("线路探索进度")
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(AtlasStyle.muted)
                Spacer()
                Text(router.period.mapTitle)
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
            }

            HStack(alignment: .firstTextBaseline) {
                Text("\(lit) / \(total)")
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                Text("个区间已点亮")
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
                Spacer()
                Text(ratio, format: .percent.precision(.fractionLength(0)))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(color)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(color)
                        .frame(width: ratio > 0 ? max(8, proxy.size.width * CGFloat(ratio)) : 0)
                }
            }
            .frame(height: 8)

            Divider().overlay(AtlasStyle.border)

            HStack(spacing: 12) {
                statCell(value: "\(rideCount)", label: "乘坐次数")
                statCell(value: rideCount > 0 ? AtlasTime.durationText(duration) : "0 分钟", label: "累计时长")
                statCell(value: "\(stations)", label: "到访站点")
            }
        }
        .padding(18)
        .atlasCard(radius: 20)
    }

    private func statCell(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption)
                .foregroundStyle(AtlasStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func segmentsPreview(lineSegments: [SegmentKey], counts: [SegmentKey: Int], color: Color) -> some View {
        let ranked = lineSegments.sorted { lhs, rhs in
            let left = counts[lhs, default: 0]
            let right = counts[rhs, default: 0]
            if left != right { return left > right }
            return catalogue.title(lhs) < catalogue.title(rhs)
        }
        let preview = Array(ranked.prefix(5))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("区间统计")
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(AtlasStyle.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !lineSegments.isEmpty {
                    NavigationLink(value: AtlasDestination.segmentList(transport: AtlasTransport.mode(for: lineID), line: lineID)) {
                        Text("全部 \(lineSegments.count) 个 ›")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AtlasStyle.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            if preview.isEmpty {
                Text("暂无此线路的区间数据。")
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .atlasCard(radius: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(preview, id: \.self) { key in
                        let count = counts[key, default: 0]
                        NavigationLink(value: AtlasDestination.segmentDetail(key)) {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(count > 0 ? color : Color.white.opacity(0.18))
                                    .frame(width: 8, height: 8)
                                Text(catalogue.title(key))
                                    .font(.subheadline.weight(count > 0 ? .medium : .regular))
                                    .foregroundStyle(count > 0 ? .white : AtlasStyle.muted)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(count) 次")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(count > 0 ? AtlasStyle.accent : AtlasStyle.muted)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AtlasStyle.muted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if key != preview.last {
                            Divider().overlay(AtlasStyle.border)
                        }
                    }
                }
                .atlasCard(radius: 18)
            }
        }
    }

    private func recentRidesSection(_ rides: [RideEntry]) -> some View {
        let displayed = Array(rides.prefix(6))
        return VStack(alignment: .leading, spacing: 10) {
            Text("近期行程")
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .tracking(1)
                .foregroundStyle(AtlasStyle.muted)
                .accessibilityAddTraits(.isHeader)

            if displayed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("此时间段暂无乘坐记录")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                    Text("可切换时间范围，或点击上方「补记行程」添加记录。")
                        .font(.caption)
                        .foregroundStyle(AtlasStyle.muted)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .atlasCard(radius: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(displayed) { entry in
                        let candidate = entry.selectedIndex.flatMap {
                            entry.ride.candidates.indices.contains($0) ? entry.ride.candidates[$0] : nil
                        } ?? entry.ride.candidates.first
                        NavigationLink(value: AtlasDestination.ride(entry.id)) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(candidate.map(catalogue.endpoints) ?? "未知站点")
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
                        .buttonStyle(.plain)
                        if entry.id != displayed.last?.id {
                            Divider().overlay(AtlasStyle.border)
                        }
                    }
                }
                .atlasCard(radius: 18)
            }
        }
    }

    private func matchingRides(now: Date) -> [RideEntry] {
        var seen = Set<UUID>()
        var result = [RideEntry]()
        for entry in model.entries.reversed() where seen.insert(entry.id).inserted {
            guard router.period.includes(entry.ride.end.date, now: now),
                  let index = entry.selectedIndex,
                  entry.ride.candidates.indices.contains(index),
                  entry.userConfirmed || (entry.ride.confirmed && index == 0) else { continue }
            if entry.ride.candidates[index].lines.contains(lineID) {
                result.append(entry)
            }
        }
        return result.sorted { $0.ride.end.date > $1.ride.end.date }
    }

    private func visitedStationCount(from rides: [RideEntry]) -> Int {
        var stationIDs = Set<String>()
        for entry in rides {
            guard let idx = entry.selectedIndex, entry.ride.candidates.indices.contains(idx) else { continue }
            let candidate = entry.ride.candidates[idx]
            guard candidate.stops.count == candidate.lines.count + 1 else { continue }
            for (i, line) in candidate.lines.enumerated() where line == lineID {
                stationIDs.insert(candidate.stops[i])
                stationIDs.insert(candidate.stops[i + 1])
            }
        }
        return stationIDs.count
    }
}
