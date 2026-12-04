import SwiftData
import SwiftUI

/// Aggregated wear status and component counts across a vehicle's active maintenance components.
struct VehicleWearSummary: Sendable, Hashable {
    let worstStatus: WearStatus
    let activeCount: Int
    let pausedCount: Int
    let warningCount: Int
    let overdueCount: Int

    /// Evaluates active unpaused components via `WearEngine`, falling back to `.paused` when all
    /// active components are paused, or `.ok` when no active components exist.
    static func evaluate(
        for vehicle: Vehicle,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> VehicleWearSummary {
        let activeComponents = vehicle.components.filter(\.isActive)
        let runningComponents = activeComponents.filter { !$0.isPaused }
        let pausedCount = activeComponents.count - runningComponents.count

        guard !runningComponents.isEmpty else {
            return VehicleWearSummary(
                worstStatus: activeComponents.isEmpty ? .ok : .paused,
                activeCount: activeComponents.count,
                pausedCount: pausedCount,
                warningCount: 0,
                overdueCount: 0
            )
        }

        var warningCount = 0
        var overdueCount = 0
        var worstStatus: WearStatus = .ok

        for component in runningComponents {
            let evaluation = WearEngine.evaluate(
                component: component,
                currentCounter: vehicle.currentCounter,
                usageUnit: vehicle.usageUnit,
                referenceDate: referenceDate,
                calendar: calendar
            )

            switch evaluation.status {
            case .overdue:
                overdueCount += 1
            case .warning:
                warningCount += 1
            case .ok, .paused:
                break
            }

            if evaluation.status.severityRank > worstStatus.severityRank {
                worstStatus = evaluation.status
            }
        }

        return VehicleWearSummary(
            worstStatus: worstStatus,
            activeCount: activeComponents.count,
            pausedCount: pausedCount,
            warningCount: warningCount,
            overdueCount: overdueCount
        )
    }
}

/// Collects and asynchronously removes locally stored hero and attachment media files for a deleted vehicle.
enum VehicleMediaCleanup: Sendable {
    /// Gathers deduplicated relative media paths from the vehicle, its direct attachments,
    /// service logs, and track sessions prior to SwiftData deletion.
    static func collectPaths(for vehicle: Vehicle) -> [String] {
        var candidates: [String] = []
        if let heroImagePath = vehicle.heroImagePath {
            candidates.append(heroImagePath)
        }
        candidates.append(contentsOf: vehicle.attachments.map(\.relativePath))
        candidates.append(contentsOf: vehicle.serviceLogs.flatMap(\.attachments).map(\.relativePath))
        candidates.append(
            contentsOf: vehicle.trackDays
                .flatMap(\.sessions)
                .flatMap(\.attachments)
                .map(\.relativePath)
        )

        var seen = Set<String>()
        var result: [String] = []
        for path in candidates {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Deletes each media path on `LocalMediaStore.shared` off `@MainActor`.
    static func deleteFiles(at relativePaths: [String]) async {
        for path in Set(relativePaths) {
            try? await LocalMediaStore.shared.delete(relativePath: path)
        }
    }
}

/// Primary Garage tab view rendering vehicle studio hero cards, wear summary pills,
/// empty state CTA, and media-safe deletion.
struct GarageListView: View {
    @Query(sort: \Vehicle.createdAt, order: .reverse) private var vehicles: [Vehicle]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppRouter.self) private var router

    @State private var vehiclePendingDeletion: Vehicle?
    @State private var isShowingDeleteError = false
    @State private var deleteErrorMessage = ""
    @State private var deleteHapticToken: Int = 0

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var deleteConfirmationBinding: Binding<Bool> {
        Binding(
            get: { vehiclePendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    vehiclePendingDeletion = nil
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if vehicles.isEmpty {
                    emptyStateView
                } else {
                    populatedListView
                }
            }
            .navigationTitle(L10n.string("tab.garage", language: activeLanguage))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.isShowingAddVehicle = true
                    } label: {
                        Label(
                            L10n.string("garage.action.add_vehicle", language: activeLanguage),
                            systemImage: "plus"
                        )
                    }
                    .accessibilityHint(
                        L10n.string("accessibility.hint.add_vehicle", language: activeLanguage)
                    )
                }
            }
            .confirmationDialog(
                L10n.string("garage.delete.confirm_title", language: activeLanguage),
                isPresented: deleteConfirmationBinding,
                titleVisibility: .visible,
                presenting: vehiclePendingDeletion
            ) { vehicle in
                Button(
                    L10n.string("garage.delete.confirm_button", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteVehicle(vehicle)
                }
                Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {
                    vehiclePendingDeletion = nil
                }
            } message: { vehicle in
                Text(
                    L10n.format(
                        "garage.delete.confirm_message",
                        language: activeLanguage,
                        vehicle.name
                    )
                )
            }
            .alert(
                L10n.string("garage.delete_error.title", language: activeLanguage),
                isPresented: $isShowingDeleteError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(deleteErrorMessage)
            }
        }
        .sensoryFeedback(.warning, trigger: deleteHapticToken)
    }

