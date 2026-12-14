import SwiftUI

struct MapLayersSheet: View {
    @Binding var transport: AtlasTransport
    @Binding var visitedOnly: Bool
    @Binding var labelDensity: AtlasLabelDensity
    let countsByMode: [AtlasTransport: (visited: Int, total: Int)]
    let onResetCamera: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    modeSection
                    styleSection
                    labelSection
                    resetSection
                }
                .padding(20)
            }
            .background(AtlasStyle.background.ignoresSafeArea())
            .navigationTitle(L10n.t(zh: "地图图层", en: "Map Layers", fr: "Calques de la carte"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t(zh: "完成", en: "Done", fr: "Terminer")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.t(zh: "交通网络", en: "TRANSIT NETWORK", fr: "RÉSEAU"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(AtlasTransport.allCases, id: \.self) { mode in
                    let isSelected = transport == mode
                    let stat = countsByMode[mode] ?? (0, 0)
                    Button {
                        transport = mode
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: icon(for: mode))
                                    .foregroundStyle(isSelected ? AtlasStyle.accent : AtlasStyle.muted)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(AtlasStyle.accent)
                                }
                            }
                            Text(mode.title)
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(L10n.t(
                                zh: "已点亮 \(stat.visited) / \(stat.total) 条",
                                en: "\(stat.visited) / \(stat.total) lit",
                                fr: "\(stat.visited) / \(stat.total) éclairées"
                            ))
                            .font(.caption)
                            .foregroundStyle(AtlasStyle.muted)
                            .monospacedDigit()
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            (isSelected ? AtlasStyle.accent.opacity(0.14) : AtlasStyle.surface.opacity(0.86)),
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(isSelected ? AtlasStyle.accent.opacity(0.75) : AtlasStyle.border, lineWidth: isSelected ? 1.5 : 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var styleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.t(zh: "轨迹样式", en: "TRACK STYLE", fr: "STYLE DES TRACÉS"))
            VStack(spacing: 0) {
                styleOption(
                    title: L10n.t(zh: "乘坐频率刻度", en: "Ride Frequency Scale", fr: "Échelle de fréquence"),
                    subtitle: L10n.t(
                        zh: "1 次虚线 · 2–4 次哑光实线 · 5+ 次加粗双轨",
                        en: "1× dashed · 2–4× matte solid · 5+× bold double rail",
                        fr: "1× pointillé · 2–4× trait mat · 5+× double rail"
                    ),
                    selected: !visitedOnly
                ) {
                    visitedOnly = false
                }
                Divider().overlay(AtlasStyle.border)
                styleOption(
                    title: L10n.t(zh: "探索点亮模式", en: "Explorer Coverage", fr: "Mode exploration"),
                    subtitle: L10n.t(
                        zh: "统一标记所有乘坐过的区间，突出覆盖进度",
                        en: "Uniform highlight across all ridden segments",
                        fr: "Met en avant tous les tronçons parcourus"
                    ),
                    selected: visitedOnly
                ) {
                    visitedOnly = true
                }
            }
            .atlasCard(radius: 16)

            if !visitedOnly {
                HStack(spacing: 14) {
                    legendItem(L10n.t(zh: "0 次", en: "0×", fr: "0×"), count: 0)
                    legendItem(L10n.t(zh: "1 次", en: "1×", fr: "1×"), count: 1)
                    legendItem(L10n.t(zh: "2–4 次", en: "2–4×", fr: "2–4×"), count: 2)
                    legendItem(L10n.t(zh: "5+ 次", en: "5+×", fr: "5+×"), count: 5)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .atlasCard(radius: 14)
            }
        }
    }

    private func legendItem(_ title: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                let tone = count == 0 ? Color.secondary.opacity(0.6) : AtlasStyle.color(for: "1").opacity(count == 1 ? 0.8 : 0.95)
                context.stroke(
                    path,
                    with: .color(tone),
                    style: StrokeStyle(lineWidth: count >= 5 ? 4.5 : (count == 2 ? 3 : 2), lineCap: .round, dash: count == 1 ? [3.5, 2.5] : [])
                )
                if count >= 5 {
                    context.stroke(path, with: .color(AtlasStyle.ticketPaper.opacity(0.45)), lineWidth: 0.9)
                }
            }
            .frame(width: 18, height: 10)
            .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.caption2)
                .foregroundStyle(AtlasStyle.muted)
        }
    }

    private var labelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.t(zh: "站点标注", en: "STATION LABELS", fr: "NOMS DES STATIONS"))
            Picker(L10n.t(zh: "站点标注", en: "Station Labels", fr: "Noms des stations"), selection: $labelDensity) {
                ForEach(AtlasLabelDensity.allCases, id: \.self) { density in
                    Text(density.title).tag(density)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var resetSection: some View {
        Button {
            onResetCamera()
            dismiss()
        } label: {
            Label(
                L10n.t(zh: "复位地图缩放与视角", en: "Reset Map Zoom & View", fr: "Réinitialiser la vue"),
                systemImage: "scope"
            )
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(.white)
            .atlasCard(radius: 14)
        }
        .buttonStyle(.plain)
    }

    private func styleOption(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AtlasStyle.muted)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? AtlasStyle.accent : AtlasStyle.muted)
            }
            .padding(14)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1)
            .foregroundStyle(AtlasStyle.muted)
            .accessibilityAddTraits(.isHeader)
    }

    private func icon(for mode: AtlasTransport) -> String {
        switch mode {
        case .metro: return "m.circle"
        case .rer: return "tram.fill"
        case .tram: return "lightrail"
        case .all: return "map"
        }
    }
}
