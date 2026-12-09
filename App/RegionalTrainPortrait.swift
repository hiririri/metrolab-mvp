import SwiftUI

struct RegionalTrainPortrait: View {
    let line: String
    let color: Color
    let cab: RegionalFleet.Cab

    private var shape: (width: CGFloat, height: CGFloat, radius: CGFloat, divided: Bool) {
        switch cab {
        case .mi09: (66, 79, 14, false)
        case .mi79: (64, 69, 6, true)
        case .z2n: (68, 80, 8, true)
        case .rerNG: (68, 81, 19, false)
        case .citadis: (59, 70, 23, false)
        case .translohr: (49, 72, 15, false)
        case .dualis: (63, 74, 16, false)
        }
    }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 88, size.height / 100)
            let x = (size.width - 88 * scale) / 2
            let y = (size.height - 100 * scale) / 2
            let cabShape = shape
            let left = (88 - cabShape.width) / 2
            let top = 88 - cabShape.height

            func box(_ left: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
                CGRect(x: x + left * scale, y: y + top * scale,
                       width: width * scale, height: height * scale)
            }

            func panel(_ rect: CGRect, radius: CGFloat, fill: Color) {
                context.fill(Path(roundedRect: rect, cornerRadius: radius * scale), with: .color(fill))
            }

            context.fill(Path(ellipseIn: box(15, 91, 58, 5)), with: .color(color.opacity(0.28)))
            panel(box(left, top, cabShape.width, cabShape.height), radius: cabShape.radius,
                  fill: Color(red: 0.83, green: 0.88, blue: 0.87))
            panel(box(left + 3, 58, cabShape.width - 6, 22), radius: 8, fill: color)
            let glassTop = top + 7
            let glass = Color(red: 0.095, green: 0.18, blue: 0.22)
            panel(box(left + 5, glassTop, cabShape.width - 10, 59 - glassTop),
                  radius: cabShape.radius / 2, fill: glass)
            if cabShape.divided {
                panel(box(43, glassTop + 1, 2, 57 - glassTop), radius: 0, fill: AtlasStyle.muted)
            }
            panel(box(30, glassTop + 4, 28, 8), radius: 2, fill: AtlasStyle.canvas)
            context.draw(Text(line).font(.system(size: 6 * scale, weight: .bold)).foregroundStyle(AtlasStyle.accent),
                         at: CGPoint(x: x + 44 * scale, y: y + (glassTop + 8) * scale))
            for lamp in [left + 8, 74 - left] {
                panel(box(lamp, 65, 6, 4), radius: 2, fill: .white)
            }
            panel(box(35, 83, 18, 8), radius: 2, fill: Color(red: 0.28, green: 0.34, blue: 0.37))
        }
        .aspectRatio(0.88, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
