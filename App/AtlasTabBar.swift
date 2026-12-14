import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum AtlasPage: String, CaseIterable {
    case atlas
    case fleet
    case insights
    case journal

    var title: String {
        switch self {
        case .atlas: return L10n.t(zh: "地图", en: "Atlas", fr: "Plan")
        case .fleet: return L10n.t(zh: "车队", en: "Fleet", fr: "Flotte")
        case .insights: return L10n.t(zh: "节奏", en: "Insights", fr: "Rythme")
        case .journal: return L10n.t(zh: "行程", en: "Journal", fr: "Trajets")
        }
    }

    var icon: String {
        switch self {
        case .atlas: return "map"
        case .fleet: return "tram"
        case .insights: return "chart.bar.xaxis"
        case .journal: return "clock"
        }
    }

    var accessibilityName: String {
        switch self {
        case .atlas: return L10n.t(zh: "地图", en: "Atlas Map", fr: "Plan du réseau")
        case .fleet: return L10n.t(zh: "我的车队", en: "My Fleet", fr: "Ma flotte")
        case .insights: return L10n.t(zh: "出行节奏", en: "Travel Insights", fr: "Rythme de trajet")
        case .journal: return L10n.t(zh: "行程记录", en: "Ride Journal", fr: "Journal des trajets")
        }
    }
}

struct AtlasTabBar: View {
    let selection: AtlasPage
    let pending: Int
    let onSelect: (AtlasPage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pressedPage: AtlasPage?
    @State private var dragX: CGFloat?
    @State private var dragStretch: CGFloat = 0
    @State private var hoverPage: AtlasPage?
    @State private var bounceCount: [AtlasPage: Int] = [:]
    @State private var hapticStep = 0

    private let pages = AtlasPage.allCases
    private let barHeight: CGFloat = 58
    private let inset: CGFloat = 5

    private var activePage: AtlasPage {
        hoverPage ?? selection
    }

    var body: some View {
        ZStack {
            // Pure visual layer (never intercepts touches).
            GeometryReader { proxy in
                let innerWidth = max(1, proxy.size.width - inset * 2)
                let slotWidth = innerWidth / CGFloat(pages.count)
                let activeIndex = CGFloat(pages.firstIndex(of: selection) ?? 0)
                let indicatorCenterX = computedIndicatorCenter(slotWidth: slotWidth, activeIndex: activeIndex, innerWidth: innerWidth)
                let isDragging = dragX != nil

                ZStack(alignment: .leading) {
                    selectionLens(width: slotWidth, isDragging: isDragging)
                        .position(x: inset + indicatorCenterX, y: proxy.size.height / 2)
                        .animation(
                            reduceMotion
                                ? nil
                                : (isDragging
                                    ? .interactiveSpring(response: 0.14, dampingFraction: 0.86)
                                    : .spring(response: 0.30, dampingFraction: 0.74)),
                            value: indicatorCenterX
                        )
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72),
                            value: isDragging
                        )

                    HStack(spacing: 0) {
                        ForEach(pages, id: \.self) { page in
                            let isHighlighted = activePage == page
                            let isPressed = pressedPage == page
                            tabLabel(page, selected: isHighlighted, pressed: isPressed)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .padding(.horizontal, inset)
                }
            }
            .allowsHitTesting(false)

            // Zero-latency UIControl touch layer: handles instant tap + 120Hz scrub
            // with zero SwiftUI gesture recognizer disambiguation or glass hit-test interference.
            #if canImport(UIKit)
            TabBarTouchControl(
                count: pages.count,
                inset: inset,
                onPressBegan: { index in
                    pressedPage = pages[index]
                },
                onScrubChanged: { x, stretch, index in
                    pressedPage = nil
                    dragX = x - inset
                    dragStretch = stretch
                    let target = pages[index]
                    if hoverPage != target {
                        hoverPage = target
                        hapticStep += 1
                    }
                },
                onScrubEnded: { index in
                    let target = pages[index]
                    clearTransientState()
                    commitSelection(target)
                },
                onTap: { index in
                    let target = pages[index]
                    clearTransientState()
                    commitSelection(target)
                },
                onCancel: {
                    clearTransientState()
                }
            )
            #else
            HStack(spacing: 0) {
                ForEach(pages, id: \.self) { page in
                    Button {
                        commitSelection(page)
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, inset)
            #endif
        }
        .frame(height: barHeight)
        // Liquid Glass strictly in a non-hit-testing background layer so it never blocks or delays touches.
        .background {
            Color.clear
                .atlasGlass(radius: barHeight / 2)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
        .sensoryFeedback(.selection, trigger: hapticStep)
        .accessibilityRepresentation {
            HStack {
                ForEach(pages, id: \.self) { page in
                    Button(page.accessibilityName) {
                        commitSelection(page)
                    }
                    .accessibilityValue(
                        page == .journal && pending > 0
                            ? L10n.t(zh: "\(pending) 趟待确认", en: "\(pending) pending", fr: "\(pending) à confirmer")
                            : ""
                    )
                    .accessibilityAddTraits(selection == page ? .isSelected : [])
                }
            }
        }
    }

    private func computedIndicatorCenter(slotWidth: CGFloat, activeIndex: CGFloat, innerWidth: CGFloat) -> CGFloat {
        if let dragX {
            let half = slotWidth / 2
            return min(innerWidth - half, max(half, dragX))
        }
        return (activeIndex + 0.5) * slotWidth
    }

    private func selectionLens(width: CGFloat, isDragging: Bool) -> some View {
        let stretchX: CGFloat = isDragging ? (1.06 + min(0.08, abs(dragStretch))) : 1.0
        let stretchY: CGFloat = isDragging ? 1.08 : 1.0
        let pillWidth = max(44, width - 4)
        let pillHeight = barHeight - inset * 2

        return Capsule()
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
                                .white.opacity(isDragging ? 0.42 : 0.26),
                                AtlasStyle.accent.opacity(0.18),
                                .white.opacity(0.06),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: isDragging ? 1.0 : 0.8
                    )
            }
            .shadow(color: .black.opacity(isDragging ? 0.26 : 0.14), radius: isDragging ? 8 : 4, y: 2)
            .frame(width: pillWidth, height: pillHeight)
            .scaleEffect(x: stretchX, y: stretchY)
    }

    private func tabLabel(_ page: AtlasPage, selected: Bool, pressed: Bool) -> some View {
        let bounces = bounceCount[page, default: 0]
        let scale: CGFloat = pressed ? 0.91 : (selected ? 1.03 : 1.0)
        return ViewThatFits(in: .horizontal) {
            tabContent(page, selected: selected, bounces: bounces, showTitle: true)
                .fixedSize(horizontal: true, vertical: false)
            tabContent(page, selected: selected, bounces: bounces, showTitle: false)
        }
        .scaleEffect(scale)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.7), value: scale)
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
                Text(page.title)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
            }
        }
        .foregroundStyle(selected ? AtlasStyle.accent : .white.opacity(0.78))
    }

    private func clearTransientState() {
        pressedPage = nil
        dragX = nil
        dragStretch = 0
        hoverPage = nil
    }

    private func commitSelection(_ page: AtlasPage) {
        if selection != page {
            hapticStep += 1
        }
        bounceCount[page, default: 0] += 1
        onSelect(page)
    }
}

