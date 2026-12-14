import SwiftUI

enum AtlasLabelDensity: String, CaseIterable, Hashable {
    case auto
    case hubsOnly
    case hidden

    var title: String {
        switch self {
        case .auto: return L10n.t(zh: "智能显示", en: "Auto", fr: "Auto")
        case .hubsOnly: return L10n.t(zh: "仅主要枢纽", en: "Major Hubs", fr: "Pôles majeurs")
        case .hidden: return L10n.t(zh: "隐藏站名", en: "Hidden", fr: "Masqués")
        }
    }
}

enum AtlasDestination: Hashable {
    case segmentList(transport: AtlasTransport, line: String?)
    case lineDetail(String)
    case segmentDetail(SegmentKey)
    case ride(UUID)
}

final class AtlasRouter: ObservableObject {
    @Published var page: AtlasPage = .atlas
    @Published var atlasPath: [AtlasDestination] = []
    @Published var fleetPath: [AtlasDestination] = []
    @Published var insightsPath: [AtlasDestination] = []
    @Published var journalPath: [AtlasDestination] = []

    @Published var selectedLine: String?
    @Published var period: RidePeriod = .month
    @Published var transport: AtlasTransport = .metro
    @Published var highlightedSegment: SegmentKey?
    @Published var pendingMapSegment: SegmentKey?

    @Published var journalFilterPending = false
    @Published var presentsSettings = false
    @Published var presentsManualEntry = false
    @Published var manualEntryInitialLine: String?

    var isAtRootOfCurrentTab: Bool {
        switch page {
        case .atlas: return atlasPath.isEmpty
        case .fleet: return fleetPath.isEmpty
        case .insights: return insightsPath.isEmpty
        case .journal: return journalPath.isEmpty
        }
    }

    func selectTab(_ target: AtlasPage) {
        if page == target {
            popToRoot(of: target)
        } else {
            page = target
        }
    }

    func popToRoot(of target: AtlasPage) {
        switch target {
        case .atlas:
            atlasPath.removeAll()
        case .fleet:
            fleetPath.removeAll()
        case .insights:
            insightsPath.removeAll()
        case .journal:
            journalPath.removeAll()
        }
    }

    func openSegmentList(transport: AtlasTransport, line: String?) {
        page = .atlas
        atlasPath.append(.segmentList(transport: transport, line: line))
    }

    func openLineDetail(_ lineID: String) {
        page = .atlas
        atlasPath.append(.lineDetail(lineID))
    }

    func openLineOnMap(_ lineID: String, segment: SegmentKey? = nil) {
        let mode = AtlasTransport.mode(for: lineID)
        if transport != .all && transport != mode {
            transport = mode
        }
        selectedLine = lineID
        atlasPath.removeAll()
        if let segment {
            highlightedSegment = segment
            pendingMapSegment = segment
        }
        page = .atlas
    }

    func openJournal(pendingOnly: Bool = false) {
        journalFilterPending = pendingOnly
        journalPath.removeAll()
        page = .journal
    }

    func presentSettings() {
        presentsSettings = true
    }

    func presentManualEntry(line: String? = nil) {
        manualEntryInitialLine = line
        presentsManualEntry = true
    }
}
