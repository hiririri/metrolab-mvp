import SwiftUI

private extension RideEntry {
    var statusLabel: String {
        if selectedIndex == nil {
            return L10n.t(zh: "待确认", en: "Pending", fr: "À confirmer")
        }
        return userConfirmed
            ? L10n.t(zh: "已确认", en: "Confirmed", fr: "Confirmé")
            : L10n.t(zh: "已自动记入", en: "Auto-logged", fr: "Enregistré auto")
    }

    var displayedRoute: Candidate? {
        selectedIndex.flatMap { ride.candidates.indices.contains($0) ? ride.candidates[$0] : nil }
            ?? ride.candidates.first
    }

    var primaryMode: AtlasTransport {
        guard let line = displayedRoute?.lines.first else { return .metro }
        return AtlasTransport.mode(for: line)
    }
}

struct RideHistoryView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter

    private enum JournalFilter: String, CaseIterable {
        case all
        case pending
        case metro
        case rer
        case tram

        var title: String {
            switch self {
            case .all: return L10n.t(zh: "全部", en: "All", fr: "Tous")
            case .pending: return L10n.t(zh: "待确认", en: "Pending", fr: "À confirmer")
            case .metro: return L10n.t(zh: "地铁", en: "Metro", fr: "Métro")
            case .rer: return "RER"
            case .tram: return "Tramway"
            }
        }
    }

    @State private var filter: JournalFilter = .all
    @State private var searchQuery = ""
    @State private var confirmFeedback = 0
    @State private var pendingDeletion: RideEntry?
    @State private var saveFailed = false

    var body: some View {
        let sorted = model.entries.sorted { $0.ride.end.date > $1.ride.end.date }
        let filtered = applyFilters(to: sorted)
        let pending = filtered.filter { $0.selectedIndex == nil }
        let confirmed = filtered.filter { $0.selectedIndex != nil }
        let groups = Dictionary(grouping: confirmed) {
            AtlasTime.parisCalendar.startOfDay(for: $0.ride.end.date)
        }
        let totalPendingCount = sorted.filter { $0.selectedIndex == nil }.count

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !sorted.isEmpty {
                    filterBar(pendingCount: totalPendingCount)
                        .padding(.top, 6)
                        .padding(.bottom, 8)
                }

                if !pending.isEmpty {
                    Section {
                        ForEach(pending) { entry in
                            row(entry)
                        }
                    } header: {
                        sectionHeading(
                            L10n.t(zh: "待确认 · \(pending.count)", en: "PENDING · \(pending.count)", fr: "À CONFIRMER · \(pending.count)"),
                            color: AtlasStyle.accent
                        )
                    }
                }

                ForEach(groups.keys.sorted(by: >), id: \.self) { date in
                    Section {
                        ForEach(groups[date] ?? []) { entry in
                            row(entry)
                        }
                    } header: {
                        sectionHeading(AtlasTime.dayHeading(for: date))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { AtlasStyle.background.ignoresSafeArea() }
        .navigationTitle(L10n.t(zh: "行程", en: "Journal", fr: "Trajets"))
        .searchable(text: $searchQuery, prompt: L10n.t(zh: "搜索站名或线路", en: "Search stations or lines", fr: "Rechercher station ou ligne"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.t(zh: "补记行程", en: "Log Ride", fr: "Ajouter"), systemImage: "plus") {
                    router.presentManualEntry()
                }
            }
        }
        .sensoryFeedback(.success, trigger: confirmFeedback)
        .onAppear {
            applyRouterPendingIntent()
        }
        .onChange(of: router.journalFilterPending) { _, _ in
            applyRouterPendingIntent()
        }
        .confirmationDialog(
            L10n.t(zh: "删除这条行程？", en: "Delete this ride?", fr: "Supprimer ce trajet ?"),
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.t(zh: "删除行程", en: "Delete Ride", fr: "Supprimer"), role: .destructive) {
                if let target = pendingDeletion {
                    if !model.delete(target.id) {
                        saveFailed = true
                    }
                    pendingDeletion = nil
                }
            }
        } message: {
            Text(L10n.t(
                zh: "对应区间的乘坐次数也会同步更新。",
                en: "Segment counts will update accordingly.",
                fr: "Les compteurs des tronçons seront mis à jour."
            ))
        }
        .alert(L10n.t(zh: "未能保存更改", en: "Could Not Save Changes", fr: "Échec de l'enregistrement"), isPresented: $saveFailed) {
            Button(L10n.t(zh: "好", en: "OK", fr: "OK"), role: .cancel) {}
        } message: {
            Text(model.storageError ?? L10n.t(zh: "请稍后再试。", en: "Please try again later.", fr: "Veuillez réessayer plus tard."))
        }
        .overlay {
            if sorted.isEmpty {
                ContentUnavailableView {
                    Label(L10n.t(zh: "还没有行程", en: "No Rides Yet", fr: "Aucun trajet"), systemImage: "tram")
                        .symbolVariant(.none)
                        .foregroundStyle(AtlasStyle.accent)
                } description: {
                    Text(model.recording
                        ? L10n.t(zh: "已开启记录，识别到的行程会显示在这里。", en: "Recording is active. Detected rides will appear here.", fr: "L'enregistrement est actif. Les trajets détectés apparaîtront ici.")
                        : L10n.t(zh: "开启自动记录，或手动补记一段巴黎轨道交通行程。", en: "Enable auto-recording or manually log a Paris transit ride.", fr: "Activez le suivi auto ou ajoutez un trajet manuellement."))
                } actions: {
                    HStack(spacing: 10) {
                        if !model.recording {
                            Button(L10n.t(zh: "开启记录", en: "Enable Recording", fr: "Activer le suivi")) {
                                router.presentSettings()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AtlasStyle.accent)
                            .foregroundStyle(AtlasStyle.canvas)
                        }
                        Button(L10n.t(zh: "手动补记", en: "Log Ride", fr: "Ajouter")) {
                            router.presentManualEntry()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else if filtered.isEmpty {
                if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView {
                        Label(
                            L10n.t(zh: "此筛选下暂无行程", en: "No Matching Rides", fr: "Aucun trajet correspondant"),
                            systemImage: "line.3.horizontal.decrease.circle"
                        )
                    } description: {
                        Text(L10n.t(zh: "切换筛选条件可查看其他行程。", en: "Switch filters to view other rides.", fr: "Changez le filtre pour voir d'autres trajets."))
                    } actions: {
                        Button(L10n.t(zh: "查看全部行程", en: "Show All Rides", fr: "Voir tous les trajets")) {
                            filter = .all
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AtlasStyle.accent)
                        .foregroundStyle(AtlasStyle.canvas)
                    }
                }
            }
        }
    }

    private func applyRouterPendingIntent() {
        if router.journalFilterPending {
            filter = .pending
            router.journalFilterPending = false
        }
    }

    private func applyFilters(to entries: [RideEntry]) -> [RideEntry] {
        let needle = searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        return entries.filter { entry in
            switch filter {
            case .all: break
            case .pending: guard entry.selectedIndex == nil else { return false }
            case .metro: guard entry.displayedRoute?.lines.contains(where: { AtlasTransport.mode(for: $0) == .metro }) == true else { return false }
            case .rer: guard entry.displayedRoute?.lines.contains(where: { AtlasTransport.mode(for: $0) == .rer }) == true else { return false }
            case .tram: guard entry.displayedRoute?.lines.contains(where: { AtlasTransport.mode(for: $0) == .tram }) == true else { return false }
            }
            guard !needle.isEmpty else { return true }
            let route = entry.displayedRoute
            let searchableParts = (route?.stops.map(catalogue.stationName) ?? [])
                + (route?.lines.map(AtlasStyle.displayName(for:)) ?? [])
                + (route?.lines ?? [])
            return searchableParts.contains {
                $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(needle)
            }
        }
    }

    private func filterBar(pendingCount: Int) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(JournalFilter.allCases, id: \.self) { option in
                    let selected = filter == option
                    let label = option == .pending && pendingCount > 0
                        ? "\(option.title) (\(pendingCount))"
                        : option.title
                    Button {
                        filter = option
                    } label: {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 13)
                            .frame(minHeight: 34)
                            .foregroundStyle(selected ? AtlasStyle.canvas : (option == .pending && pendingCount > 0 ? AtlasStyle.accent : .white))
                            .background(selected ? AtlasStyle.accent : AtlasStyle.surface.opacity(0.86), in: Capsule())
                            .overlay {
                                if !selected {
                                    Capsule().strokeBorder(
                                        option == .pending && pendingCount > 0 ? AtlasStyle.accent.opacity(0.45) : AtlasStyle.border,
                                        lineWidth: 1
                                    )
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func sectionHeading(_ title: String, color: Color = AtlasStyle.muted) -> some View {
        Text(title)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 20)
            .padding(.bottom, 8)
    }

    private func row(_ entry: RideEntry) -> some View {
        let route = entry.displayedRoute
        let distinctLines = orderedDistinctLines(for: route)
        let isPending = entry.selectedIndex == nil
        let duration = max(0, entry.ride.end.date.timeIntervalSince(entry.ride.start.date))
        let startTime = entry.ride.start.date.formatted(Date.FormatStyle().hour().minute().paris)
        let endTime = entry.ride.end.date.formatted(Date.FormatStyle().hour().minute().paris)

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                NavigationLink(value: AtlasDestination.ride(entry.id)) {
                    HStack(alignment: .center, spacing: 12) {
                        lineLeadingBadge(distinctLines)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(route.map(catalogue.endpoints) ?? L10n.t(zh: "未识别出路线", en: "Unrecognized route", fr: "Trajet non reconnu"))
                                .font(.system(.headline, design: .serif))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)

                            if let route {
                                Text(catalogue.itinerary(route))
                                    .font(.subheadline)
                                    .foregroundStyle(AtlasStyle.muted)
                                    .lineLimit(1)
                            }

                            HStack(spacing: 6) {
                                Text("\(startTime)–\(endTime)")
                                    .font(.system(.footnote, design: .monospaced))
                                    .foregroundStyle(AtlasStyle.muted)
                                Text("·")
                                    .foregroundStyle(AtlasStyle.muted)
                                Text(AtlasTime.durationText(duration))
                                    .font(.footnote)
                                    .foregroundStyle(AtlasStyle.muted)
                                if let stopCount = route?.stops.count, stopCount >= 2 {
                                    Text("· \(L10n.stops(stopCount))")
                                        .font(.footnote)
                                        .foregroundStyle(AtlasStyle.muted)
                                }
                            }

                            HStack(spacing: 6) {
                                Text(entry.statusLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(isPending ? AtlasStyle.canvas : AtlasStyle.muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        isPending ? AtlasStyle.accent : Color.white.opacity(0.08),
                                        in: Capsule()
                                    )
                                if isPending && entry.ride.candidates.count > 1 {
                                    Text(L10n.t(
                                        zh: "\(entry.ride.candidates.count) 条候选路线",
                                        en: "\(entry.ride.candidates.count) route options",
                                        fr: "\(entry.ride.candidates.count) itinéraires possibles"
                                    ))
                                    .font(.caption2)
                                    .foregroundStyle(AtlasStyle.accent)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if !(isPending && entry.ride.candidates.count == 1) {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(AtlasStyle.muted)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isPending && entry.ride.candidates.count == 1 {
                    Button(L10n.t(zh: "确认", en: "Confirm", fr: "Valider")) {
                        if model.confirmDefault(entry.id) {
                            confirmFeedback += 1
                        } else {
                            saveFailed = true
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AtlasStyle.canvas)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(AtlasStyle.accent, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t(zh: "快速确认此行程", en: "Confirm this ride", fr: "Confirmer ce trajet"))
                }
            }
            .padding(.vertical, 14)
            .frame(minHeight: 56)
            .contextMenu {
                if isPending && !entry.ride.candidates.isEmpty {
                    Button(L10n.t(zh: "快速确认首选路线", en: "Confirm Top Route", fr: "Valider le premier itinéraire"), systemImage: "checkmark.circle") {
                        if model.confirmDefault(entry.id) {
                            confirmFeedback += 1
                        } else {
                            saveFailed = true
                        }
                    }
                }
                if let primaryLine = distinctLines.first {
                    let lineName = AtlasStyle.displayName(for: primaryLine)
                    Button(L10n.t(zh: "在地图中查看 \(lineName)", en: "View \(lineName) on Map", fr: "Voir \(lineName) sur le plan"), systemImage: "map") {
                        router.openLineOnMap(primaryLine)
                    }
                }
                Button(L10n.t(zh: "删除行程", en: "Delete Ride", fr: "Supprimer"), systemImage: "trash", role: .destructive) {
                    pendingDeletion = entry
                }
            }

            Rectangle()
                .fill(AtlasStyle.muted.opacity(0.2))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func lineLeadingBadge(_ lines: [String]) -> some View {
        if lines.isEmpty {
            Image(systemName: "tram")
                .foregroundStyle(AtlasStyle.muted)
                .frame(width: 32, height: 32)
        } else if lines.count == 1, let first = lines.first {
            AtlasLineBadge(line: first, style: .outlined)
        } else {
            VStack(spacing: 3) {
                AtlasLineBadge(line: lines[0], style: .outlined)
                AtlasLineBadge(line: lines[1], style: .outlined)
            }
        }
    }

    private func orderedDistinctLines(for candidate: Candidate?) -> [String] {
        guard let candidate else { return [] }
        var seen = Set<String>()
        return candidate.lines.filter { seen.insert($0).inserted }
    }
}

struct RideDetailView: View {
    @ObservedObject var model: Recorder
    @ObservedObject var catalogue: SegmentCatalogue
    @ObservedObject var router: AtlasRouter
    let id: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var choice: Int?
    @State private var deleting = false
    @State private var saveFailed = false
    @State private var confirmTrigger = 0

    var body: some View {
        ScrollView {
            if let entry = model.entries.first(where: { $0.id == id }) {
                let previewRoute = selectedCandidate(for: entry)
                let primaryLine = previewRoute?.lines.first
                let duration = max(0, entry.ride.end.date.timeIntervalSince(entry.ride.start.date))
                let startText = entry.ride.start.date.formatted(Date.FormatStyle().hour().minute().paris)
                let endText = entry.ride.end.date.formatted(Date.FormatStyle().month(.defaultDigits).day(.defaultDigits).hour().minute().paris)
                let metadata = previewRoute.map { "\(AtlasTime.durationText(duration)) · \(L10n.stops($0.stops.count))" } ?? AtlasTime.durationText(duration)

                VStack(alignment: .leading, spacing: 20) {
                    RideTicketView(
                        status: entry.statusLabel,
                        date: L10n.t(
                            zh: "\(endText)（\(startText) 出发）",
                            en: "\(endText) (dep. \(startText))",
                            fr: "\(endText) (dép. \(startText))"
                        ),
                        route: previewRoute.map(catalogue.endpoints) ?? L10n.t(zh: "未识别出路线", en: "Unrecognized route", fr: "Trajet non reconnu"),
                        itinerary: previewRoute.map(catalogue.itinerary),
                        mode: primaryLine.map(AtlasTransport.mode(for:)) ?? .metro,
                        accentColor: primaryLine.map(AtlasStyle.color(for:)),
                        metadata: metadata
                    )

                    if let previewRoute, !previewRoute.stops.isEmpty {
                        stopTimelineCard(previewRoute)
                    }

                    if let primaryLine {
                        let lineName = AtlasStyle.displayName(for: primaryLine)
                        HStack(spacing: 10) {
                            Button {
                                router.openLineOnMap(primaryLine)
                            } label: {
                                Label(L10n.t(zh: "在地图查看 \(lineName)", en: "Show \(lineName)", fr: "Voir \(lineName)"), systemImage: "map")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(.white)
                                    .atlasCard(radius: 14)
                            }
                            .buttonStyle(.plain)

                            NavigationLink(value: AtlasDestination.lineDetail(primaryLine)) {
                                Label(L10n.t(zh: "线路详情", en: "Line", fr: "Ligne"), systemImage: "tram")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .foregroundStyle(AtlasStyle.accent)
                                    .atlasCard(radius: 14)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    candidatesSection(entry)

                    VStack(spacing: 10) {
                        if !entry.ride.candidates.isEmpty {
                            Button(action: confirmRoute) {
                                Text(entry.selectedIndex == nil
                                    ? L10n.t(zh: "确认此路线", en: "Confirm Route", fr: "Confirmer cet itinéraire")
                                    : L10n.t(zh: "更新所选路线", en: "Update Route", fr: "Mettre à jour"))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(AtlasStyle.accent)
                            .foregroundStyle(AtlasStyle.canvas)
                            .disabled(choice == nil || choice == entry.selectedIndex)
                        }

                        Button(role: .destructive) {
                            deleting = true
                        } label: {
                            Text(L10n.t(zh: "删除行程", en: "Delete Ride", fr: "Supprimer le trajet"))
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .confirmationDialog(
                            L10n.t(zh: "删除这条行程？", en: "Delete this ride?", fr: "Supprimer ce trajet ?"),
                            isPresented: $deleting,
                            titleVisibility: .visible
                        ) {
                            Button(L10n.t(zh: "删除行程", en: "Delete Ride", fr: "Supprimer"), role: .destructive) {
                                if model.delete(id) { dismiss() }
                                else { saveFailed = true }
                            }
                        } message: {
                            Text(L10n.t(
                                zh: "对应区间的乘坐次数也会同步更新。",
                                en: "Segment counts will update accordingly.",
                                fr: "Les compteurs des tronçons seront mis à jour."
                            ))
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    L10n.t(zh: "行程不存在或已删除", en: "Ride Not Found", fr: "Trajet introuvable"),
                    systemImage: "tram"
                )
                .padding(.top, 60)
            }
        }
        .background { AtlasStyle.background.ignoresSafeArea() }
        .onAppear {
            if let entry = model.entries.first(where: { $0.id == id }) {
                if let existing = entry.selectedIndex {
                    choice = existing
                } else if !entry.ride.candidates.isEmpty {
                    choice = 0
                }
            }
        }
        .sensoryFeedback(.success, trigger: confirmTrigger)
        .navigationTitle(L10n.t(zh: "行程详情", en: "Ride Details", fr: "Détail du trajet"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(L10n.t(zh: "未能保存更改", en: "Could Not Save Changes", fr: "Échec de l'enregistrement"), isPresented: $saveFailed) {
            Button(L10n.t(zh: "好", en: "OK", fr: "OK"), role: .cancel) {}
        } message: {
            Text(model.storageError ?? L10n.t(zh: "请稍后再试。", en: "Please try again later.", fr: "Veuillez réessayer plus tard."))
        }
    }

    private func selectedCandidate(for entry: RideEntry) -> Candidate? {
        if let choice, entry.ride.candidates.indices.contains(choice) {
            return entry.ride.candidates[choice]
        }
        return entry.displayedRoute
    }

    private func stopTimelineCard(_ candidate: Candidate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t(zh: "停靠站点", en: "STOPS", fr: "ARRÊTS"))
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(AtlasStyle.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(L10n.t(
                    zh: "共 \(candidate.stops.count) 站",
                    en: L10n.stops(candidate.stops.count),
                    fr: L10n.stops(candidate.stops.count)
                ))
                .font(.caption.monospacedDigit())
                .foregroundStyle(AtlasStyle.muted)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(candidate.stops.indices, id: \.self) { index in
                    let stopID = candidate.stops[index]
                    let isFirst = index == 0
                    let isLast = index == candidate.stops.count - 1
                    let incomingLine = index > 0 && candidate.lines.indices.contains(index - 1) ? candidate.lines[index - 1] : nil
                    let outgoingLine = candidate.lines.indices.contains(index) ? candidate.lines[index] : nil
                    let isTransfer = incomingLine != nil && outgoingLine != nil && incomingLine != outgoingLine
                    let dotColor = AtlasStyle.color(for: outgoingLine ?? incomingLine ?? "")

                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(incomingLine.map(AtlasStyle.color(for:)) ?? .clear)
                                .frame(width: 3, height: 10)
                            Circle()
                                .fill(isFirst || isLast || isTransfer ? dotColor : AtlasStyle.canvas)
                                .frame(width: isFirst || isLast || isTransfer ? 12 : 8, height: isFirst || isLast || isTransfer ? 12 : 8)
                                .overlay {
                                    Circle().strokeBorder(
                                        isFirst || isLast || isTransfer ? Color.white : dotColor,
                                        lineWidth: 2
                                    )
                                }
                            Rectangle()
                                .fill(outgoingLine.map(AtlasStyle.color(for:)) ?? .clear)
                                .frame(width: 3, height: isLast ? 4 : (isTransfer ? 26 : 16))
                        }
                        .frame(width: 14)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(catalogue.stationName(stopID))
                                    .font(isFirst || isLast || isTransfer ? .subheadline.weight(.semibold) : .footnote)
                                    .foregroundStyle(isFirst || isLast || isTransfer ? .white : AtlasStyle.muted)
                                if isFirst {
                                    Text(L10n.t(zh: "上车", en: "Board", fr: "Départ"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AtlasStyle.accent)
                                } else if isLast {
                                    Text(L10n.t(zh: "下车", en: "Alight", fr: "Arrivée"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AtlasStyle.accent)
                                }
                            }
                            if isTransfer, let nextLine = outgoingLine {
                                let nextName = AtlasStyle.displayName(for: nextLine)
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.triangle.swap")
                                        .font(.caption2)
                                    Text(L10n.t(zh: "换乘 \(nextName)", en: "Transfer to \(nextName)", fr: "Corresp. \(nextName)"))
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(AtlasStyle.color(for: nextLine))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AtlasStyle.color(for: nextLine).opacity(0.14), in: Capsule())
                            }
                        }
                        .padding(.top, 2)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(16)
        .atlasCard(radius: 20)
    }

    private func candidatesSection(_ entry: RideEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(entry.ride.candidates.count > 1
                ? L10n.t(zh: "候选路线（点按切换预览）", en: "CANDIDATE ROUTES (TAP TO PREVIEW)", fr: "ITINÉRAIRES POSSIBLES (TOUCHER POUR APERÇU)")
                : L10n.t(zh: "识别路线", en: "MATCHED ROUTE", fr: "ITINÉRAIRE RECONNU"))
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .tracking(1)
                .foregroundStyle(AtlasStyle.muted)
                .accessibilityAddTraits(.isHeader)

            if entry.ride.candidates.isEmpty {
                Text(L10n.t(
                    zh: "未识别出路线，你可以删除此记录或手动补记。",
                    en: "No route matched. You can delete this entry or log it manually.",
                    fr: "Aucun itinéraire identifié. Supprimez cette entrée ou saisissez-la manuellement."
                ))
                .font(.subheadline)
                .foregroundStyle(AtlasStyle.muted)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .atlasCard(radius: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(entry.ride.candidates.indices, id: \.self) { index in
                        let candidate = entry.ride.candidates[index]
                        let isSelected = choice == index
                        HStack(spacing: 12) {
                            Button {
                                choice = index
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(catalogue.endpoints(candidate))
                                        .font(.system(.headline, design: .serif))
                                        .foregroundStyle(.white)
                                    Text("\(catalogue.itinerary(candidate)) · \(L10n.stops(candidate.stops.count))")
                                        .font(.subheadline)
                                        .foregroundStyle(AtlasStyle.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityHint(L10n.t(zh: "预览沿途站点", en: "Preview stops", fr: "Aperçu des arrêts"))

                            if entry.selectedIndex == index {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(AtlasStyle.accent)
                                    .accessibilityLabel(entry.statusLabel)
                            } else {
                                Button(entry.selectedIndex == nil
                                    ? L10n.t(zh: "确认", en: "Confirm", fr: "Valider")
                                    : L10n.t(zh: "改选", en: "Select", fr: "Choisir")) {
                                    saveRoute(index)
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AtlasStyle.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel(L10n.t(
                                    zh: "确认 \(catalogue.itinerary(candidate))",
                                    en: "Confirm \(catalogue.itinerary(candidate))",
                                    fr: "Valider \(catalogue.itinerary(candidate))"
                                ))
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(isSelected ? AtlasStyle.accent.opacity(0.1) : .clear)
                        if index < entry.ride.candidates.count - 1 {
                            Divider().overlay(AtlasStyle.border)
                        }
                    }
                }
                .atlasCard(radius: 18)
            }
        }
    }

    private func confirmRoute() {
        guard let choice else { return }
        saveRoute(choice)
    }

    private func saveRoute(_ index: Int) {
        if model.confirm(id, candidate: index) {
            confirmTrigger += 1
            dismiss()
        } else {
            saveFailed = true
        }
    }
}