#if canImport(UIKit)
private struct TabBarTouchControl: UIViewRepresentable {
    let count: Int
    let inset: CGFloat
    let onPressBegan: (Int) -> Void
    let onScrubChanged: (CGFloat, CGFloat, Int) -> Void
    let onScrubEnded: (Int) -> Void
    let onTap: (Int) -> Void
    let onCancel: () -> Void

    func makeUIView(context: Context) -> TabBarTouchUIControl {
        let control = TabBarTouchUIControl()
        configure(control)
        return control
    }

    func updateUIView(_ uiView: TabBarTouchUIControl, context: Context) {
        configure(uiView)
    }

    private func configure(_ control: TabBarTouchUIControl) {
        control.count = count
        control.inset = inset
        control.onPressBegan = onPressBegan
        control.onScrubChanged = onScrubChanged
        control.onScrubEnded = onScrubEnded
        control.onTap = onTap
        control.onCancel = onCancel
    }
}

private final class TabBarTouchUIControl: UIControl {
    var count: Int = 4
    var inset: CGFloat = 5
    var onPressBegan: ((Int) -> Void)?
    var onScrubChanged: ((CGFloat, CGFloat, Int) -> Void)?
    var onScrubEnded: ((Int) -> Void)?
    var onTap: ((Int) -> Void)?
    var onCancel: (() -> Void)?

    private var touchDownPoint: CGPoint?
    private var touchDownIndex: Int = 0
    private var isScrubbing = false
    private var lastX: CGFloat = 0
    private var lastTimestamp: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = false
        isExclusiveTouch = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func slotIndex(for x: CGFloat) -> Int {
        let safeCount = max(1, count)
        let innerWidth = max(1, bounds.width - inset * 2)
        let slotWidth = innerWidth / CGFloat(safeCount)
        let local = min(max(0, x - inset), innerWidth - 0.01)
        return min(safeCount - 1, max(0, Int(local / slotWidth)))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)
        let idx = slotIndex(for: pt.x)
        touchDownPoint = pt
        touchDownIndex = idx
        isScrubbing = false
        lastX = pt.x
        lastTimestamp = touch.timestamp
        onPressBegan?(idx)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let start = touchDownPoint else { return }
        let pt = touch.location(in: self)
        let dx = pt.x - start.x
        let dy = pt.y - start.y

        if !isScrubbing {
            guard abs(dx) >= 10 && abs(dx) >= abs(dy) * 0.65 else { return }
            isScrubbing = true
        }

        let dt = max(0.008, touch.timestamp - lastTimestamp)
        let velocity = abs(pt.x - lastX) / CGFloat(dt)
        let stretch = min(0.08, velocity / 3200)
        lastX = pt.x
        lastTimestamp = touch.timestamp

        onScrubChanged?(pt.x, stretch, slotIndex(for: pt.x))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, touchDownPoint != nil else {
            resetTracking()
            onCancel?()
            return
        }
        let pt = touch.location(in: self)
        let wasScrubbing = isScrubbing
        let fallbackIndex = touchDownIndex
        resetTracking()

        if wasScrubbing {
            onScrubEnded?(slotIndex(for: pt.x))
        } else {
            let forgivingBounds = bounds.insetBy(dx: -12, dy: -24)
            let targetIndex = forgivingBounds.contains(pt) ? slotIndex(for: pt.x) : fallbackIndex
            onTap?(targetIndex)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        resetTracking()
        onCancel?()
    }

    private func resetTracking() {
        touchDownPoint = nil
        isScrubbing = false
    }
}
#endif
