import SwiftData
import SwiftUI

/// Daily-driver "Traffic Light" Home dashboard surfacing vehicle filtering, rapid odometer updates,
/// 1-tap service logging, and prioritized Overdue / Upcoming / collapsible Healthy maintenance and deadline items.
struct DashboardView: View {
    @Query(sort: \Vehicle.createdAt, order: .reverse) private var vehicles: [Vehicle]

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(AppRouter.self) private var router

    @ScaledMetric(relativeTo: .subheadline) private var rowIconSize: CGFloat = 30
    @ScaledMetric(relativeTo: .title2) private var allClearIconSize: CGFloat = 36

    @State private var selectedVehicleID: UUID?
    @State private var isHealthyExpanded: Bool = false
    @State private var didInitializeHealthyExpansion: Bool = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var effectiveSelectedVehicleID: UUID? {
        guard let selectedVehicleID,
              vehicles.contains(where: { $0.id == selectedVehicleID })
        else {
            return nil
        }
        return selectedVehicleID
    }

    private var activeSingleVehicle: Vehicle? {
        if let effectiveSelectedVehicleID,
           let matched = vehicles.first(where: { $0.id == effectiveSelectedVehicleID }) {
            return matched
        }
        if vehicles.count == 1 {
            return vehicles.first
        }
        return nil
    }

    private var actionTargetVehicleID: UUID? {
        effectiveSelectedVehicleID ?? activeSingleVehicle?.id
    }

