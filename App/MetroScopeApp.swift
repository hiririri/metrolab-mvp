import SwiftUI

@main
struct MetroScopeApp: App {
    @StateObject private var model = Recorder()
    @Environment(\.scenePhase) private var scenePhase
    @State private var page = AtlasPage.atlas
    @State private var line: String?
    @State private var period = RidePeriod.month

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                ZStack {
                    tab(.atlas) { MetroMapView(model: model, line: $line, period: $period) }
                    tab(.fleet) { FleetView(model: model, period: $period, openLine: openLine) }
                    tab(.insights) { AtlasInsightsView(model: model, period: $period, openLine: openLine) }
                    tab(.journal) { RideHistoryView(model: model) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                AtlasTabBar(selection: $page, pending: model.entries.filter { $0.selectedIndex == nil }.count)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .layoutPriority(1)
            }
            .background {
                if page == .atlas {
                    AtlasStyle.mapBackground.ignoresSafeArea()
                } else {
                    AtlasStyle.canvas.ignoresSafeArea()
                }
            }
            .tint(AtlasStyle.accent)
            .preferredColorScheme(.dark)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.refreshPermissions() }
            }
        }
    }

    private func tab<Content: View>(_ tab: AtlasPage, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(root: content)
            .opacity(page == tab ? 1 : 0)
            .allowsHitTesting(page == tab)
            .accessibilityHidden(page != tab)
            .zIndex(page == tab ? 1 : 0)
    }

    private func openLine(_ id: String) {
        line = id
        page = .atlas
    }
}
