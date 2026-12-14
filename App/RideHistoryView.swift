import SwiftUI

private extension RideEntry {
    var statusLabel: String {
        if selectedIndex == nil { return "待确认" }
        return userConfirmed ? "已确认" : "已自动记入"
    }

    var displayedRoute: Candidate? {
        selectedIndex.flatMap { ride.candidates.indices.contains($0) ? ride.candidates[$0] : nil }
            ?? ride.candidates.first
    }

    var primaryMode: AtlasTransport {
        guard let line = displayedRoute?.lines.first else { return .metro }
        return AtlasTransport.mode(for: line)
    }
}

struct RideHistoryView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter

    private enum JournalFilter: String, CaseIterable {
        case all = "全部"
        case pending = "待确认"
        case metro = "地铁"
        case rer = "RER"
        case tram = "Tramway"
    }

    @State private var filter: JournalFilter = .all
    @State private var searchQuery = ""
    @State private var confirmFeedback = 0
    @State private var pendingDeletion: RideEntry?
    @State private var saveFailed = false

    var body: some View {
        let sorted = model.entries.sorted { $0.ride.end.date > $1.ride.end.date }
        let filtered = applyFilters(to: sorted)
        let pending = filtered.filter { $0.selectedIndex == nil }
        let confirmed = filtered.filter { $0.selectedIndex != nil }
        let groups = Dictionary(grouping: confirmed) {
            AtlasTime.parisCalendar.startOfDay(for: $0.ride.end.date)
        }
        let totalPendingCount = sorted.filter { $0.selectedIndex == nil }.count

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !sorted.isEmpty {
                    filterBar(pendingCount: totalPendingCount)
                        .padding(.top, 6)
                        .padding(.bottom, 8)
                }

                if !pending.isEmpty {
                    Section {
                        ForEach(pending) { entry in
                            row(entry)
                        }
                    } header: {
                        sectionHeading("待确认 · \(pending.count)", color: AtlasStyle.accent)
                    }
                }

                ForEach(groups.keys.sorted(by: >), id: \.self) { date in
                    Section {
                        ForEach(groups[date] ?? []) { entry in
                            row(entry)
                        }
                    } header: {
                        sectionHeading(AtlasTime.dayHeading(for: date))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { AtlasStyle.background.ignoresSafeArea() }
        .navigationTitle("行程")
        .searchable(text: $searchQuery, prompt: "搜索站名或线路")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("补记行程", systemImage: "plus") {
                    router.presentManualEntry()
                }
            }
        }
        .sensoryFeedback(.success, trigger: confirmFeedback)
        .onAppear {
            applyRouterPendingIntent()
        }
        .onChange(of: router.journalFilterPending) { _, _ in
            applyRouterPendingIntent()
        }
        .confirmationDialog(
            "删除这条行程？",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除行程", role: .destructive) {
                if let target = pendingDeletion {
                    if !model.delete(target.id) {
                        saveFailed = true
                    }
                    pendingDeletion = nil
                }
            }
        } message: {
            Text("对应区间的乘坐次数也会同步更新。")
        }
        .alert("未能保存更改", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.storageError ?? "请稍后再试。")
        }
        .overlay {
            if sorted.isEmpty {
                ContentUnavailableView {
                    Label("还没有行程", systemImage: "tram")
                        .symbolVariant(.none)
                        .foregroundStyle(AtlasStyle.accent)
                } description: {
                    Text(model.recording ? "已开启记录，识别到的行程会显示在这里。" : "开启自动记录，或手动补记一段巴黎轨道交通行程。")
                } actions: {
                    HStack(spacing: 10) {
                        if !model.recording {
                            Button("开启记录") {
                                router.presentSettings()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AtlasStyle.accent)
                            .foregroundStyle(AtlasStyle.canvas)
                        }
                        Button("手动补记") {
                            router.presentManualEntry()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else if filtered.isEmpty {
                if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView {
                        Label("此筛选下暂无行程", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("切换筛选条件可查看其他行程。")
                    } actions: {
                        Button("查看全部行程") {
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

    private func applyRouterPendingIntent() {
        if router.journalFilterPending {
            filter = .pending
            router.journalFilterPending = false
        }
    }

    private func applyFilters(to entries: [RideEntry]) -> [RideEntry] {
        let needle = searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        return entries.filter { entry in
            switch filter {
            case .all: break
            case .pending: guard entry.selectedIndex == nil else { return false }
            case .metro: guard entry.displayedRoute?.lines.contains(where: { AtlasTransport.mode(for: $0) == .metro }) == true else { return false }
            case .rer: guard entry.displayedRoute?.lines.contains(where: { AtlasTransport.mode(for: $0) == .rer }) == true else { return false }
            case .tram: guard entry.displayedRoute?.lines.contains(where: { AtlasTransport.mode(for: $0) == .tram }) == true else { return false }
            }
            guard !needle.isEmpty else { return true }
            let route = entry.displayedRoute
            let searchableParts = (route?.stops.map(catalogue.stationName) ?? [])
                + (route?.lines.map(AtlasStyle.displayName(for:)) ?? [])
                + (route?.lines ?? [])
            return searchableParts.contains {
                $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(needle)
            }
        }
    }

    private func filterBar(pendingCount: Int) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(JournalFilter.allCases, id: \.self) { option in
                    let selected = filter == option
                    let label = option == .pending && pendingCount > 0 ? "待确认 (\(pendingCount))" : option.rawValue
                    Button {
                        filter = option
                    } label: {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 13)
                            .frame(minHeight: 34)
                            .foregroundStyle(selected ? AtlasStyle.canvas : (option == .pending && pendingCount > 0 ? AtlasStyle.accent : .white))
                            .background(selected ? AtlasStyle.accent : AtlasStyle.surface.opacity(0.86), in: Capsule())
                            .overlay {
                                if !selected {
                                    Capsule().strokeBorder(
                                        option == .pending && pendingCount > 0 ? AtlasStyle.accent.opacity(0.45) : AtlasStyle.border,
                                        lineWidth: 1
                                    )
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

    private func sectionHeading(_ title: String, color: Color = AtlasStyle.muted) -> some View {
        Text(title)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 20)
            .padding(.bottom, 8)
    }

    private func row(_ entry: RideEntry) -> some View {
        let route = entry.displayedRoute
        let distinctLines = orderedDistinctLines(for: route)
        let isPending = entry.selectedIndex == nil
        let duration = max(0, entry.ride.end.date.timeIntervalSince(entry.ride.start.date))
        let startTime = entry.ride.start.date.formatted(Date.FormatStyle().hour().minute().paris)
        let endTime = entry.ride.end.date.formatted(Date.FormatStyle().hour().minute().paris)

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                NavigationLink(value: AtlasDestination.ride(entry.id)) {
                    HStack(alignment: .center, spacing: 12) {
                        lineLeadingBadge(distinctLines)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(route.map(catalogue.endpoints) ?? "未识别出路线")
                                .font(.system(.headline, design: .serif))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)

                            if let route {
                                Text(catalogue.itinerary(route))
                                    .font(.subheadline)
                                    .foregroundStyle(AtlasStyle.muted)
                                    .lineLimit(1)
                            }

                            HStack(spacing: 6) {
                                Text("\(startTime)–\(endTime)")
                                    .font(.system(.footnote, design: .monospaced))
                                    .foregroundStyle(AtlasStyle.muted)
                                Text("·")
                                    .foregroundStyle(AtlasStyle.muted)
                                Text(AtlasTime.durationText(duration))
                                    .font(.footnote)
                                    .foregroundStyle(AtlasStyle.muted)
                                if let stopCount = route?.stops.count, stopCount >= 2 {
                                    Text("· \(stopCount) 站")
                                        .font(.footnote)
                                        .foregroundStyle(AtlasStyle.muted)
                                }
                            }

                            HStack(spacing: 6) {
                                Text(entry.statusLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(isPending ? AtlasStyle.canvas : AtlasStyle.muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        isPending ? AtlasStyle.accent : Color.white.opacity(0.08),
                                        in: Capsule()
                                    )
                                if isPending && entry.ride.candidates.count > 1 {
                                    Text("\(entry.ride.candidates.count) 条候选路线")
                                        .font(.caption2)
                                        .foregroundStyle(AtlasStyle.accent)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if !(isPending && entry.ride.candidates.count == 1) {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(AtlasStyle.muted)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isPending && entry.ride.candidates.count == 1 {
                    Button("确认") {
                        if model.confirmDefault(entry.id) {
                            confirmFeedback += 1
                        } else {
                            saveFailed = true
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AtlasStyle.canvas)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(AtlasStyle.accent, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityLabel("快速确认此行程")
                }
            }
            .padding(.vertical, 14)
            .frame(minHeight: 56)
            .contextMenu {
                if isPending && !entry.ride.candidates.isEmpty {
                    Button("快速确认首选路线", systemImage: "checkmark.circle") {
                        if model.confirmDefault(entry.id) {
                            confirmFeedback += 1
                        } else {
                            saveFailed = true
                        }
                    }
                }
                if let primaryLine = distinctLines.first {
                    Button("在地图中查看 \(AtlasStyle.displayName(for: primaryLine))", systemImage: "map") {
                        router.openLineOnMap(primaryLine)
                    }
                }
                Button("删除行程", systemImage: "trash", role: .destructive) {
                    pendingDeletion = entry
                }
            }

            Rectangle()
                .fill(AtlasStyle.muted.opacity(0.2))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func lineLeadingBadge(_ lines: [String]) -> some View {
        if lines.isEmpty {
            Image(systemName: "tram")
                .foregroundStyle(AtlasStyle.muted)
                .frame(width: 32, height: 32)
        } else if lines.count == 1, let first = lines.first {
            AtlasLineBadge(line: first, style: .outlined)
        } else {
            VStack(spacing: 3) {
                AtlasLineBadge(line: lines[0], style: .outlined)
                AtlasLineBadge(line: lines[1], style: .outlined)
            }
        }
    }

    private func orderedDistinctLines(for candidate: Candidate?) -> [String] {
        guard let candidate else { return [] }
        var seen = Set<String>()
        return candidate.lines.filter { seen.insert($0).inserted }
    }
}

struct RideDetailView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter
    let id: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var choice: Int?
    @State private var deleting = false
    @State private var saveFailed = false
    @State private var confirmTrigger = 0

    var body: some View {
        ScrollView {
            if let entry = model.entries.first(where: { $0.id == id }) {
                let previewRoute = selectedCandidate(for: entry)
                let primaryLine = previewRoute?.lines.first
                let duration = max(0, entry.ride.end.date.timeIntervalSince(entry.ride.start.date))
                let startText = entry.ride.start.date.formatted(Date.FormatStyle().hour().minute().paris)
                let endText = entry.ride.end.date.formatted(Date.FormatStyle().month(.defaultDigits).day(.defaultDigits).hour().minute().paris)
                let metadata = previewRoute.map { "\(AtlasTime.durationText(duration)) · \($0.stops.count) 站" } ?? AtlasTime.durationText(duration)

                VStack(alignment: .leading, spacing: 20) {
                    RideTicketView(
                        status: entry.statusLabel,
                        date: "\(endText)（\(startText) 出发）",
                        route: previewRoute.map(catalogue.endpoints) ?? "未识别出路线",
                        itinerary: previewRoute.map(catalogue.itinerary),
                        mode: primaryLine.map(AtlasTransport.mode(for:)) ?? .metro,
                        accentColor: primaryLine.map(AtlasStyle.color(for:)),
                        metadata: metadata
                    )

                    if let previewRoute, !previewRoute.stops.isEmpty {
                        stopTimelineCard(previewRoute)
                    }

                    if let primaryLine {
                        HStack(spacing: 10) {
                            Button {
                                router.openLineOnMap(primaryLine)
                            } label: {
                                Label("在地图查看 \(AtlasStyle.displayName(for: primaryLine))", systemImage: "map")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(.white)
                                    .atlasCard(radius: 14)
                            }
                            .buttonStyle(.plain)

                            NavigationLink(value: AtlasDestination.lineDetail(primaryLine)) {
                                Label("线路详情", systemImage: "tram")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .foregroundStyle(AtlasStyle.accent)
                                    .atlasCard(radius: 14)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    candidatesSection(entry)

                    VStack(spacing: 10) {
                        if !entry.ride.candidates.isEmpty {
                            Button(action: confirmRoute) {
                                Text(entry.selectedIndex == nil ? "确认此路线" : "更新所选路线")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(AtlasStyle.accent)
                            .foregroundStyle(AtlasStyle.canvas)
                            .disabled(choice == nil || choice == entry.selectedIndex)
                        }

                        Button(role: .destructive) {
                            deleting = true
                        } label: {
                            Text("删除行程")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .confirmationDialog("删除这条行程？", isPresented: $deleting, titleVisibility: .visible) {
                            Button("删除行程", role: .destructive) {
                                if model.delete(id) { dismiss() }
                                else { saveFailed = true }
                            }
                        } message: {
                            Text("对应区间的乘坐次数也会同步更新。")
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("行程不存在或已删除", systemImage: "tram")
                    .padding(.top, 60)
            }
        }
        .background { AtlasStyle.background.ignoresSafeArea() }
        .onAppear {
            if let entry = model.entries.first(where: { $0.id == id }) {
                if let existing = entry.selectedIndex {
                    choice = existing
                } else if !entry.ride.candidates.isEmpty {
                    choice = 0
                }
            }
        }
        .sensoryFeedback(.success, trigger: confirmTrigger)
        .navigationTitle("行程详情")
        .navigationBarTitleDisplayMode(.inline)
        .alert("未能保存更改", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.storageError ?? "请稍后再试。")
        }
    }

    private func selectedCandidate(for entry: RideEntry) -> Candidate? {
        if let choice, entry.ride.candidates.indices.contains(choice) {
            return entry.ride.candidates[choice]
        }
        return entry.displayedRoute
    }

    private func stopTimelineCard(_ candidate: Candidate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("停靠站点")
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(AtlasStyle.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("共 \(candidate.stops.count) 站")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AtlasStyle.muted)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(candidate.stops.indices, id: \.self) { index in
                    let stopID = candidate.stops[index]
                    let isFirst = index == 0
                    let isLast = index == candidate.stops.count - 1
                    let incomingLine = index > 0 && candidate.lines.indices.contains(index - 1) ? candidate.lines[index - 1] : nil
                    let outgoingLine = candidate.lines.indices.contains(index) ? candidate.lines[index] : nil
                    let isTransfer = incomingLine != nil && outgoingLine != nil && incomingLine != outgoingLine
                    let dotColor = AtlasStyle.color(for: outgoingLine ?? incomingLine ?? "")

                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(incomingLine.map(AtlasStyle.color(for:)) ?? .clear)
                                .frame(width: 3, height: 10)
                            Circle()
                                .fill(isFirst || isLast || isTransfer ? dotColor : AtlasStyle.canvas)
                                .frame(width: isFirst || isLast || isTransfer ? 12 : 8, height: isFirst || isLast || isTransfer ? 12 : 8)
                                .overlay {
                                    Circle().strokeBorder(
                                        isFirst || isLast || isTransfer ? Color.white : dotColor,
                                        lineWidth: isFirst || isLast || isTransfer ? 2 : 2
                                    )
                                }
                            Rectangle()
                                .fill(outgoingLine.map(AtlasStyle.color(for:)) ?? .clear)
                                .frame(width: 3, height: isLast ? 4 : (isTransfer ? 26 : 16))
                        }
                        .frame(width: 14)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(catalogue.stationName(stopID))
                                    .font(isFirst || isLast || isTransfer ? .subheadline.weight(.semibold) : .footnote)
                                    .foregroundStyle(isFirst || isLast || isTransfer ? .white : AtlasStyle.muted)
                                if isFirst {
                                    Text("上车")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AtlasStyle.accent)
                                } else if isLast {
                                    Text("下车")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AtlasStyle.accent)
                                }
                            }
                            if isTransfer, let nextLine = outgoingLine {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.triangle.swap")
                                        .font(.caption2)
                                    Text("换乘 \(AtlasStyle.displayName(for: nextLine))")
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(AtlasStyle.color(for: nextLine))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AtlasStyle.color(for: nextLine).opacity(0.14), in: Capsule())
                            }
                        }
                        .padding(.top, 2)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(16)
        .atlasCard(radius: 20)
    }

    private func candidatesSection(_ entry: RideEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(entry.ride.candidates.count > 1 ? "候选路线（点按切换预览）" : "识别路线")
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .tracking(1)
                .foregroundStyle(AtlasStyle.muted)
                .accessibilityAddTraits(.isHeader)

            if entry.ride.candidates.isEmpty {
                Text("未识别出路线，你可以删除此记录或手动补记。")
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .atlasCard(radius: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(entry.ride.candidates.indices, id: \.self) { index in
                        let candidate = entry.ride.candidates[index]
                        let isSelected = choice == index
                        HStack(spacing: 12) {
                            Button {
                                choice = index
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(catalogue.endpoints(candidate))
                                        .font(.system(.headline, design: .serif))
                                        .foregroundStyle(.white)
                                    Text("\(catalogue.itinerary(candidate)) · \(candidate.stops.count) 站")
                                        .font(.subheadline)
                                        .foregroundStyle(AtlasStyle.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityHint("预览沿途站点")

                            if entry.selectedIndex == index {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(AtlasStyle.accent)
                                    .accessibilityLabel(entry.statusLabel)
                            } else {
                                Button(entry.selectedIndex == nil ? "确认" : "改选") {
                                    saveRoute(index)
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AtlasStyle.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("确认 \(catalogue.itinerary(candidate))")
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(isSelected ? AtlasStyle.accent.opacity(0.1) : .clear)
                        if index < entry.ride.candidates.count - 1 {
                            Divider().overlay(AtlasStyle.border)
                        }
                    }
                }
                .atlasCard(radius: 18)
            }
        }
    }

    private func confirmRoute() {
        guard let choice else { return }
        saveRoute(choice)
    }

    private func saveRoute(_ index: Int) {
        if model.confirm(id, candidate: index) {
            confirmTrigger += 1
            dismiss()
        } else {
            saveFailed = true
        }
    }
}
