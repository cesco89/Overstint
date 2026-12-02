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

    init() {}
}
