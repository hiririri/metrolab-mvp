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
}

struct AtlasTabBar: View {
    @Binding var selection: AtlasPage
    let pending: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(AtlasPage.allCases, id: \.self) { page in
                let selected = selection == page
                Button {
                    selection = page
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
                .accessibilityLabel(page.rawValue)
                .accessibilityValue(page == .journal && pending > 0 ? "\(pending) 趟待确认" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .atlasGlass(radius: 34)
        .accessibilityElement(children: .contain)
    }

    private func label(_ page: AtlasPage, selected: Bool, showTitle: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: page.icon)
                .font(.system(size: 19, weight: selected ? .semibold : .regular))
                .overlay(alignment: .topTrailing) {
                    if page == .journal && pending > 0 {
                        Circle().fill(AtlasStyle.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: 4, y: -2)
                    }
                }
            if showTitle {
                Text(page.rawValue).font(.caption2.weight(selected ? .semibold : .medium))
            }
        }
        .foregroundStyle(selected ? AtlasStyle.accent : .white)
    }
}
