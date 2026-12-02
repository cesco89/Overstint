import SwiftData
import SwiftUI

/// Root SwiftUI entry point configuring SwiftData persistence and the 4-tab Liquid Glass shell.
@main
struct OverstintApp: App {
    @State private var router = AppRouter()

    private let sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Vehicle.self,
            OdometerLog.self,
            MaintenanceComponent.self,
            DocumentDeadline.self,
            ServiceLog.self,
            TrackDay.self,
            TrackSession.self,
            VehicleSetup.self,
            TrackChecklist.self,
            ChecklistItem.self,
            MediaAttachment.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            TabView(selection: $router.selectedTab) {
                Tab("tab.dashboard", systemImage: AppTab.dashboard.systemImage, value: AppTab.dashboard) {
                    placeholderScreen(
                        tab: .dashboard,
                        navTitle: "tab.dashboard",
                        title: "placeholder.dashboard.title",
                        subtitle: "placeholder.dashboard.subtitle"
                    )
                }

                Tab("tab.garage", systemImage: AppTab.garage.systemImage, value: AppTab.garage) {
                    placeholderScreen(
                        tab: .garage,
                        navTitle: "tab.garage",
                        title: "placeholder.garage.title",
                        subtitle: "placeholder.garage.subtitle"
                    )
                }

                Tab("tab.analytics", systemImage: AppTab.analytics.systemImage, value: AppTab.analytics) {
                    placeholderScreen(
                        tab: .analytics,
                        navTitle: "tab.analytics",
                        title: "placeholder.analytics.title",
                        subtitle: "placeholder.analytics.subtitle"
                    )
                }

                Tab("tab.settings", systemImage: AppTab.settings.systemImage, value: AppTab.settings) {
                    placeholderScreen(
                        tab: .settings,
                        navTitle: "tab.settings",
                        title: "placeholder.settings.title",
                        subtitle: "placeholder.settings.subtitle"
                    )
                }
            }
            .modelContainer(sharedModelContainer)
            .environment(router)
        }
    }

    @ViewBuilder
    private func placeholderScreen(
        tab: AppTab,
        navTitle: LocalizedStringKey,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey
    ) -> some View {
        NavigationStack {
            ContentUnavailableView(
                title,
                systemImage: tab.systemImage,
                description: Text(subtitle)
            )
            .navigationTitle(navTitle)
        }
    }
}
