import SwiftUI

final class SegmentCatalogue: ObservableObject {
    struct LabelAnchor {
        let station: Station
        let lines: Set<String>
        let major: Bool
    }

    let anchors: [LabelAnchor]
    let names: [String: String]
    let byLine: [String: [SegmentKey]]
    let lines: [String]

    init(network: Network) {
        let names = Dictionary(uniqueKeysWithValues: network.stations.map { ($0.id, $0.name) })
        self.names = names
        let majors = ["Châtelet", "Gare de Lyon", "Nation", "Saint-Denis Pleyel", "Aéroport d’Orly",
                      "Aéroport d'Orly", "La Défense", "Bastille", "Château de Vincennes", "Bercy"]
        var stationLines = [String: Set<String>]()
        for edge in network.edges {
            stationLines[edge.a, default: []].insert(edge.line)
            stationLines[edge.b, default: []].insert(edge.line)
        }
        let ranked = network.stations.sorted { lhs, rhs in
            (majors.firstIndex(of: lhs.name) ?? .max, lhs.name, lhs.id) < (majors.firstIndex(of: rhs.name) ?? .max, rhs.name, rhs.id)
        }
        anchors = ranked.map { LabelAnchor(station: $0, lines: stationLines[$0.id] ?? [], major: majors.contains($0.name)) }
        let keys = Set(network.edges.map { SegmentKey(line: $0.line, a: $0.a, b: $0.b) })
        byLine = Dictionary(grouping: keys, by: \.line).mapValues { keys in
            keys.sorted { (names[$0.a] ?? $0.a, names[$0.b] ?? $0.b) < (names[$1.a] ?? $1.a, names[$1.b] ?? $1.b) }
        }
        lines = byLine.keys.sorted(by: MetroMapGeometry.lineOrder)
    }

    func title(_ key: SegmentKey) -> String {
        "\(names[key.a] ?? key.a) ↔ \(names[key.b] ?? key.b)"
    }
}

struct SegmentDetailView: View {
    let key: SegmentKey
    let catalogue: SegmentCatalogue
    let count: Int?
    let period: RidePeriod

    var body: some View {
        let mode = AtlasTransport.mode(for: key.line)
        let color = RegionalRail.bundled.line(for: key.line)?.color ?? MetroMapGeometry.bundled.colors[key.line] ?? AtlasStyle.accent
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(mode == .metro ? "巴黎地铁" : mode.rawValue).foregroundStyle(AtlasStyle.muted)
                            .font(.caption.weight(.semibold))
                        Text(key.line).font(.system(.largeTitle, design: .monospaced).weight(.medium))
                            .foregroundStyle(color)
                            .accessibilityLabel(mode == .metro ? "\(key.line) 号线" : key.line)
                    }
                    Spacer()
                    if mode == .metro {
                        AtlasTrainPortrait(line: key.line, color: color).frame(height: 76)
                    } else if let fleet = RegionalFleet.lines[key.line] {
                        RegionalTrainPortrait(line: key.line, color: color, cab: fleet.cab).frame(height: 76)
                    }
                }
                Text(catalogue.title(key))
                    .font(.title2.weight(.semibold))
                Capsule().fill(color).frame(height: 2).accessibilityHidden(true)
                if let count {
                    LabeledContent(period.mapTitle) {
                        Text("\(count) 次").font(.title2.weight(.medium)).monospacedDigit()
                    }
                }
            }
            .padding(22)
            .atlasGlass(radius: 28)
            .padding(16)
        }
        .background(AtlasStyle.background.ignoresSafeArea())
        .navigationTitle("区间详情")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SegmentListView: View {
    let catalogue: SegmentCatalogue
    let lines: [String]
    let counts: [SegmentKey: Int]
    let period: RidePeriod
    @Binding var highlighted: SegmentKey?
    var regional: [RegionalRail.Line] = []

    var body: some View {
        List {
            ForEach(lines, id: \.self) { line in
                Section("\(line) 号线") {
                    ForEach(catalogue.byLine[line] ?? [], id: \.self) { key in
                        NavigationLink {
                            SegmentDetailView(key: key, catalogue: catalogue, count: counts[key, default: 0], period: period)
                                .onAppear { highlighted = key }
                                .onDisappear { highlighted = nil }
                        } label: {
                            LabeledContent(catalogue.title(key)) { Text("\(counts[key, default: 0]) 次") }
                        }
                    }
                }
            }
            ForEach(regional) { line in
                Section(line.id) {
                    ForEach(line.segments, id: \.key) { segment in
                        NavigationLink {
                            SegmentDetailView(key: segment.key, catalogue: catalogue, count: counts[segment.key, default: 0], period: period)
                                .onAppear { highlighted = segment.key }
                                .onDisappear { highlighted = nil }
                        } label: {
                            LabeledContent(catalogue.title(segment.key)) { Text("\(counts[segment.key, default: 0]) 次") }
                        }
                    }
                }
            }
        }
        .navigationTitle("区间列表")
        .overlay {
            if lines.isEmpty && regional.isEmpty { ContentUnavailableView("暂无区间数据", systemImage: "tram") }
        }
    }
}
