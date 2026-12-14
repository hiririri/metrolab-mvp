import SwiftUI

enum AtlasPage: String, CaseIterable {
    case atlas = "Atlas"
    case fleet = "Fleet"
    case insights = "Insights"
    case journal = "Journal"

    var icon: String {
        switch self {
        case .atlas: "map"
        case .fleet: "tram"
        case .insights: "chart.bar.xaxis"
        case .journal: "clock"
        }
    }

    var accessibilityName: String {
        switch self {
        case .atlas: "地图 Atlas"
        case .fleet: "车队 Fleet"
        case .insights: "出行节奏 Insights"
        case .journal: "行程 Journal"
        }
    }
}

struct AtlasTabBar: View {
    let selection: AtlasPage
    let pending: Int
    let onSelect: (AtlasPage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AtlasPage.allCases, id: \.self) { page in
                let selected = selection == page
                Button {
                    if reduceMotion {
                        onSelect(page)
                    } else {
                        withAnimation(.snappy(duration: 0.22)) {
                            onSelect(page)
                        }
                    }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        label(page, selected: selected, showTitle: true)
                            .fixedSize(horizontal: true, vertical: false)
                        label(page, selected: selected, showTitle: false)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(selected ? AtlasStyle.accent.opacity(0.18) : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(page.accessibilityName)
                .accessibilityValue(page == .journal && pending > 0 ? "\(pending) 趟待确认" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .atlasGlass(radius: 34)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
    }

    private func label(_ page: AtlasPage, selected: Bool, showTitle: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: page.icon)
                .symbolVariant(selected ? .fill : .none)
                .font(.system(size: 19, weight: selected ? .semibold : .regular))
                .overlay(alignment: .topTrailing) {
                    if page == .journal && pending > 0 {
                        Text(pending > 99 ? "99+" : "\(pending)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(AtlasStyle.canvas)
                            .padding(.horizontal, 4.5)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(AtlasStyle.accent, in: Capsule())
                            .offset(x: 11, y: -6)
                    }
                }
            if showTitle {
                Text(page.rawValue)
                    .font(.caption2.weight(selected ? .semibold : .medium))
            }
        }
        .foregroundStyle(selected ? AtlasStyle.accent : .white.opacity(0.88))
    }
}
