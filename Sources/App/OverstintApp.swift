import SwiftData
import SwiftUI

/// Root SwiftUI entry point configuring SwiftData persistence and the 4-tab Liquid Glass shell.
@main
struct OverstintApp: App {
    @State private var router = AppRouter()
    @State private var preferences = AppPreferences()
    @State private var shouldOpenAddVehicleOnSheetDismiss = false

    @Environment(\.scenePhase) private var scenePhase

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
            MediaAttachment.self,
            UserCircuit.self,
            UserCircuitLayout.self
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
                    DashboardView()
                }

                Tab("tab.garage", systemImage: AppTab.garage.systemImage, value: AppTab.garage) {
                    GarageListView()
                }

                Tab("tab.analytics", systemImage: AppTab.analytics.systemImage, value: AppTab.analytics) {
                    AnalyticsView()
                }

                Tab("tab.settings", systemImage: AppTab.settings.systemImage, value: AppTab.settings) {
                    SettingsBackupView()
                }
            }
            .sheet(isPresented: $router.isShowingAddVehicle) {
                AddVehicleWizardView()
            }
            .sheet(
                isPresented: $router.isShowingQuickOdometer,
                onDismiss: {
                    router.clearQuickOdometerContext()
                    if shouldOpenAddVehicleOnSheetDismiss {
                        shouldOpenAddVehicleOnSheetDismiss = false
                        router.isShowingAddVehicle = true
                    }
                }
            ) {
                QuickOdometerSheet(
                    preselectedVehicleID: router.quickOdometerPreselectedVehicleID,
                    onRequestAddVehicle: {
                        shouldOpenAddVehicleOnSheetDismiss = true
                        router.isShowingQuickOdometer = false
                    }
                )
            }
            .sheet(
                isPresented: $router.isShowingAddServiceLog,
                onDismiss: {
                    router.clearAddServiceLogContext()
                    if shouldOpenAddVehicleOnSheetDismiss {
                        shouldOpenAddVehicleOnSheetDismiss = false
                        router.isShowingAddVehicle = true
                    }
                }
            ) {
                AddServiceLogView(
                    preselectedVehicleID: router.serviceLogDraftPreselectedVehicleID,
                    initialCategory: router.serviceLogDraftCategory,
                    preselectedComponentIDs: router.serviceLogDraftPreselectedComponentIDs,
                    onRequestAddVehicle: {
                        shouldOpenAddVehicleOnSheetDismiss = true
                        router.isShowingAddServiceLog = false
                    }
                )
            }
            .modelContainer(sharedModelContainer)
            .environment(router)
            .environment(preferences)
            .task {
                await DeadlineMergeRunner.run(
                    in: sharedModelContainer.mainContext,
                    preferences: preferences,
                    language: L10n.activeAppLanguage()
                )
                await NotificationScheduler.rescheduleAll(
                    in: sharedModelContainer.mainContext,
                    preferences: preferences,
                    language: L10n.activeAppLanguage()
                )
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    NotificationScheduler.triggerReschedule(
                        in: sharedModelContainer.mainContext,
                        preferences: preferences,
                        language: L10n.activeAppLanguage()
                    )
                }
            }
        }
    }
}
