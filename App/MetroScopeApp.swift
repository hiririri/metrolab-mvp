import SwiftUI

@main
struct MetroScopeApp: App {
    @StateObject private var model: Recorder
    @StateObject private var catalogue: SegmentCatalogue
    @StateObject private var router = AtlasRouter()
    @State private var mountedTabs: Set<AtlasPage> = [.atlas]
    @AppStorage(L10n.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let recorder = Recorder()
        _model = StateObject(wrappedValue: recorder)
        _catalogue = StateObject(wrappedValue: SegmentCatalogue(network: recorder.network))
    }

    private var activeLanguage: ResolvedLanguage {
        (AppLanguage(rawValue: appLanguageRaw) ?? .system).resolved
    }

    var body: some Scene {
        WindowGroup {
            let language = activeLanguage
            ZStack {
                tab(.atlas, path: $router.atlasPath) {
                    MetroMapView(model: model, catalogue: catalogue, router: router)
                }
                if mountedTabs.contains(.fleet) {
                    tab(.fleet, path: $router.fleetPath) {
                        FleetView(model: model, catalogue: catalogue, router: router)
                    }
                }
                if mountedTabs.contains(.insights) {
                    tab(.insights, path: $router.insightsPath) {
                        AtlasInsightsView(model: model, catalogue: catalogue, router: router)
                    }
                }
                if mountedTabs.contains(.journal) {
                    tab(.journal, path: $router.journalPath) {
                        RideHistoryView(model: model, catalogue: catalogue, router: router)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if router.isAtRootOfCurrentTab {
                    AtlasTabBar(selection: router.page, pending: model.pendingCount) { target in
                        mountedTabs.insert(target)
                        router.selectTab(target)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
                }
            }
            .background {
                if router.page == .atlas {
                    AtlasStyle.mapBackground.ignoresSafeArea()
                } else {
                    AtlasStyle.canvas.ignoresSafeArea()
                }
            }
            .tint(AtlasStyle.accent)
            .preferredColorScheme(.dark)
            .environment(\.locale, language.locale)
            .environment(\.atlasLanguage, language)
            .sheet(isPresented: $router.presentsSettings) {
                NavigationStack {
                    RecordingSettingsView(model: model)
                }
                .environment(\.locale, language.locale)
                .environment(\.atlasLanguage, language)
            }
            .sheet(isPresented: $router.presentsManualEntry) {
                RegionalRideEntryView(model: model, catalogue: catalogue, initialLine: router.manualEntryInitialLine)
                    .environment(\.locale, language.locale)
                    .environment(\.atlasLanguage, language)
            }
            .onChange(of: router.page) { _, next in
                mountedTabs.insert(next)
            }
            .onChange(of: appLanguageRaw) { _, _ in
                model.refreshPermissions()
                router.objectWillChange.send()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.refreshPermissions() }
            }
        }
    }

    private func tab<Content: View>(
        _ tab: AtlasPage,
        path: Binding<[AtlasDestination]>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack(path: path) {
            content()
                .safeAreaPadding(.bottom, tab == .atlas ? 0 : (router.isAtRootOfCurrentTab ? 74 : 0))
                .navigationDestination(for: AtlasDestination.self) { destination in
                    destinationView(destination)
                }
        }
        .opacity(router.page == tab ? 1 : 0)
        .allowsHitTesting(router.page == tab)
        .accessibilityHidden(router.page != tab)
        .zIndex(router.page == tab ? 1 : 0)
    }

    @ViewBuilder
    private func destinationView(_ destination: AtlasDestination) -> some View {
        switch destination {
        case .segmentList(let transport, let line):
            SegmentListView(
                model: model,
                catalogue: catalogue,
                router: router,
                transport: transport,
                initialLine: line
            )
        case .lineDetail(let lineID):
            LineDetailView(
                model: model,
                catalogue: catalogue,
                router: router,
                lineID: lineID
            )
        case .segmentDetail(let key):
            SegmentDetailView(
                key: key,
                model: model,
                catalogue: catalogue,
                router: router
            )
        case .ride(let id):
            RideDetailView(
                model: model,
                catalogue: catalogue,
                router: router,
                id: id
            )
        }
    }
}