    var body: some View {
        NavigationStack {
            Group {
                if vehicles.isEmpty {
                    emptyStateView
                } else {
                    populatedDashboardView
                }
            }
            .navigationTitle(L10n.string("tab.dashboard", language: activeLanguage))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    toolbarActionsMenu
                }
            }
            .onChange(of: vehicles.map(\.id)) { _, newIDs in
                if let currentID = selectedVehicleID, !newIDs.contains(currentID) {
                    selectedVehicleID = nil
                }
            }
        }
    }

    // MARK: - Toolbar

    private var toolbarActionsMenu: some View {
        Menu {
            Button {
                router.presentQuickOdometer(for: actionTargetVehicleID)
            } label: {
                Label(
                    L10n.string("dashboard.action.update_odometer", language: activeLanguage),
                    systemImage: "gauge.with.dots.needle.67percent"
                )
            }

            Button {
                router.presentAddServiceLog(vehicleID: actionTargetVehicleID)
            } label: {
                Label(
                    L10n.string("dashboard.action.log_service", language: activeLanguage),
                    systemImage: "wrench.and.screwdriver.fill"
                )
            }

            Divider()

            Button {
                router.isShowingAddVehicle = true
            } label: {
                Label(
                    L10n.string("garage.action.add_vehicle", language: activeLanguage),
                    systemImage: "plus.circle"
                )
            }
        } label: {
            Label(
                L10n.string("dashboard.toolbar.actions", language: activeLanguage),
                systemImage: "plus"
            )
        }
        .accessibilityHint(L10n.string("accessibility.hint.dashboard_actions", language: activeLanguage))
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                L10n.string("dashboard.empty.title", language: activeLanguage),
                systemImage: "gauge.with.dots.needle.67percent"
            )
        } description: {
            Text(L10n.string("dashboard.empty.subtitle", language: activeLanguage))
        } actions: {
            Button {
                router.isShowingAddVehicle = true
            } label: {
                Label(
                    L10n.string("dashboard.empty.cta", language: activeLanguage),
                    systemImage: "plus.circle.fill"
                )
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - Populated Dashboard

    private var populatedDashboardView: some View {
        let activeFilterID = effectiveSelectedVehicleID
        let snapshot = DashboardEngine.evaluate(
            vehicles: vehicles,
            selectedVehicleID: activeFilterID,
            calendar: calendar
        )
        let vehiclesByID = Dictionary(
            vehicles.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let showsVehicleTag = (activeSingleVehicle == nil)
        let hasNoAlerts = snapshot.overdueItems.isEmpty && snapshot.upcomingItems.isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                vehicleFilterHeaderSection
                primaryActionsCard

                if hasNoAlerts {
                    allClearCard
                }

                if !snapshot.overdueItems.isEmpty {
                    prioritySectionCard(
                        titleKey: "dashboard.section.overdue",
                        systemImage: "exclamationmark.octagon.fill",
                        tint: .red,
                        items: snapshot.overdueItems,
                        vehiclesByID: vehiclesByID,
                        showsVehicleTag: showsVehicleTag
                    )
                }

                if !snapshot.upcomingItems.isEmpty {
                    prioritySectionCard(
                        titleKey: "dashboard.section.upcoming",
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .orange,
                        items: snapshot.upcomingItems,
                        vehiclesByID: vehiclesByID,
                        showsVehicleTag: showsVehicleTag
                    )
                }

                if !snapshot.healthyItems.isEmpty {
                    healthyCollapsibleCard(
                        items: snapshot.healthyItems,
                        vehiclesByID: vehiclesByID,
                        showsVehicleTag: showsVehicleTag
                    )
                }
            }
            .padding(.horizontal, OverstintSpacing.lg)
            .padding(.top, OverstintSpacing.sm)
            .padding(.bottom, OverstintSpacing.xxl)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .onAppear {
            if !didInitializeHealthyExpansion {
                didInitializeHealthyExpansion = true
                isHealthyExpanded = hasNoAlerts && !snapshot.healthyItems.isEmpty
            }
        }
        .onChange(of: hasNoAlerts) { _, isAllClear in
            isHealthyExpanded = isAllClear && !snapshot.healthyItems.isEmpty
        }
        .onChange(of: activeFilterID) { _, _ in
            isHealthyExpanded = hasNoAlerts && !snapshot.healthyItems.isEmpty
        }
    }

    // MARK: - Vehicle Filter & Active Summary

    @ViewBuilder
    private var vehicleFilterHeaderSection: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            if vehicles.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.sm) {
                        filterChip(
                            title: L10n.string("dashboard.filter.all_vehicles", language: activeLanguage),
                            accentColor: .accentColor,
                            dotColor: nil,
                            systemImage: "car.2.fill",
                            isSelected: effectiveSelectedVehicleID == nil
                        ) {
                            selectedVehicleID = nil
                        }

                        ForEach(vehicles) { vehicle in
                            let accent = Color(hex: vehicle.accentHexColor)
                            filterChip(
                                title: vehicleDisplayName(for: vehicle),
                                accentColor: accent,
                                dotColor: accent,
                                systemImage: nil,
                                isSelected: effectiveSelectedVehicleID == vehicle.id
                            ) {
                                selectedVehicleID = vehicle.id
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .accessibilityLabel(L10n.string("dashboard.filter.accessibility", language: activeLanguage))
            }

            if let activeVehicle = activeSingleVehicle {
                activeVehicleSummaryRow(for: activeVehicle)
            }
        }
    }

    private func filterChip(
        title: String,
        accentColor: Color,
        dotColor: Color?,
        systemImage: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: OverstintSpacing.xs) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? accentColor : .secondary)
                        .accessibilityHidden(true)
                }

                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, OverstintSpacing.md)
            .padding(.vertical, OverstintSpacing.sm)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? accentColor.opacity(0.16)
                            : Color(uiColor: .secondarySystemGroupedBackground)
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? accentColor : Color.primary.opacity(0.10),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func activeVehicleSummaryRow(for vehicle: Vehicle) -> some View {
        let accent = Color(hex: vehicle.accentHexColor)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: OverstintSpacing.sm) {
                if vehicles.count == 1 {
                    singleVehicleHeaderChip(for: vehicle, accent: accent)
                }

                counterSummaryPill(for: vehicle, accent: accent)

                if vehicle.isInSeasonalStorage {
                    OverstintPillBadge(
                        titleKey: "badge.seasonal_storage",
                        systemImage: "snowflake",
                        tint: .cyan
                    )
                }

                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                if vehicles.count == 1 {
                    singleVehicleHeaderChip(for: vehicle, accent: accent)
                }

                HStack(spacing: OverstintSpacing.sm) {
                    counterSummaryPill(for: vehicle, accent: accent)

                    if vehicle.isInSeasonalStorage {
                        OverstintPillBadge(
                            titleKey: "badge.seasonal_storage",
                            systemImage: "snowflake",
                            tint: .cyan
                        )
                    }
                }
            }
        }
    }

    private func singleVehicleHeaderChip(for vehicle: Vehicle, accent: Color) -> some View {
        HStack(spacing: OverstintSpacing.xs) {
            Circle()
                .fill(accent)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)

            Text(vehicleDisplayName(for: vehicle))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, OverstintSpacing.md)
        .padding(.vertical, OverstintSpacing.xs)
        .background(
            Capsule()
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func counterSummaryPill(for vehicle: Vehicle, accent: Color) -> some View {
        OverstintPillBadge(
            verbatim: OverstintFormatters.counter(
                vehicle.currentCounter,
                unit: vehicle.usageUnit,
                language: activeLanguage
            ),
            systemImage: "gauge.with.dots.needle.33percent",
            tint: accent
        )
    }

    // MARK: - Primary Actions Card

    private var primaryActionsCard: some View {
        let targetID = actionTargetVehicleID
        let accentTint = activeSingleVehicle.map { Color(hex: $0.accentHexColor) } ?? .accentColor

        return VStack(spacing: OverstintSpacing.sm) {
            Button {
                router.presentQuickOdometer(for: targetID)
            } label: {
                Label(
                    L10n.string("dashboard.action.update_odometer", language: activeLanguage),
                    systemImage: "gauge.with.dots.needle.67percent"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, OverstintSpacing.xs)
            }
            .buttonStyle(.borderedProminent)
            .tint(accentTint)
            .controlSize(.large)
            .accessibilityHint(L10n.string("accessibility.hint.update_odometer", language: activeLanguage))

            Button {
                router.presentAddServiceLog(vehicleID: targetID)
            } label: {
                Label(
                    L10n.string("dashboard.action.log_service", language: activeLanguage),
                    systemImage: "wrench.and.screwdriver.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .accessibilityHint(L10n.string("accessibility.hint.log_service", language: activeLanguage))
        }
        .padding(OverstintSpacing.md)
        .overstintSurfaceCard()
    }

    // MARK: - Traffic-Light Sections

    private var allClearCard: some View {
        HStack(alignment: .center, spacing: OverstintSpacing.md) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(.green)
                .frame(width: allClearIconSize, height: allClearIconSize)
                .background(
                    Circle()
                        .fill(Color.green.opacity(0.14))
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("dashboard.status.all_clear_title", language: activeLanguage))
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(L10n.string("dashboard.status.all_clear_subtitle", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func prioritySectionCard(
        titleKey: String,
        systemImage: String,
        tint: Color,
        items: [DashboardItem],
        vehiclesByID: [UUID: Vehicle],
        showsVehicleTag: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            sectionHeader(
                titleKey: titleKey,
                systemImage: systemImage,
                tint: tint,
                count: items.count
            )

            itemsList(
                items: items,
                vehiclesByID: vehiclesByID,
                showsVehicleTag: showsVehicleTag
            )
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func healthyCollapsibleCard(
        items: [DashboardItem],
        vehiclesByID: [UUID: Vehicle],
        showsVehicleTag: Bool
    ) -> some View {
        DisclosureGroup(isExpanded: $isHealthyExpanded) {
            itemsList(
                items: items,
                vehiclesByID: vehiclesByID,
                showsVehicleTag: showsVehicleTag
            )
            .padding(.top, OverstintSpacing.md)
        } label: {
            sectionHeader(
                titleKey: "dashboard.section.healthy",
                systemImage: "checkmark.circle.fill",
                tint: .green,
                count: items.count
            )
        }
        .tint(.green)
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func sectionHeader(
        titleKey: String,
        systemImage: String,
        tint: Color,
        count: Int
    ) -> some View {
        HStack(spacing: OverstintSpacing.sm) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            Text(L10n.string(titleKey, language: activeLanguage))
                .font(.headline)
                .foregroundStyle(.primary)

            Spacer(minLength: OverstintSpacing.xs)

            OverstintPillBadge(
                verbatim: "\(count)",
                tint: tint
            )
        }
    }

    @ViewBuilder
    private func itemsList(
        items: [DashboardItem],
        vehiclesByID: [UUID: Vehicle],
        showsVehicleTag: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                dashboardItemRow(
                    item: item,
                    vehicle: vehiclesByID[item.vehicleID],
                    showsVehicleTag: showsVehicleTag
                )

                if index < items.count - 1 {
                    Divider()
                }
            }
        }
    }

    // MARK: - Row Rendering

    @ViewBuilder
    private func dashboardItemRow(
        item: DashboardItem,
        vehicle: Vehicle?,
        showsVehicleTag: Bool
    ) -> some View {
        switch item.kind {
        case let .component(componentID, category, evaluation, projection, isPaused):
            componentItemRow(
                item: item,
                componentID: componentID,
                category: category,
                evaluation: evaluation,
                projection: projection,
                isPaused: isPaused,
                vehicle: vehicle,
                showsVehicleTag: showsVehicleTag
            )

        case let .deadline(_, kind, expiryDate, daysRemaining, isSuspended, warrantyStatus):
            deadlineItemRow(
                item: item,
                kind: kind,
                expiryDate: expiryDate,
                daysRemaining: daysRemaining,
                isSuspended: isSuspended,
                warrantyStatus: warrantyStatus,
                vehicle: vehicle,
                showsVehicleTag: showsVehicleTag
            )
        }
    }

    private func componentItemRow(
        item: DashboardItem,
        componentID: UUID,
        category: ComponentCategory,
        evaluation: WearEvaluation,
        projection: ProjectionResult,
        isPaused: Bool,
        vehicle: Vehicle?,
        showsVehicleTag: Bool
    ) -> some View {
        let resolvedComponent = vehicle?.components.first(where: { $0.id == componentID })
        let summaryText = evaluation.dominantTriggerSummary(language: activeLanguage)
            ?? (isPaused
                ? L10n.string("wear.row.tracking_paused", language: activeLanguage)
                : L10n.string("wear.row.no_interval", language: activeLanguage))
        let etaText: String? = if !isPaused, let earliestDue = projection.earliestDueDate {
            L10n.format("wear.eta_prefix", language: activeLanguage, formattedDate(earliestDue))
        } else {
            nil
        }
        let hidesStatusBadge = item.bucket == .healthy && evaluation.status == .ok

        let rowHeader = VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            if showsVehicleTag {
                vehicleTagView(
                    name: resolvedVehicleTagName(item: item, vehicle: vehicle),
                    accentHex: item.vehicleAccentHexColor
                )
            }

            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Image(systemName: category.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(evaluation.status.color)
                    .frame(width: rowIconSize, height: rowIconSize)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(evaluation.status.color.opacity(0.14))
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    Text(summaryText)
                        .font(.caption)
                        .foregroundStyle(evaluation.status == .overdue ? .red : .secondary)

                    if let etaText {
                        Text(etaText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: OverstintSpacing.xs)

                if !hidesStatusBadge {
                    StatusBadge(status: evaluation.status, prefixLabel: item.title)
                }

                if vehicle != nil && resolvedComponent != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityValue(hidesStatusBadge ? L10n.string(evaluation.status.localizationKey, language: activeLanguage) : "")

        return VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            if let vehicle, let component = resolvedComponent {
                NavigationLink {
                    ComponentDetailView(vehicle: vehicle, component: component)
                } label: {
                    rowHeader
                }
                .buttonStyle(.plain)

                .contextMenu {
                    Button {
                        presentLogService(vehicleID: vehicle.id, componentID: component.id)
                    } label: {
                        Label(
                            L10n.string("dashboard.action.log_service", language: activeLanguage),
                            systemImage: "wrench.and.screwdriver"
                        )
                    }
                }

                if item.bucket != .healthy {
                    // Keep 1-tap service button outside NavigationLink so SwiftUI hit-testing remains unambiguous.
                    HStack {
                        Spacer()

                        Button {
                            presentLogService(vehicleID: vehicle.id, componentID: component.id)
                        } label: {
                            Label(
                                L10n.string("dashboard.action.log_service", language: activeLanguage),
                                systemImage: "wrench.and.screwdriver"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(bucketTint(item.bucket))
                    }
                }
            } else {
                rowHeader
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    @ViewBuilder
    private func deadlineItemRow(
        item: DashboardItem,
        kind: DeadlineKind,
        expiryDate: Date,
        daysRemaining: Int,
        isSuspended: Bool,
        warrantyStatus: BureaucracyEngine.WarrantyStatus?,
        vehicle: Vehicle?,
        showsVehicleTag: Bool
    ) -> some View {
        let iconTint = deadlineTint(for: item.bucket, isSuspended: isSuspended)
        let rowContent = VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            if showsVehicleTag {
                vehicleTagView(
                    name: resolvedVehicleTagName(item: item, vehicle: vehicle),
                    accentHex: item.vehicleAccentHexColor
                )
            }

            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Image(systemName: deadlineIcon(for: kind))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(iconTint)
                    .frame(width: rowIconSize, height: rowIconSize)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(iconTint.opacity(0.14))
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string(kind.localizationKey, language: activeLanguage))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    Text(deadlineSummaryText(
                        item: item,
                        kind: kind,
                        expiryDate: expiryDate,
                        daysRemaining: daysRemaining,
                        isSuspended: isSuspended,
                        warrantyStatus: warrantyStatus
                    ))
                    .font(.caption)
                    .foregroundStyle(item.bucket == .overdue ? .red : .secondary)
                }

                Spacer(minLength: OverstintSpacing.xs)

                deadlineStatusBadge(
                    bucket: item.bucket,
                    daysRemaining: daysRemaining,
                    isSuspended: isSuspended,
                    warrantyStatus: warrantyStatus
                )

                if vehicle != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
        .contentShape(Rectangle())

        if let vehicle {
            NavigationLink {
                VehicleDetailView(vehicle: vehicle, initialTab: .deadlinesAndSpecs)
            } label: {
                rowContent
            }
            .buttonStyle(.plain)
        } else {
            rowContent
        }
    }

    private func vehicleTagView(name: String, accentHex: String) -> some View {
        HStack(spacing: OverstintSpacing.xs) {
            Circle()
                .fill(Color(hex: accentHex))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)

            Text(name)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func deadlineStatusBadge(
        bucket: DashboardPriorityBucket,
        daysRemaining: Int,
        isSuspended: Bool,
        warrantyStatus: BureaucracyEngine.WarrantyStatus?
    ) -> some View {
        if isSuspended {
            return OverstintPillBadge(
                titleKey: "policy.status.suspended",
                systemImage: "pause.circle.fill",
                tint: .orange
            )
        }

        if let warrantyStatus {
            let tint: Color = if !warrantyStatus.isCovered {
                .red
            } else if bucket == .upcoming {
                .orange
            } else {
                .green
            }
            return OverstintPillBadge(
                titleKey: warrantyStatus.isCovered
                    ? "vehicle.deadlines.warranty.covered"
                    : "vehicle.deadlines.warranty.expired",
                systemImage: warrantyStatus.isCovered ? "checkmark.shield.fill" : "xmark.shield.fill",
                tint: tint
            )
        }

        if daysRemaining < 0 {
            return OverstintPillBadge(
                titleKey: "common.expired",
                systemImage: "exclamationmark.octagon.fill",
                tint: .red
            )
        }

        if bucket == .upcoming {
            return OverstintPillBadge(
                titleKey: "vehicle.deadlines.status.due_soon",
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange
            )
        }

        return OverstintPillBadge(
            titleKey: "common.active",
            systemImage: "checkmark.circle.fill",
            tint: .green
        )
    }

    // MARK: - Formatting & Helpers

    private func vehicleDisplayName(for vehicle: Vehicle) -> String {
        let trimmed = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return L10n.string(vehicle.type.localizationKey, language: activeLanguage)
    }

    private func resolvedVehicleTagName(item: DashboardItem, vehicle: Vehicle?) -> String {
        let trimmed = item.vehicleName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let vehicle {
            return vehicleDisplayName(for: vehicle)
        }
        return ""
    }

    private func presentLogService(vehicleID: UUID, componentID: UUID) {
        router.presentAddServiceLog(
            vehicleID: vehicleID,
            category: .ordinary,
            preselectedComponentIDs: [componentID]
        )
    }

    private func bucketTint(_ bucket: DashboardPriorityBucket) -> Color {
        switch bucket {
        case .overdue: .red
        case .upcoming: .orange
        case .healthy: .green
        }
    }

    private func deadlineTint(for bucket: DashboardPriorityBucket, isSuspended: Bool) -> Color {
        if isSuspended {
            return .orange
        }
        return bucketTint(bucket)
    }

    private func deadlineIcon(for kind: DeadlineKind) -> String {
        switch kind {
        case .revisione: "checkmark.seal.fill"
        case .assicurazione: "shield.fill"
        case .bollo: "banknote.fill"
        case .warrantyManufacturer: "checkmark.shield.fill"
        case .warrantyExtended: "checkmark.shield"
        case .custom: "calendar.badge.clock"
        }
    }

    private func deadlineSummaryText(
        item: DashboardItem,
        kind: DeadlineKind,
        expiryDate: Date,
        daysRemaining: Int,
        isSuspended: Bool,
        warrantyStatus: BureaucracyEngine.WarrantyStatus?
    ) -> String {
        let expiresText = L10n.format(
            "vehicle.deadlines.expires_on",
            language: activeLanguage,
            formattedDate(expiryDate)
        )

        let dateParts: [String] = if kind == .bollo {
            [
                RoadTaxDueText.dueMonth(expiryDate, locale: locale, language: activeLanguage),
                RoadTaxDueText.payableUntil(
                    BureaucracyEngine.roadTaxPaymentDeadline(dueDate: expiryDate, calendar: calendar),
                    locale: locale,
                    language: activeLanguage
                )
            ]
        } else {
            [expiresText]
        }

        if isSuspended {
            return dateParts.joined(separator: " · ")
        }

        var detailParts: [String] = dateParts

        if let warrantyStatus {
            if let usageRemaining = warrantyStatus.usageRemaining, warrantyStatus.isCovered {
                let formattedUsage = OverstintFormatters.counter(
                    usageRemaining,
                    unit: item.vehicleUsageUnit,
                    language: activeLanguage
                )
                detailParts.append(
                    L10n.format(
                        "vehicle.deadlines.warranty.remaining_usage",
                        language: activeLanguage,
                        formattedUsage
                    )
                )
            }
            if let remainingDays = warrantyStatus.daysRemaining, warrantyStatus.isCovered {
                detailParts.append(
                    remainingDays == 0
                        ? L10n.string("dashboard.deadline.due_today", language: activeLanguage)
                        : L10n.format(
                            "vehicle.deadlines.warranty.remaining_days",
                            language: activeLanguage,
                            Int64(remainingDays)
                        )
                )
            }
        } else if daysRemaining < 0 {
            detailParts.append(
                L10n.format(
                    "dashboard.deadline.overdue_days",
                    language: activeLanguage,
                    Int64(abs(daysRemaining))
                )
            )
        } else if daysRemaining == 0 {
            detailParts.append(L10n.string("dashboard.deadline.due_today", language: activeLanguage))
        } else {
            detailParts.append(
                L10n.format(
                    "vehicle.deadlines.warranty.remaining_days",
                    language: activeLanguage,
                    Int64(daysRemaining)
                )
            )
        }

        return detailParts.joined(separator: " · ")
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted)
                .locale(locale)
        )
    }
}
