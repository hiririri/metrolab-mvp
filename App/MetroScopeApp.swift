import SwiftUI

@main
struct MetroScopeApp: App {
    @StateObject private var model: Recorder
    @StateObject private var catalogue: SegmentCatalogue
    @StateObject private var router = AtlasRouter()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        let recorder = Recorder()
        _model = StateObject(wrappedValue: recorder)
        _catalogue = StateObject(wrappedValue: SegmentCatalogue(network: recorder.network))
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottom) {
                ZStack {
                    tab(.atlas, path: $router.atlasPath) {
                        MetroMapView(model: model, catalogue: catalogue, router: router)
                    }
                    tab(.fleet, path: $router.fleetPath) {
                        FleetView(model: model, catalogue: catalogue, router: router)
                    }
                    tab(.insights, path: $router.insightsPath) {
                        AtlasInsightsView(model: model, catalogue: catalogue, router: router)
                    }
                    tab(.journal, path: $router.journalPath) {
                        RideHistoryView(model: model, catalogue: catalogue, router: router)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: router.page)

                if router.isAtRootOfCurrentTab {
                    AtlasTabBar(selection: router.page, pending: model.pendingCount) { target in
                        router.selectTab(target)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.84), value: router.isAtRootOfCurrentTab)
            .background {
                if router.page == .atlas {
                    AtlasStyle.mapBackground.ignoresSafeArea()
                } else {
                    AtlasStyle.canvas.ignoresSafeArea()
                }
            }
            .tint(AtlasStyle.accent)
            .preferredColorScheme(.dark)
            .sheet(isPresented: $router.presentsSettings) {
                NavigationStack {
                    RecordingSettingsView(model: model)
                }
            }
            .sheet(isPresented: $router.presentsManualEntry) {
                RegionalRideEntryView(model: model, catalogue: catalogue, initialLine: router.manualEntryInitialLine)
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
                .safeAreaPadding(.bottom, tab == .atlas ? 0 : (router.isAtRootOfCurrentTab ? 72 : 0))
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
