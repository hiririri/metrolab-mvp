import SwiftUI

enum AtlasStyle {
    static let canvas = Color(red: 11/255, green: 20/255, blue: 26/255)
    static let accent = Color(red: 178/255, green: 224/255, blue: 205/255)
    static let muted = Color(red: 150/255, green: 169/255, blue: 171/255)
    static let surface = Color(red: 22/255, green: 37/255, blue: 44/255)
    static let surfaceElevated = Color(red: 30/255, green: 50/255, blue: 58/255)
    static let border = Color.white.opacity(0.14)
    static let warning = Color(red: 232/255, green: 186/255, blue: 96/255)
    static let danger = Color(red: 224/255, green: 114/255, blue: 108/255)
    static let ticketPaper = Color(red: 241/255, green: 228/255, blue: 206/255)

    static let background = LinearGradient(
        colors: [Color(red: 24/255, green: 40/255, blue: 47/255), canvas],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let mapBackground = RadialGradient(
        colors: [Color(red: 29/255, green: 49/255, blue: 57/255), canvas],
        center: UnitPoint(x: 0.42, y: 0.42), startRadius: 18, endRadius: 360
    )

    // Calibrated matte Parisian enamel tones for crisp, non-neon legibility on dark atlas canvas.
    static let lineColors = ["1": "e5bc52", "2": "5c89cc", "3": "a8a45e", "3bis": "7fb8cc",
                             "4": "c76cb0", "5": "dc8d59", "6": "78bea0", "7": "d99ab3",
                             "7bis": "7eba9f", "8": "bca0ca", "9": "bfc663", "10": "cfa853",
                             "11": "a88469", "12": "479e82", "13": "7dbce0", "14": "9e7fd6"]

    static let models = ["1": "MP 05", "2": "MF 01", "3": "MF 67", "3bis": "MF 67",
                         "4": "MP 14", "5": "MF 01", "6": "MP 89", "7": "MF 77",
                         "7bis": "MF 88", "8": "MF 77", "9": "MF 01", "10": "MF 19",
                         "11": "MP 14", "12": "MF 67", "13": "MF 77", "14": "MP 14"]

    static func color(for line: String) -> Color {
        if let regional = RegionalRail.bundled.line(for: line) {
            return regional.color
        }
        if let metro = MetroMapGeometry.bundled.colors[line] {
            return metro
        }
        if let hexString = lineColors[line], let hex = Int(hexString, radix: 16) {
            return Color(red: Double(hex >> 16 & 255) / 255,
                         green: Double(hex >> 8 & 255) / 255,
                         blue: Double(hex & 255) / 255)
        }
        return accent
    }

    static func displayName(for line: String) -> String {
        guard AtlasTransport.mode(for: line) == .metro else { return line }
        return L10n.t(zh: "\(line) 号线", en: "Line \(line)", fr: "Ligne \(line)")
    }

    static func modelName(for line: String) -> String? {
        RegionalFleet.lines[line]?.model ?? models[line]
    }

    static func modeTitle(for line: String) -> String {
        switch AtlasTransport.mode(for: line) {
        case .metro: return L10n.t(zh: "巴黎地铁", en: "Paris Métro", fr: "Métro de Paris")
        case .rer: return L10n.t(zh: "RER 快铁", en: "RER Regional Rail", fr: "RER Île-de-France")
        case .tram: return L10n.t(zh: "Tramway 有轨电车", en: "Paris Tramway", fr: "Tramway")
        case .all: return L10n.t(zh: "巴黎轨道交通", en: "Paris Transit", fr: "Transports parisiens")
        }
    }
}

enum AtlasTime {
    static let parisTimeZone = TimeZone(identifier: "Europe/Paris")!

    static var parisCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = parisTimeZone
        return calendar
    }

