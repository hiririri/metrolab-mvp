import SwiftUI

struct RegionalRideEntryView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    var initialLine: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var mode: AtlasTransport = .metro
    @State private var line: String?
    @State private var departure: String?
    @State private var destination: String?
    @State private var arrival = Date.now
    @State private var pickingRole: StationRole?
    @State private var saveFailed = false
    @State private var saveSuccessTrigger = 0

    private enum StationRole: Identifiable {
        case departure, destination
        var id: Int { self == .departure ? 0 : 1 }
        var title: String {
            self == .departure
                ? L10n.t(zh: "选择出发站", en: "Departure Station", fr: "Station de départ")
                : L10n.t(zh: "选择到达站", en: "Arrival Station", fr: "Station d'arrivée")
        }
    }

    private var availableLines: [String] {
        switch mode {
        case .metro:
            return MetroMapGeometry.bundled.lines.filter { !(catalogue.stationsByLine[$0]?.isEmpty ?? true) }
        case .rer:
            return RegionalRail.bundled.lines.filter { AtlasTransport.rer.includes($0.id) }.map(\.id)
        case .tram:
            return RegionalRail.bundled.lines.filter { AtlasTransport.tram.includes($0.id) }.map(\.id)
        case .all:
            return catalogue.lines
        }
    }

    var body: some View {
        let edges = line.map { target in model.network.edges.filter { $0.line == target } } ?? []
        let lineStations = stationsForSelectedLine()
        let validDepartureIDs = Set(edges.map(\.a))
        let validDestinationIDs = Set(edges.map(\.b))
        let departureStations = lineStations.filter { validDepartureIDs.contains($0.id) }
        let destinationStations = lineStations.filter { validDestinationIDs.contains($0.id) && $0.id != departure }

        let route = line.flatMap { selectedLine in
            departure.flatMap { start in
                destination.flatMap { end in
                    model.network.directRide(line: selectedLine, from: start, to: end, arrival: arrival)
                }
            }
        }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    modeSection
                    lineSelectionSection
                    stationSelectionSection(canSwap: departure != nil && destination != nil)

                    if departure != nil, destination != nil, route == nil {
                        Label(
                            L10n.t(
                                zh: "这两站之间没有可用的直达区间，请尝试调换方向或更换站点。",
                                en: "No direct path between these two stations. Try swapping direction or picking another stop.",
                                fr: "Aucun trajet direct entre ces stations. Essayez d'inverser le sens ou de changer d'arrêt."
                            ),
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.footnote)
                        .foregroundStyle(AtlasStyle.warning)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .atlasCard(radius: 14)
                    }

                    timeSection

                    if let route, let candidate = route.candidates.first, let selectedLine = line {
                        previewSection(route: route, candidate: candidate, lineID: selectedLine)
                    }
                }
                .padding(18)
            }
            .background(AtlasStyle.background.ignoresSafeArea())
            .navigationTitle(L10n.t(zh: "补记行程", en: "Log Ride", fr: "Ajouter un trajet"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t(zh: "取消", en: "Cancel", fr: "Annuler")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t(zh: "保存", en: "Save", fr: "Enregistrer")) {
                        saveRide()
                    }
                    .fontWeight(.semibold)
                    .disabled(route == nil)
                }
            }
            .sheet(item: $pickingRole) { role in
                StationSearchSheet(
                    title: role.title,
                    stations: role == .departure ? departureStations : destinationStations,
                    selectedID: role == .departure ? departure : destination
                ) { stationID in
                    if role == .departure {
                        departure = stationID
                        if destination == stationID { destination = nil }
                    } else {
                        destination = stationID
                    }
                }
            }
            .onAppear {
                configureInitialSelection()
            }
            .onChange(of: mode) { _, _ in
                if let currentLine = line, !availableLines.contains(currentLine) {
                    line = availableLines.first
                    departure = nil
                    destination = nil
                }
            }
            .onChange(of: line) { _, _ in
                departure = nil
                destination = nil
            }
            .sensoryFeedback(.success, trigger: saveSuccessTrigger)
            .alert(L10n.t(zh: "未能保存行程", en: "Could Not Save Ride", fr: "Échec de l'enregistrement"), isPresented: $saveFailed) {
                Button(L10n.t(zh: "好", en: "OK", fr: "OK"), role: .cancel) {}
            } message: {
                Text(model.storageError ?? L10n.t(zh: "请检查选中的线路和站点。", en: "Please check the selected line and stations.", fr: "Veuillez vérifier la ligne et les stations sélectionnées."))
            }
        }
    }

    private func configureInitialSelection() {
        if let initialLine {
            let detected = AtlasTransport.mode(for: initialLine)
            mode = detected
            line = initialLine
        } else if line == nil {
            line = availableLines.first
        }
    }

    private func stationsForSelectedLine() -> [Station] {
        guard let line else { return [] }
        if let cached = catalogue.stationsByLine[line], !cached.isEmpty {
            return cached
        }
        return (RegionalRail.bundled.line(for: line)?.stations ?? []).map {
            Station(id: $0.id, name: $0.name, lat: 0, lon: 0)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.t(zh: "交通方式", en: "TRANSIT MODE", fr: "MODE DE TRANSPORT"))
            Picker(L10n.t(zh: "交通方式", en: "Transit Mode", fr: "Mode de transport"), selection: $mode) {
                Text(AtlasTransport.metro.title).tag(AtlasTransport.metro)
                Text(AtlasTransport.rer.title).tag(AtlasTransport.rer)
                Text(AtlasTransport.tram.title).tag(AtlasTransport.tram)
            }
            .pickerStyle(.segmented)
        }
    }

    private var lineSelectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(L10n.t(zh: "选择线路", en: "LINE", fr: "LIGNE"))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(availableLines, id: \.self) { id in
                        let selected = line == id
                        let color = AtlasStyle.color(for: id)
                        Button {
                            line = id
                        } label: {
                            HStack(spacing: 6) {
                                AtlasLineBadge(line: id, color: color)
                                if selected, let modelName = AtlasStyle.modelName(for: id) {
                                    Text(modelName)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(AtlasStyle.muted)
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 42)
                            .background(selected ? color.opacity(0.22) : AtlasStyle.surface.opacity(0.86), in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(selected ? color : AtlasStyle.border, lineWidth: selected ? 1.5 : 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AtlasStyle.displayName(for: id))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func stationSelectionSection(canSwap: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionHeader(L10n.t(zh: "起终点", en: "STATIONS", fr: "STATIONS"))
                Spacer()
                if canSwap {
                    Button {
                        let oldDeparture = departure
                        departure = destination
                        destination = oldDeparture
                    } label: {
                        Label(L10n.t(zh: "互换方向", en: "Swap", fr: "Inverser"), systemImage: "arrow.up.arrow.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AtlasStyle.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(spacing: 0) {
                stationButton(
                    label: L10n.t(zh: "出发站", en: "From", fr: "Départ"),
                    value: departure.map(catalogue.stationName),
                    placeholder: L10n.t(zh: "选择出发站", en: "Choose departure", fr: "Choisir le départ"),
                    disabled: line == nil
                ) {
                    pickingRole = .departure
                }
                Divider().overlay(AtlasStyle.border)
                stationButton(
                    label: L10n.t(zh: "到达站", en: "To", fr: "Arrivée"),
                    value: destination.map(catalogue.stationName),
                    placeholder: L10n.t(zh: "选择到达站", en: "Choose arrival", fr: "Choisir l'arrivée"),
                    disabled: departure == nil
                ) {
                    pickingRole = .destination
                }
            }
            .atlasCard(radius: 18)
        }
    }

    private func stationButton(
        label: String,
        value: String?,
        placeholder: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(AtlasStyle.muted)
                    .frame(width: 60, alignment: .leading)
                Text(value ?? placeholder)
                    .font(.subheadline.weight(value == nil ? .regular : .semibold))
                    .foregroundStyle(value == nil ? AtlasStyle.muted.opacity(0.7) : .white)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AtlasStyle.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.t(zh: "到达时间（巴黎时间）", en: "ARRIVAL TIME (PARIS)", fr: "HEURE D'ARRIVÉE (PARIS)"))
            DatePicker(L10n.t(zh: "到达时间", en: "Arrival", fr: "Arrivée"), selection: $arrival, in: ...Date.now)
                .environment(\.timeZone, AtlasTime.parisTimeZone)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .atlasCard(radius: 16)
            Text(L10n.t(
                zh: "出发时间会根据时刻表自动估算。保存后沿途区间会立即点亮。",
                en: "Departure time is estimated from the timetable. Segments light up immediately after saving.",
                fr: "L'heure de départ est estimée selon les horaires. Les tronçons s'éclairent dès l'enregistrement."
            ))
            .font(.caption)
            .foregroundStyle(AtlasStyle.muted)
        }
    }

    private func previewSection(route: Ride, candidate: Candidate, lineID: String) -> some View {
        let duration = max(0, route.end.date.timeIntervalSince(route.start.date))
        let startStr = route.start.date.formatted(Date.FormatStyle().hour().minute().paris)
        let endStr = route.end.date.formatted(Date.FormatStyle().month(.defaultDigits).day(.defaultDigits).hour().minute().paris)
        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.t(zh: "路线预览", en: "ROUTE PREVIEW", fr: "APERÇU DU TRAJET"))
            RideTicketView(
                status: L10n.t(zh: "手动补记", en: "Manual Entry", fr: "Saisie manuelle"),
                date: L10n.t(
                    zh: "\(endStr)（约 \(startStr) 出发）",
                    en: "\(endStr) (est. dep. \(startStr))",
                    fr: "\(endStr) (dép. est. \(startStr))"
                ),
                route: catalogue.endpoints(candidate),
                itinerary: catalogue.itinerary(candidate),
                mode: AtlasTransport.mode(for: lineID),
                accentColor: AtlasStyle.color(for: lineID),
                metadata: "\(AtlasTime.durationText(duration)) · \(L10n.stops(candidate.stops.count))"
            )
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1)
            .foregroundStyle(AtlasStyle.muted)
            .accessibilityAddTraits(.isHeader)
    }

    private func saveRide() {
        guard let line, let departure, let destination else { return }
        if model.recordManualRide(line: line, from: departure, to: destination, arrival: arrival) {
            saveSuccessTrigger += 1
            dismiss()
        } else {
            saveFailed = true
        }
    }
}

private struct StationSearchSheet: View {
    let title: String
    let stations: [Station]
    let selectedID: String?
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [Station] {
        let needle = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard !needle.isEmpty else { return stations }
        return stations.filter {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(needle)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { station in
                Button {
                    onSelect(station.id)
                    dismiss()
                } label: {
                    HStack {
                        Text(station.name)
                            .foregroundStyle(.white)
                        Spacer()
                        if station.id == selectedID {
                            Image(systemName: "checkmark")
                                .foregroundStyle(AtlasStyle.accent)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(AtlasStyle.surface.opacity(0.86))
            }
            .scrollContentBackground(.hidden)
            .background(AtlasStyle.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: L10n.t(zh: "搜索站点名称", en: "Search station name", fr: "Rechercher une station")
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t(zh: "关闭", en: "Close", fr: "Fermer")) { dismiss() }
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