    // MARK: - Subviews

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                L10n.string("garage.empty.title", language: activeLanguage),
                systemImage: "car.2.fill"
            )
        } description: {
            Text(L10n.string("garage.empty.subtitle", language: activeLanguage))
        } actions: {
            Button {
                router.isShowingAddVehicle = true
            } label: {
                Label(
                    L10n.string("garage.empty.cta", language: activeLanguage),
                    systemImage: "plus.circle.fill"
                )
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var populatedListView: some View {
        ScrollView {
            LazyVStack(spacing: OverstintSpacing.lg) {
                ForEach(vehicles) { vehicle in
                    let summary = VehicleWearSummary.evaluate(for: vehicle)
                    NavigationLink {
                        VehicleDetailView(vehicle: vehicle)
                    } label: {
                        vehicleRowCard(for: vehicle, summary: summary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(
                        L10n.string("accessibility.hint.open_vehicle", language: activeLanguage)
                    )
                    .contextMenu {
                        Button(role: .destructive) {
                            vehiclePendingDeletion = vehicle
                        } label: {
                            Label(
                                L10n.string("common.delete", language: activeLanguage),
                                systemImage: "trash"
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, OverstintSpacing.lg)
            .padding(.vertical, OverstintSpacing.md)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func vehicleRowCard(for vehicle: Vehicle, summary: VehicleWearSummary) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            VehicleHeroCard(vehicle: vehicle, worstStatus: summary.worstStatus)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    summaryBadges(for: summary)
                }
                .padding(.horizontal, OverstintSpacing.xs)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.xs) {
                        summaryBadges(for: summary)
                    }
                    .padding(.horizontal, OverstintSpacing.xs)
                }
            }
        }
    }

    @ViewBuilder
    private func summaryBadges(for summary: VehicleWearSummary) -> some View {
        if summary.overdueCount > 0 {
            OverstintPillBadge(
                verbatim: L10n.format(
                    "garage.summary.overdue_count",
                    language: activeLanguage,
                    Int64(summary.overdueCount)
                ),
                systemImage: WearStatus.overdue.systemImage,
                tint: WearStatus.overdue.color
            )
        }

        if summary.warningCount > 0 {
            OverstintPillBadge(
                verbatim: L10n.format(
                    "garage.summary.warning_count",
                    language: activeLanguage,
                    Int64(summary.warningCount)
                ),
                systemImage: WearStatus.warning.systemImage,
                tint: WearStatus.warning.color
            )
        }

        if summary.overdueCount == 0 && summary.warningCount == 0 && summary.activeCount > summary.pausedCount {
            OverstintPillBadge(
                titleKey: "garage.summary.all_clear",
                systemImage: WearStatus.ok.systemImage,
                tint: WearStatus.ok.color
            )
        }

        if summary.pausedCount > 0 {
            OverstintPillBadge(
                verbatim: L10n.format(
                    "garage.summary.paused_count",
                    language: activeLanguage,
                    Int64(summary.pausedCount)
                ),
                systemImage: WearStatus.paused.systemImage,
                tint: WearStatus.paused.color
            )
        }

        OverstintPillBadge(
            verbatim: L10n.format(
                "garage.summary.components_count",
                language: activeLanguage,
                Int64(summary.activeCount)
            ),
            systemImage: "wrench.and.screwdriver.fill",
            tint: .secondary
        )
    }

    // MARK: - Deletion

    private func deleteVehicle(_ vehicle: Vehicle) {
        vehiclePendingDeletion = nil
        let mediaPaths = VehicleMediaCleanup.collectPaths(for: vehicle)
        let deletedVehicleID = vehicle.id

        modelContext.delete(vehicle)
        do {
            try modelContext.save()
        } catch {
            deleteErrorMessage = L10n.string("garage.delete_error.message", language: activeLanguage)
            isShowingDeleteError = true
            return
        }

        deleteHapticToken += 1

        if router.selectedVehicleID == deletedVehicleID {
            router.selectedVehicleID = nil
        }

        if !mediaPaths.isEmpty {
            Task.detached(priority: .utility) {
                await VehicleMediaCleanup.deleteFiles(at: mediaPaths)
            }
        }
    }
}
