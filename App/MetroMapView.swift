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
    private let geometry = MetroMapGeometry.bundled
    @StateObject private var catalogue: SegmentCatalogue
    @Binding var period: RidePeriod
    @Binding var line: String?
    @State private var visitedOnly = false
    @State private var transport = AtlasTransport.metro

    private func showsLine(_ id: String) -> Bool {
        transport.includes(id) || (transport.showsMetro && AtlasTransport.mode(for: id) == .metro)
    }

    private var regionalLines: [RegionalRail.Line] {
        RegionalRail.bundled.lines.filter { transport.includes($0.id) }
    }

    @State private var sheet: MapSheet?
    @State private var highlighted: SegmentKey?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshDate = Date.now

    private enum MapSheet: Identifiable {
        case settings, layers, details([SegmentKey])
        var id: Int {
            switch self { case .settings: 0; case .details: 1; case .layers: 2 }
        }
    }

    init(model: Recorder, line: Binding<String?>, period: Binding<RidePeriod>) {
        self.model = model
        _line = line
        _period = period
        _catalogue = StateObject(wrappedValue: SegmentCatalogue(network: model.network))
    }

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = max(tick.date, refreshDate)
            let counts = SegmentStatistics.counts(entries: model.entries, network: model.network, period: period, now: now)
            let directed = SegmentStatistics.directedCounts(entries: model.entries, network: model.network, period: period, now: now)
            let rides = model.entries.filter { entry in
                guard let index = entry.selectedIndex, entry.ride.candidates.indices.contains(index),
                      period.includes(entry.ride.end.date, now: now) else { return false }
                return entry.ride.candidates[index].lines.contains(where: showsLine)
            }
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
            .sheet(item: $sheet, onDismiss: { highlighted = nil }) { sheet in
                switch sheet {
                case .settings: NavigationStack { RecordingSettingsView(model: model) }
                case .layers:
                    NavigationStack {
                        Form {
                            transportPicker
                            Picker("地图样式", selection: $visitedOnly) {
                                Text("乘坐频率").tag(false)
                                Text("乘坐过的区间").tag(true)
                            }
                        }
                        .navigationTitle("地图图层")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { self.sheet = nil } } }
                    }
                    .presentationDetents([.medium, .large])
                case .details(let hits):
                    NavigationStack {
                        Group {
                            if hits.count == 1, let key = hits.first {
                                detail(key, counts: counts)
                            } else {
                                List(hits, id: \.self) { key in
                                    NavigationLink {
                                        detail(key, counts: counts)
                                            .onAppear { highlighted = key }
                                            .onDisappear { highlighted = nil }
                                    } label: {
                                        Text(segmentRow(key))
                                    }
                                }
                                .navigationTitle("选择区间")
                            }
                        }
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { self.sheet = nil } } }
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
        }
        .onChange(of: transport) { _, mode in
            if let line, !mode.includes(line), !(mode.showsMetro && geometry.lines.contains(line)) {
                self.line = nil
            }
        }
        .onChange(of: line) { _, selection in
            guard let selection else { return }
            let mode = AtlasTransport.mode(for: selection)
            if transport != .all && transport != mode { transport = mode }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refreshDate = .now } }
    }

    @ViewBuilder private func map(_ counts: [SegmentKey: Int], _ directed: [DirectedSegmentKey: Int]) -> some View {
        if (geometry.tracks.isEmpty || !transport.showsMetro) && regionalLines.isEmpty {
            ContentUnavailableView("缺少地铁底图", systemImage: "map", description: Text("可在区间列表查看次数。"))
        } else {
            MetroNetworkCanvas(transport: transport, regional: regionalLines, geometry: geometry, catalogue: catalogue,
                               totals: counts, directed: directed, line: line, selected: highlighted,
                               visitedOnly: visitedOnly) { hits in
                highlighted = hits.count == 1 ? hits.first : nil
                sheet = .details(hits)
            }
        }
    }

    private func header(counts: [SegmentKey: Int], rides: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack { wordmark.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 4); headerActions }
                VStack(alignment: .leading, spacing: 6) { wordmark; headerActions }
            }
            if typeSize.isAccessibilitySize {
                transportMenu
            } else {
                transportPicker.pickerStyle(.segmented)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) { summary(counts, rides); Spacer(); periodMenu }
                VStack(alignment: .leading) { summary(counts, rides); periodMenu }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var wordmark: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("PARIS MÉTRO / JOURNEY ATLAS")
                .font(.caption2.weight(.semibold)).tracking(1.7).foregroundStyle(AtlasStyle.muted)
            Text("metroscope\(Text(".").foregroundStyle(AtlasStyle.accent))")
                .font(.largeTitle.weight(.semibold)).tracking(-1.6)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var headerActions: some View {
        HStack(spacing: 8) {
            Button { sheet = .layers } label: {
                Label("地图图层", systemImage: "square.3.layers.3d")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            recordingButton
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 3)
        .atlasGlass()
    }

    private func summary(_ counts: [SegmentKey: Int], _ rides: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(rides, format: .number).font(.system(.largeTitle, design: .monospaced))
                Text("趟行程").font(.subheadline).foregroundStyle(AtlasStyle.muted)
            }
            Text("已点亮 \(Set(counts.keys.map(\.line).filter(showsLine)).count) / \((transport.showsMetro ? geometry.lines.count : 0) + regionalLines.count) 条线路")
                .font(.caption).foregroundStyle(AtlasStyle.muted)
        }
    }

    private var transportPicker: some View {
        Picker("交通方式", selection: $transport) {
            ForEach(AtlasTransport.allCases, id: \.self) { type in
                Text(type == .all ? "全部" : type.rawValue).tag(type)
            }
        }
    }

    private var transportMenu: some View {
        Menu {
            transportPicker
        } label: {
            Label(transport.rawValue, systemImage: "tram")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 44).atlasGlass()
        }
        .accessibilityLabel("交通方式：\(transport.rawValue)")
    }

    private var periodMenu: some View {
        Menu {
            Picker("时间范围", selection: $period) {
                Text(RidePeriod.week.mapTitle).tag(RidePeriod.week)
                Text(RidePeriod.month.mapTitle).tag(RidePeriod.month)
                Text(RidePeriod.all.mapTitle).tag(RidePeriod.all)
            }
        } label: {
            Label(period.mapTitle, systemImage: "calendar").font(.subheadline.weight(.semibold)).padding(.horizontal, 13).frame(minHeight: 44).atlasGlass()
        }
    }

    private var recordingButton: some View {
        Button {
            sheet = .settings
        } label: {
            Label(model.recording ? "已开启记录，打开记录设置" : "打开记录设置",
                  systemImage: model.recording ? "record.circle.fill" : (model.wantsRecording ? "exclamationmark.circle" : "record.circle"))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }

    private func detail(_ key: SegmentKey, counts: [SegmentKey: Int]) -> some View {
        SegmentDetailView(key: key, catalogue: catalogue, count: counts[key, default: 0], period: period)
    }

    private func segmentRow(_ key: SegmentKey) -> String {
        if AtlasTransport.mode(for: key.line) == .metro {
            return "\(key.line) 号线 · \(catalogue.title(key))"
        }
        return "\(key.line) · \(catalogue.title(key))"
    }

    private func footer(_ counts: [SegmentKey: Int], rides: [RideEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if transport.showsMetro && !model.hasFeed {
                Label("缺少 GTFS 数据", systemImage: "info.circle").font(.footnote)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { trackLegend; segmentLink(counts); Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 4) { trackLegend; segmentLink(counts) }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach((transport.showsMetro ? geometry.lines : []) + regionalLines.map(\.id), id: \.self) { id in
                        let rail = regionalLines.first { $0.id == id }
                        let color = rail?.color ?? geometry.colors[id] ?? AtlasStyle.accent
                        Button { line = line == id ? nil : id } label: {
                            VStack(spacing: 2) {
                                if let fleet = RegionalFleet.lines[id] {
                                    RegionalTrainPortrait(line: id, color: color, cab: fleet.cab).frame(height: 46)
                                } else {
                                    AtlasTrainPortrait(line: id, color: color).frame(height: 46)
                                }
                                Text(verbatim: id).font(.caption2.bold()).foregroundStyle(AtlasStyle.canvas)
                                    .padding(.horizontal, 6).padding(.vertical, 3).background(color, in: Capsule())
                            }
                            .frame(minWidth: 53, minHeight: 69)
                            .background(line == id ? AtlasStyle.accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(rail == nil ? "\(id) 号线" : id)
                        .accessibilityAddTraits(line == id ? .isSelected : [])
                    }
                }
            }
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollIndicators(.hidden)
            .padding(.vertical, 4)
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .atlasGlass(radius: 26)
            if let latest = rides.max(by: { $0.ride.end.date < $1.ride.end.date }),
               let selected = latest.selectedIndex, latest.ride.candidates.indices.contains(selected) {
                let route = latest.ride.candidates[selected]
                if let first = route.stops.first, let last = route.stops.last {
                    NavigationLink { RideDetailView(model: model, id: latest.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "ticket")
                            Text("\(catalogue.names[first] ?? first) → \(catalogue.names[last] ?? last)")
                                .font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .foregroundStyle(AtlasStyle.canvas)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Color(red: 0.94, green: 0.91, blue: 0.86), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("最近行程，\(catalogue.names[first] ?? first)到\(catalogue.names[last] ?? last)")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private var trackLegend: some View {
        Button { sheet = .layers } label: {
            Group {
                if visitedOnly { Text("乘坐过的区间").font(.caption) }
                else { HStack(spacing: 8) { legendItems } }
            }
            .padding(.horizontal, 12).frame(minHeight: 44).atlasGlass()
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开地图图层设置")
    }

    private func segmentLink(_ counts: [SegmentKey: Int]) -> some View {
        NavigationLink {
            SegmentListView(catalogue: catalogue,
                            lines: transport.showsMetro ? catalogue.lines.filter { geometry.lines.contains($0) && (line == nil || $0 == line) } : [],
                            counts: counts, period: period, highlighted: $highlighted,
                            regional: regionalLines.filter { line == nil || $0.id == line })
        } label: {
            Label("区间列表", systemImage: "list.bullet").font(.caption)
                .padding(.horizontal, 12).frame(minHeight: 44).atlasGlass()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var legendItems: some View {
        legend("0 次", count: 0)
        legend("1 次", count: 1)
        legend("2–4 次", count: 2)
        legend("5+ 次", count: 5)
    }

    private func legend(_ title: String, count: Int) -> some View {
        HStack(spacing: 4) {
            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height/2))
                path.addLine(to: CGPoint(x: size.width, y: size.height/2))
                context.stroke(path, with: .color(count == 0 ? .secondary : .teal),
                               style: StrokeStyle(lineWidth: count >= 5 ? 5 : 2, dash: count == 1 ? [3, 2] : []))
                if count >= 5 { context.stroke(path, with: .color(.white), lineWidth: 1) }
            }
            .frame(width: 17, height: 10).accessibilityHidden(true)
            Text(verbatim: title).font(.caption)
        }
    }
}
