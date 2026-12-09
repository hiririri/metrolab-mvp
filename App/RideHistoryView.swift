import SwiftUI

private let parisTimeZone = TimeZone(identifier: "Europe/Paris")!

private extension RideEntry {
    var statusLabel: String {
        if selectedIndex == nil { return "待确认" }
        return userConfirmed ? "已确认" : "已自动记入"
    }
}

private extension Network {
    func stationLabel(_ id: String) -> String {
        stations.first { $0.id == id }?.name ?? id
    }

    func endpoints(_ candidate: Candidate) -> String {
        guard let first = candidate.stops.first, let last = candidate.stops.last else {
            return "未知站点"
        }
        return stationLabel(first) + " → " + stationLabel(last)
    }

    func itinerary(_ candidate: Candidate) -> String {
        guard let first = candidate.lines.first else { return "未知线路" }
        func label(_ line: String) -> String {
            AtlasTransport.mode(for: line) == .metro ? line + " 号线" : line
        }
        var result = [label(first)]
        for index in candidate.lines.indices.dropFirst()
        where candidate.lines[index] != candidate.lines[index - 1] && candidate.stops.indices.contains(index) {
            result += [stationLabel(candidate.stops[index]) + " 换乘", label(candidate.lines[index])]
        }
        return result.joined(separator: " · ")
    }
}

