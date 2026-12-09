import SwiftUI

enum AtlasStyle {
    static let canvas = Color(red: 11/255, green: 20/255, blue: 26/255)
    static let accent = Color(red: 197/255, green: 244/255, blue: 221/255)
    static let muted = Color(red: 155/255, green: 176/255, blue: 176/255)
    static let background = LinearGradient(
        colors: [Color(red: 25/255, green: 43/255, blue: 50/255), canvas],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let mapBackground = RadialGradient(
        colors: [Color(red: 33/255, green: 57/255, blue: 66/255), canvas],
        center: UnitPoint(x: 0.42, y: 0.42), startRadius: 18, endRadius: 360
    )

    static let lineColors = ["1": "ffcf35", "2": "528cf1", "3": "b7b45a", "3bis": "88cfe4",
                             "4": "e16ac6", "5": "ff9851", "6": "82e1ac", "7": "f7a8c8",
                             "7bis": "86d9b4", "8": "dba9e8", "9": "d3de52", "10": "e3b543",
                             "11": "bf9676", "12": "36b98f", "13": "8fe0ff", "14": "b887ff"]

    static let models = ["1": "MP 05", "2": "MF 01", "3": "MF 67", "3bis": "MF 67",
                         "4": "MP 14", "5": "MF 01", "6": "MP 89", "7": "MF 77",
                         "7bis": "MF 88", "8": "MF 77", "9": "MF 01", "10": "MF 19",
                         "11": "MP 14", "12": "MF 67", "13": "MF 77", "14": "MP 14"]
}

private struct AtlasGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        if opaque {
            content.background(AtlasStyle.canvas, in: shape)
                .overlay { shape.strokeBorder(AtlasStyle.muted.opacity(0.55)).allowsHitTesting(false) }
        } else {
            #if compiler(>=6.2) && canImport(FoundationModels)
            if #available(iOS 26, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                fallback(content, shape: shape)
            }
            #else
            fallback(content, shape: shape)
            #endif
        }
    }

    private func fallback(_ content: Content, shape: RoundedRectangle) -> some View {
        content.background(.regularMaterial, in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.21)).allowsHitTesting(false) }
    }
}

extension View {
    func atlasGlass(radius: CGFloat = 24) -> some View {
        modifier(AtlasGlass(radius: radius))
    }
}

struct AtlasTrainPortrait: View {
    let line: String
    let color: Color

    var body: some View {
        let model = AtlasStyle.models[line] ?? ""
        let modern = ["MP 14", "MF 19"].contains(model)
        let rounded = modern || ["MP 89", "MP 05", "MF 01"].contains(model)
        Canvas { context, size in
            let scale = min(size.width / 88, size.height / 100)
            let x = (size.width - 88 * scale) / 2
            let y = (size.height - 100 * scale) / 2
            func box(_ a: CGFloat, _ b: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x + a * scale, y: y + b * scale, width: w * scale, height: h * scale)
            }
            func paint(_ rect: CGRect, radius: CGFloat, fill: Color) {
                context.fill(Path(roundedRect: rect, cornerRadius: radius * scale), with: .color(fill))
            }
            context.fill(Path(ellipseIn: box(15, 90, 58, 6)), with: .color(color.opacity(0.28)))
            paint(box(13, 5, 62, 82), radius: rounded ? 18 : 8, fill: Color(red: 0.83, green: 0.88, blue: 0.87))
            paint(box(19, 20, 50, 34), radius: modern ? 8 : 3, fill: Color(red: 0.095, green: 0.18, blue: 0.22))
            if !rounded { paint(box(43, 21, 2, 32), radius: 0, fill: AtlasStyle.muted) }
            paint(box(15, modern ? 58 : 66, 58, modern ? 17 : 10), radius: modern ? 5 : 2,
                  fill: Color(red: 0.22, green: 0.63, blue: 0.62))
            paint(box(30, 10, 28, 8), radius: 2, fill: AtlasStyle.canvas)
            context.draw(Text(line + " PARIS").font(.system(size: 5 * scale, weight: .bold)).foregroundStyle(AtlasStyle.accent),
                         at: CGPoint(x: x + 44 * scale, y: y + 14 * scale))
            for lamp in [21.0, 61.0] { paint(box(lamp, 60, 6, 4), radius: 2, fill: .white) }
            paint(box(35, 83, 18, 8), radius: 2, fill: Color(red: 0.28, green: 0.34, blue: 0.37))
        }
        .aspectRatio(0.88, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
