import SwiftUI

struct RideTicketView: View {
    let status: String
    let date: String
    let route: String
    let itinerary: String?

    private let paper = Color(red: 241 / 255, green: 228 / 255, blue: 206 / 255)
    private let stock = Color(red: 189 / 255, green: 164 / 255, blue: 192 / 255)
    private let ink = Color(red: 39 / 255, green: 36 / 255, blue: 50 / 255)
    private let stampInk = Color(red: 86 / 255, green: 68 / 255, blue: 75 / 255)
    private let stockWidth: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(status)
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(stampInk)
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
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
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
        .clipShape(.rect(cornerRadius: 4))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        .accessibilityElement(children: .combine)
    }

    private var stockStrip: some View {
        stock
            .frame(width: stockWidth)
            .overlay {
                VStack(spacing: 3) {
                    Text("métro")
                        .font(.system(.title3, design: .serif, weight: .bold).italic())
                    Text("PARIS")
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