struct RideHistoryView: View {
    @ObservedObject var model: Recorder
    @State private var addsRegionalRide = false
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = parisTimeZone
        return calendar
    }

    var body: some View {
        let sorted = model.entries.sorted { $0.ride.end.date > $1.ride.end.date }
        let pending = sorted.filter { $0.selectedIndex == nil }
        let groups = Dictionary(grouping: sorted.filter { $0.selectedIndex != nil }) {
            calendar.startOfDay(for: $0.ride.end.date)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !pending.isEmpty {
                    Section {
                        ForEach(pending) { row($0) }
                    } header: {
                        sectionHeading("待确认", color: AtlasStyle.accent)
                    }
                }
                ForEach(groups.keys.sorted(by: >), id: \.self) { date in
                    Section {
                        ForEach(groups[date] ?? []) { row($0) }
                    } header: {
                        sectionHeading(date.formatted(.dateTime.year().month().day().withParisTimeZone))
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .background { AtlasStyle.background.ignoresSafeArea() }
        .navigationTitle("行程")
        .toolbar {
            if !RegionalRail.bundled.network.edges.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("补记 RER 或 Tramway", systemImage: "plus") { addsRegionalRide = true }
                }
            }
        }
        .sheet(isPresented: $addsRegionalRide) { RegionalRideEntryView(model: model) }
        .navigationDestination(for: UUID.self) { id in RideDetailView(model: model, id: id) }
        .overlay {
            if sorted.isEmpty {
                ContentUnavailableView("还没有行程", systemImage: "tram",
                    description: Text(model.recording ? "已开启记录，识别到的行程会显示在这里。" : "从地图开启记录，乘车后可在这里核对路线。"))
                    .symbolVariant(.none)
                    .foregroundStyle(AtlasStyle.accent)
            }
        }
    }

    private func sectionHeading(_ title: String, color: Color = AtlasStyle.muted) -> some View {
        Text(title)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 24)
            .padding(.bottom, 8)
    }

    private func row(_ entry: RideEntry) -> some View {
        let route = entry.displayedRoute
        let line = route?.lines.first
        let lineColor = line.flatMap { MetroMapGeometry.bundled.colors[$0] } ?? AtlasStyle.muted
        return NavigationLink(value: entry.id) {
            HStack(alignment: .center, spacing: 12) {
                Group {
                    if let line {
                        Text(line)
                            .font(.system(.caption, design: .monospaced, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .frame(minWidth: 29, minHeight: 29)
                            .background(lineColor.opacity(0.18), in: Capsule())
                            .overlay { Capsule().strokeBorder(lineColor, lineWidth: 1.5) }
                    } else {
                        Image(systemName: "tram")
                            .foregroundStyle(lineColor)
                            .frame(width: 29, height: 29)
                    }
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(route.map(model.network.endpoints) ?? "未识别出路线")
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(.white)
                    if let route {
                        Text(model.network.itinerary(route))
                            .font(.subheadline)
                            .foregroundStyle(AtlasStyle.muted)
                    }
                    Text("\(entry.ride.start.date.formatted(.dateTime.hour().minute().withParisTimeZone)) · \(entry.statusLabel)")
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(entry.selectedIndex == nil ? AtlasStyle.accent : AtlasStyle.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AtlasStyle.muted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(AtlasStyle.muted.opacity(0.25)).frame(height: 1)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
    }
}

private extension RideEntry {
    var displayedRoute: Candidate? {
        selectedIndex.flatMap { ride.candidates.indices.contains($0) ? ride.candidates[$0] : nil }
            ?? ride.candidates.first
    }
}

struct RideDetailView: View {
    @ObservedObject var model: Recorder
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var choice: Int?
    @State private var deleting = false
    @State private var saveFailed = false

    var body: some View {
        ScrollView {
            if let entry = model.entries.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 24) {
                    let route = entry.displayedRoute
                    RideTicketView(
                        status: entry.statusLabel,
                        date: entry.ride.end.date.formatted(.dateTime.month().day().hour().minute().withParisTimeZone),
                        route: route.map(model.network.endpoints) ?? "未识别出路线",
                        itinerary: route.map(model.network.itinerary)
                    )

                    VStack(alignment: .leading, spacing: 0) {
                        Text("候选路线")
                            .font(.system(.caption, design: .monospaced, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(AtlasStyle.muted)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.bottom, 8)
                        if entry.ride.candidates.isEmpty {
                            Text("未识别出路线")
                                .foregroundStyle(AtlasStyle.muted)
                        }
                        ForEach(entry.ride.candidates.indices, id: \.self) { index in
                            let candidate = entry.ride.candidates[index]
                            Button {
                                choice = index
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(model.network.endpoints(candidate))
                                            .font(.system(.headline, design: .serif))
                                            .foregroundStyle(.white)
                                        Text(model.network.itinerary(candidate))
                                            .font(.subheadline)
                                            .foregroundStyle(AtlasStyle.muted)
                                        Text(candidate.stops.map(model.network.stationLabel).joined(separator: " → "))
                                            .font(.footnote)
                                            .foregroundStyle(AtlasStyle.muted)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: choice == index ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(choice == index ? AtlasStyle.accent : AtlasStyle.muted)
                                        .accessibilityHidden(true)
                                }
                                .padding(.vertical, 14)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(AtlasStyle.muted.opacity(0.25)).frame(height: 1)
                                        .accessibilityHidden(true)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(choice == index ? .isSelected : [])
                        }
                    }

                    VStack(spacing: 8) {
                        if !entry.ride.candidates.isEmpty {
                            Button(action: confirmRoute) {
                                Text("确认路线")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(AtlasStyle.accent)
                            .foregroundStyle(AtlasStyle.canvas)
                            .disabled(choice == nil || choice == entry.selectedIndex)
                        }
                        Button(role: .destructive) { deleting = true } label: {
                            Text("删除行程")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                }
                .padding(22)
            }
        }
        .background { AtlasStyle.background.ignoresSafeArea() }
        .onAppear { choice = model.entries.first { $0.id == id }?.selectedIndex }
        .navigationTitle("行程详情")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("删除这条行程？", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除行程", role: .destructive) {
                if model.delete(id) { dismiss() }
                else { saveFailed = true }
            }
        } message: { Text("对应区间的乘坐次数也会更新。") }
        .alert("未能保存更改", isPresented: $saveFailed) { Button("好") {} } message: { Text(model.storageError ?? "请稍后再试。") }
    }

    private func confirmRoute() {
        guard let choice else { return }
        if model.confirm(id, candidate: choice) { dismiss() }
        else { saveFailed = true }
    }
}

private extension Date.FormatStyle {
    var withParisTimeZone: Self {
        var style = self
        style.timeZone = parisTimeZone
        return style
    }
}