    static func dayHeading(for dayStart: Date, now: Date = .now) -> String {
        let calendar = parisCalendar
        let today = calendar.startOfDay(for: now)
        let shortDate = dayStart.formatted(Date.FormatStyle().month(.defaultDigits).day(.defaultDigits).paris)
        if calendar.isDate(dayStart, inSameDayAs: today) {
            return L10n.t(zh: "今天 · \(shortDate)", en: "Today · \(shortDate)", fr: "Aujourd'hui · \(shortDate)")
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
           calendar.isDate(dayStart, inSameDayAs: yesterday) {
            return L10n.t(zh: "昨天 · \(shortDate)", en: "Yesterday · \(shortDate)", fr: "Hier · \(shortDate)")
        }
        if calendar.component(.year, from: dayStart) == calendar.component(.year, from: today) {
            let weekday = dayStart.formatted(Date.FormatStyle().weekday(.short).paris)
            return "\(shortDate) · \(weekday)"
        }
        return dayStart.formatted(Date.FormatStyle().year().month().day().paris)
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int((seconds / 60).rounded()))
        if totalMinutes < 60 {
            return L10n.t(zh: "\(totalMinutes) 分钟", en: "\(totalMinutes) min", fr: "\(totalMinutes) min")
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if minutes == 0 {
            return L10n.t(zh: "\(hours) 小时", en: "\(hours) h", fr: "\(hours) h")
        }
        return L10n.t(zh: "\(hours) 小时 \(minutes) 分", en: "\(hours) h \(minutes) m", fr: "\(hours) h \(minutes)")
    }
}

extension Date.FormatStyle {
    var paris: Self {
        var style = self
        style.timeZone = AtlasTime.parisTimeZone
        style.locale = L10n.locale
        return style
    }
}

private struct AtlasGlass: ViewModifier {
    let radius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        if opaque {
            content.background(AtlasStyle.canvas, in: shape)
                .overlay { shape.strokeBorder(AtlasStyle.muted.opacity(0.55)).allowsHitTesting(false) }
        } else {
            #if compiler(>=6.2) && canImport(FoundationModels)
            if #available(iOS 26, *) {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: shape)
                } else {
                    content.glassEffect(.regular, in: shape)
                }
            } else {
                fallback(content, shape: shape)
            }
            #else
            fallback(content, shape: shape)
            #endif
        }
    }

    private func fallback(_ content: Content, shape: RoundedRectangle) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
            }
    }
}

private struct AtlasCard: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .background(AtlasStyle.surface.opacity(0.86), in: shape)
            .overlay {
                shape.strokeBorder(AtlasStyle.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func atlasGlass(radius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(AtlasGlass(radius: radius, interactive: interactive))
    }

    func atlasCard(radius: CGFloat = 20) -> some View {
        modifier(AtlasCard(radius: radius))
    }
}

struct AtlasLineBadge: View {
    enum Style {
        case filled
        case outlined
    }

    let line: String
    var color: Color? = nil
    var style: Style = .filled

    @Environment(\.self) private var environment

    var body: some View {
        let resolvedColor = color ?? AtlasStyle.color(for: line)
        let components = resolvedColor.resolve(in: environment)
        let luminance = 0.2126 * components.linearRed + 0.7152 * components.linearGreen + 0.0722 * components.linearBlue

        Text(verbatim: line)
            .font(.caption2.bold())
            .monospacedDigit()
            .padding(.horizontal, 7)
            .frame(minWidth: 26, minHeight: 24)
            .foregroundStyle(style == .filled ? (luminance > 0.179 ? Color.black : Color.white) : .white)
            .background(style == .filled ? resolvedColor : resolvedColor.opacity(0.2), in: Capsule())
            .overlay {
                if style == .outlined {
                    Capsule().strokeBorder(resolvedColor, lineWidth: 1.5)
                }
            }
    }
}

struct AtlasTrainIcon: View {
    let line: String
    var color: Color? = nil

    var body: some View {
        let resolvedColor = color ?? AtlasStyle.color(for: line)
        if let fleet = RegionalFleet.lines[line] {
            RegionalTrainPortrait(line: line, color: resolvedColor, cab: fleet.cab)
        } else {
            AtlasTrainPortrait(line: line, color: resolvedColor)
        }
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
