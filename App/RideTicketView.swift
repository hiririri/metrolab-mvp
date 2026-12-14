import SwiftUI

struct RideTicketView: View {
    let status: String
    let date: String
    let route: String
    let itinerary: String?
    var mode: AtlasTransport = .metro
    var accentColor: Color? = nil
    var metadata: String? = nil

    private let paper = AtlasStyle.ticketPaper
    private let ink = Color(red: 39 / 255, green: 36 / 255, blue: 50 / 255)
    private let stampInk = Color(red: 86 / 255, green: 68 / 255, blue: 75 / 255)
    private let stockWidth: CGFloat = 56

    private var stockColor: Color {
        switch mode {
        case .metro: Color(red: 189 / 255, green: 164 / 255, blue: 192 / 255)
        case .rer: Color(red: 158 / 255, green: 182 / 255, blue: 204 / 255)
        case .tram: Color(red: 162 / 255, green: 192 / 255, blue: 180 / 255)
        case .all: Color(red: 189 / 255, green: 164 / 255, blue: 192 / 255)
        }
    }

    private var stubPrimary: String {
        switch mode {
        case .metro: "métro"
        case .rer: "RER"
        case .tram: "tram"
        case .all: "métro"
        }
    }

    private var stubSecondary: String {
        switch mode {
        case .rer: "ÎDF"
        default: "PARIS"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let accentColor {
                    Capsule()
                        .fill(accentColor)
                        .frame(width: 14, height: 4)
                        .accessibilityHidden(true)
                }
                Text(status)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(stampInk)
                Spacer(minLength: 4)
                if let metadata {
                    Text(metadata)
                        .font(.system(.caption2, design: .monospaced, weight: .medium))
                        .foregroundStyle(stampInk)
                }
            }

            Text(route)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 2)

            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: size.width, y: 0.5))
                context.stroke(path, with: .color(stampInk.opacity(0.65)), style: StrokeStyle(dash: [4, 3]))
            }
            .frame(height: 1)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                if let itinerary {
                    Text(itinerary)
                }
                Text(date)
            }
            .font(.system(.footnote, design: .monospaced, weight: .medium))
            .foregroundStyle(stampInk)
        }
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .background {
            Canvas { context, size in
                let rise = size.width * 0.27
                var path = Path()
                for y in stride(from: CGFloat.zero, through: size.height + rise, by: 8) {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y - rise))
                }
                context.stroke(path, with: .color(stampInk.opacity(0.09)), lineWidth: 0.75)
            }
        }
        .padding(.leading, stockWidth)
        .background(alignment: .leading) { stockStrip }
        .foregroundStyle(ink)
        .background(paper)
        .clipShape(.rect(cornerRadius: 6))
        .shadow(color: .black.opacity(0.28), radius: 12, y: 5)
        .accessibilityElement(children: .combine)
    }

    private var stockStrip: some View {
        stockColor
            .frame(width: stockWidth)
            .overlay {
                VStack(spacing: 3) {
                    Text(stubPrimary)
                        .font(.system(.title3, design: .serif, weight: .bold).italic())
                    Text(stubSecondary)
                        .font(.system(.caption, design: .monospaced, weight: .semibold))
                        .tracking(1)
                }
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .overlay(alignment: .trailing) {
                Canvas { context, size in
                    var path = Path()
                    path.move(to: CGPoint(x: 0.5, y: 0))
                    path.addLine(to: CGPoint(x: 0.5, y: size.height))
                    context.stroke(path, with: .color(stampInk), style: StrokeStyle(dash: [3, 3]))
                }
                .frame(width: 1)
            }
            .accessibilityHidden(true)
    }
}
