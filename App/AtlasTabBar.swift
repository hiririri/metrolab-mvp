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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var dragX: CGFloat?
    @State private var dragStretch: CGFloat = 0
    @State private var hoverPage: AtlasPage?
    @State private var pressedPage: AtlasPage?
    @State private var bounceCount: [AtlasPage: Int] = [:]
    @State private var hapticStep = 0
    @GestureState private var isTouching = false

    private let pages = AtlasPage.allCases
    private let barHeight: CGFloat = 58
    private let inset: CGFloat = 5

    private var activePage: AtlasPage {
        hoverPage ?? selection
    }

    var body: some View {
        GeometryReader { proxy in
            let innerWidth = max(1, proxy.size.width - inset * 2)
            let slotWidth = innerWidth / CGFloat(pages.count)
            let activeIndex = CGFloat(pages.firstIndex(of: selection) ?? 0)
            let indicatorCenterX = computedIndicatorCenter(slotWidth: slotWidth, activeIndex: activeIndex, innerWidth: innerWidth)
            let isDragging = dragX != nil

            ZStack(alignment: .leading) {
                // Liquid Glass sliding selection lens (Instagram / iOS 26 style)
                selectionLens(width: slotWidth, isDragging: isDragging)
                    .position(x: inset + indicatorCenterX, y: proxy.size.height / 2)
                    .animation(
                        reduceMotion
                            ? nil
                            : (isDragging
                                ? .interactiveSpring(response: 0.16, dampingFraction: 0.84)
                                : .spring(response: 0.34, dampingFraction: 0.74)),
                        value: indicatorCenterX
                    )
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.72),
                        value: isDragging
                    )

                HStack(spacing: 0) {
                    ForEach(pages, id: \.self) { page in
                        let isHighlighted = activePage == page
                        let isPressed = pressedPage == page && !isDragging
                        tabLabel(page, selected: isHighlighted, pressed: isPressed)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(page.accessibilityName)
                            .accessibilityValue(page == .journal && pending > 0 ? "\(pending) 趟待确认" : "")
                            .accessibilityAddTraits(selection == page ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction {
                                commitSelection(page)
                            }
                    }
                }
                .padding(.horizontal, inset)
            }
            .contentShape(Capsule())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        handleTouchChanged(value, innerWidth: innerWidth, slotWidth: slotWidth)
                    }
                    .onEnded { value in
                        handleTouchEnded(value, innerWidth: innerWidth, slotWidth: slotWidth)
                    }
            )
        }
        .frame(height: barHeight)
        .atlasGlass(radius: barHeight / 2, interactive: true)
        .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
        .sensoryFeedback(.selection, trigger: hapticStep)
        .onChange(of: isTouching) { _, touching in
            if !touching {
                clearTouchState()
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func computedIndicatorCenter(slotWidth: CGFloat, activeIndex: CGFloat, innerWidth: CGFloat) -> CGFloat {
        if let dragX {
            let half = slotWidth / 2
            return min(innerWidth - half, max(half, dragX))
        }
        return (activeIndex + 0.5) * slotWidth
    }

    @ViewBuilder
    private func selectionLens(width: CGFloat, isDragging: Bool) -> some View {
        let stretchX: CGFloat = isDragging ? (1.06 + min(0.08, abs(dragStretch))) : 1.0
        let stretchY: CGFloat = isDragging ? 1.08 : 1.0
        let pillWidth = max(44, width - 4)
        let pillHeight = barHeight - inset * 2

        let basePill = Capsule()
            .fill(
                LinearGradient(
                    colors: [
                        AtlasStyle.accent.opacity(isDragging ? 0.28 : 0.20),
                        AtlasStyle.accent.opacity(isDragging ? 0.14 : 0.10),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDragging ? 0.45 : 0.28),
                                AtlasStyle.accent.opacity(0.18),
                                .white.opacity(0.06),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: isDragging ? 1.1 : 0.8
                    )
            }
            .shadow(color: AtlasStyle.accent.opacity(isDragging ? 0.24 : 0.10), radius: isDragging ? 10 : 5, y: 0)

        if reduceTransparency {
            basePill
                .frame(width: pillWidth, height: pillHeight)
                .scaleEffect(x: stretchX, y: stretchY)
        } else {
            #if compiler(>=6.2) && canImport(FoundationModels)
            if #available(iOS 26, *) {
                basePill
                    .glassEffect(.regular.tint(AtlasStyle.accent.opacity(isDragging ? 0.22 : 0.12)), in: Capsule())
                    .frame(width: pillWidth, height: pillHeight)
                    .scaleEffect(x: stretchX, y: stretchY)
            } else {
                basePill
                    .frame(width: pillWidth, height: pillHeight)
                    .scaleEffect(x: stretchX, y: stretchY)
            }
            #else
            basePill
                .frame(width: pillWidth, height: pillHeight)
                .scaleEffect(x: stretchX, y: stretchY)
            #endif
        }
    }

    private func tabLabel(_ page: AtlasPage, selected: Bool, pressed: Bool) -> some View {
        let bounces = bounceCount[page, default: 0]
        return ViewThatFits(in: .horizontal) {
            tabContent(page, selected: selected, bounces: bounces, showTitle: true)
                .fixedSize(horizontal: true, vertical: false)
            tabContent(page, selected: selected, bounces: bounces, showTitle: false)
        }
        .scaleEffect(pressed ? 0.88 : (selected ? 1.03 : 1.0))
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.62), value: pressed)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: selected)
    }

    private func tabContent(_ page: AtlasPage, selected: Bool, bounces: Int, showTitle: Bool) -> some View {
        VStack(spacing: 2.5) {
            Image(systemName: page.icon)
                .symbolVariant(selected ? .fill : .none)
                .font(.system(size: 18, weight: selected ? .semibold : .regular))
                .symbolEffect(.bounce.up.byLayer, value: bounces)
                .overlay(alignment: .topTrailing) {
                    if page == .journal && pending > 0 {
                        Text(pending > 99 ? "99+" : "\(pending)")
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(AtlasStyle.canvas)
                            .padding(.horizontal, 4.5)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(AtlasStyle.accent, in: Capsule())
                            .offset(x: 11, y: -6)
                    }
                }
            if showTitle {
                Text(page.rawValue)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
            }
        }
        .foregroundStyle(selected ? AtlasStyle.accent : .white.opacity(0.78))
    }

    private func pageAt(x: CGFloat, innerWidth: CGFloat, slotWidth: CGFloat) -> AtlasPage {
        let local = min(max(0, x - inset), innerWidth - 0.01)
        let index = min(pages.count - 1, max(0, Int(local / slotWidth)))
        return pages[index]
    }

    private func handleTouchChanged(_ value: DragGesture.Value, innerWidth: CGFloat, slotWidth: CGFloat) {
        let localX = value.location.x - inset
        let target = pageAt(x: value.location.x, innerWidth: innerWidth, slotWidth: slotWidth)
        let moved = abs(value.translation.width) > 6 || dragX != nil

        if moved {
            pressedPage = nil
            dragX = localX
            dragStretch = value.predictedEndTranslation.width != value.translation.width
                ? min(0.08, abs(value.predictedEndTranslation.width - value.translation.width) / 400)
                : 0
            if hoverPage != target {
                hoverPage = target
                hapticStep += 1
            }
        } else {
            pressedPage = target
        }
    }

    private func handleTouchEnded(_ value: DragGesture.Value, innerWidth: CGFloat, slotWidth: CGFloat) {
        let target = pageAt(x: value.location.x, innerWidth: innerWidth, slotWidth: slotWidth)
        clearTouchState()
        commitSelection(target)
    }

    private func clearTouchState() {
        dragX = nil
        dragStretch = 0
        hoverPage = nil
        pressedPage = nil
    }

    private func commitSelection(_ page: AtlasPage) {
        if selection != page {
            hapticStep += 1
        }
        bounceCount[page, default: 0] += 1
        if reduceMotion {
            onSelect(page)
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                onSelect(page)
            }
        }
    }
}
