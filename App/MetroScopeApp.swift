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
            VStack(spacing: 0) {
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

                if router.isAtRootOfCurrentTab {
                    AtlasTabBar(selection: router.page, pending: model.pendingCount) { target in
                        router.selectTab(target)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .layoutPriority(1)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: router.isAtRootOfCurrentTab)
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
