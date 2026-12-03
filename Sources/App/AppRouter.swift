import Foundation
import Observation

/// Top-level navigation tabs in Overstint.
enum AppTab: String, CaseIterable, Sendable, Hashable, Identifiable {
    case dashboard
    case garage
    case analytics
    case settings

    var id: Self { self }

    /// Localization key in `Localizable.xcstrings` for the tab title.
    var localizationKey: String {
        switch self {
        case .dashboard: "tab.dashboard"
        case .garage: "tab.garage"
        case .analytics: "tab.analytics"
        case .settings: "tab.settings"
        }
    }

    /// SF Symbol name representing this tab.
    var systemImage: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .garage: "car.2.fill"
        case .analytics: "chart.xyaxis.line"
        case .settings: "gearshape.fill"
        }
    }
}

/// Centralized navigation and modal presentation state injected via SwiftUI environment.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .dashboard
    var selectedVehicleID: UUID?
    var isShowingAddVehicle = false
    var isShowingQuickOdometer = false
    var isShowingAddServiceLog = false

    // Modal preselection contexts (cleared on dismiss via `clear*` helpers)
    var quickOdometerPreselectedVehicleID: UUID?
    var serviceLogDraftPreselectedVehicleID: UUID?
    var serviceLogDraftCategory: ServiceCategory = .ordinary
    var serviceLogDraftPreselectedComponentIDs: [UUID] = []

    init() {}

    /// Presents `QuickOdometerSheet` for the requested vehicle (`nil` defaults inside sheet to the first vehicle).
    func presentQuickOdometer(for vehicleID: UUID? = nil) {
        quickOdometerPreselectedVehicleID = vehicleID
        isShowingQuickOdometer = true
    }

    /// Resets transient quick-odometer preselection context after sheet dismissal.
    func clearQuickOdometerContext() {
        quickOdometerPreselectedVehicleID = nil
    }

    /// Presents `AddServiceLogView` with optional vehicle, category, and component preselections.
    func presentAddServiceLog(
        vehicleID: UUID? = nil,
        category: ServiceCategory = .ordinary,
        preselectedComponentIDs: [UUID] = []
    ) {
        serviceLogDraftPreselectedVehicleID = vehicleID
        serviceLogDraftCategory = category
        serviceLogDraftPreselectedComponentIDs = preselectedComponentIDs
        isShowingAddServiceLog = true
    }

    /// Resets transient service-log draft context after sheet dismissal.
    func clearAddServiceLogContext() {
        serviceLogDraftPreselectedVehicleID = nil
        serviceLogDraftCategory = .ordinary
        serviceLogDraftPreselectedComponentIDs = []
    }
}
