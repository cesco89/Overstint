import SwiftData
import SwiftUI

/// Unified Track & Paddock hub rendered inside Tab 4 of `VehicleDetailView` for
/// `.mixedRoadAndTrack` and `.trackOnly` vehicles (`REQ-23`).
/// Displays active setup + live Setup Diff count, Track Season stats strip, quick paddock
/// shortcuts (Setups & Diff, Track Ready, Back to Road, Pre-Circuit Briefing), Tire & Heat-Cycle
/// telemetry, and Track Days history with media- and heat-cycle-safe deletion.
///
/// Designed to sit inside `VehicleDetailView`'s existing `ScrollView` and `NavigationStack`
/// (never creates an outer `ScrollView` or `NavigationStack`).
struct TrackHubView: View {
    @Bindable var vehicle: Vehicle
    let aiService: any LocalAIServiceProviding

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()
    @State private var isShowingNewTrackDaySheet: Bool = false
    @State private var trackDayToEdit: TrackDay?
    @State private var isShowingBriefingSheet: Bool = false
    @State private var trackDayPendingDeletion: TrackDay?
    @State private var isShowingDeleteErrorAlert: Bool = false
    @State private var deleteErrorMessage: String = ""

    /// Creates the Track & Paddock dashboard bound to a `Vehicle`.
    init(
        vehicle: Vehicle,
        aiService: any LocalAIServiceProviding = LocalAIService.shared
    ) {
        self._vehicle = Bindable(wrappedValue: vehicle)
        self.aiService = aiService
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var resolvedPreferences: AppPreferences {
        environmentPreferences ?? fallbackPreferences
    }

    private var activePressureUnit: TrackEngine.PressureUnitPreference {
        resolvedPreferences.effectivePressureUnit(locale: locale)
    }

    private var roadBaseline: VehicleSetup? {
        vehicle.setups.first(where: \.isRoadBaseline)
    }

    private var activeSetup: VehicleSetup? {
        if let activeID = vehicle.activeSetupID,
           let matched = vehicle.setups.first(where: { $0.id == activeID }) {
            return matched
        }
        return roadBaseline
    }

    private var activeSetupDiffCount: Int? {
        guard let activeSetup,
              let roadBaseline,
              activeSetup.id != roadBaseline.id else {
            return nil
        }
        return TrackEngine.computeSetupDiff(
            target: activeSetup,
            baseline: roadBaseline,
            pressureUnit: activePressureUnit,
            language: activeLanguage
        ).count
    }

    private var trackSummary: TrackEngine.TrackSummaryReport {
        TrackEngine.summarizeTrackDays(vehicle.trackDays)
    }

    private var sortedTrackDays: [TrackDay] {
        vehicle.trackDays.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var latestCircuitName: String? {
        sortedTrackDays.lazy.compactMap { normalizedNonEmpty($0.circuitName) }.first
    }

    private var preTrackChecklist: TrackChecklist? {
        vehicle.checklists.first { $0.phase == .preTrack }
    }

    private var postTrackChecklist: TrackChecklist? {
        vehicle.checklists.first { $0.phase == .postTrack }
    }

    private var tireAndHeatCycleComponents: [MaintenanceComponent] {
        vehicle.components
            .filter {
                $0.isActive
                    && (TrackEngine.isTireComponentCategory($0.category) || $0.maxHeatCycles != nil)
            }
            .sorted { lhs, rhs in
                let lhsRank = tireCategorySortRank(lhs.category)
                let rhsRank = tireCategorySortRank(rhs.category)
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                let nameComparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if nameComparison != .orderedSame {
                    return nameComparison == .orderedAscending
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var deleteTrackDayConfirmationBinding: Binding<Bool> {
        Binding(
            get: { trackDayPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    trackDayPendingDeletion = nil
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
            paddockOverviewCard
            quickPaddockToolsGrid

            if !tireAndHeatCycleComponents.isEmpty {
                tireHeatCycleTelemetryCard
            }

            trackDaysHistoryCard
        }
        .sheet(isPresented: $isShowingNewTrackDaySheet) {
            TrackDayFormSheet(vehicle: vehicle)
        }
        .sheet(item: $trackDayToEdit) { trackDay in
            TrackDayFormSheet(vehicle: vehicle, trackDayToEdit: trackDay)
        }
        .sheet(isPresented: $isShowingBriefingSheet) {
            CircuitBriefingSheet(
                vehicle: vehicle,
                initialCircuitName: latestCircuitName ?? "",
                activeSetup: activeSetup,
                aiService: aiService
            )
        }
        .confirmationDialog(
            L10n.string("track.hub.delete_day.confirm_title", language: activeLanguage),
            isPresented: deleteTrackDayConfirmationBinding,
            titleVisibility: .visible,
            presenting: trackDayPendingDeletion
        ) { trackDay in
            if TrackEngine.canSubtractAppliedUsage(trackDay) {
                Button(
                    L10n.string("track.hub.delete_day.subtract_usage", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteTrackDay(trackDay, subtractingUsage: true)
                }
                Button(
                    L10n.string("track.hub.delete_day.keep_usage", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteTrackDay(trackDay, subtractingUsage: false)
                }
            } else {
                Button(
                    L10n.string("track.hub.delete_day.confirm_action", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteTrackDay(trackDay, subtractingUsage: false)
                }
            }

            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {
                trackDayPendingDeletion = nil
            }
        } message: { trackDay in
            Text(Self.deleteDayMessage(for: trackDay, vehicle: vehicle, language: activeLanguage))
        }
        .alert(
            L10n.string("track.hub.error_title", language: activeLanguage),
            isPresented: $isShowingDeleteErrorAlert
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
    }

    // MARK: - Paddock Overview & Active Setup Card

    private var paddockOverviewCard: some View {
        let summary = trackSummary
        let statColumns = Array(
            repeating: GridItem(.flexible(), spacing: OverstintSpacing.md),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            NavigationLink {
                SetupEditorDiffView(vehicle: vehicle)
            } label: {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.purple)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("track.hub.active_setup_label", language: activeLanguage))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            Text(activeSetup?.name ?? L10n.string("common.none", language: activeLanguage))
                                .font(.headline)
                                .foregroundStyle(.primary)
                        }

                        Spacer(minLength: OverstintSpacing.xs)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }

                    if let activeSetup {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: OverstintSpacing.sm) {
                                activeSetupDiffBadge(for: activeSetup)

                                if !activeSetup.isRoadBaseline,
                                   let circuit = normalizedNonEmpty(activeSetup.circuitName) {
                                    OverstintPillBadge(
                                        verbatim: circuit,
                                        systemImage: "flag.checkered",
                                        tint: .secondary
                                    )
                                }
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            LazyVGrid(columns: statColumns, alignment: .leading, spacing: OverstintSpacing.md) {
                overviewMetricTile(
                    titleKey: "track.hub.stat.track_days",
                    value: "\(summary.totalTrackDays)",
                    tint: .primary
                )

                overviewMetricTile(
                    titleKey: "track.hub.stat.sessions",
                    value: "\(summary.totalSessions)",
                    tint: .primary
                )

                overviewMetricTile(
                    titleKey: "track.hub.stat.track_usage",
                    value: OverstintFormatters.counter(
                        summary.totalTrackUsage,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    ),
                    tint: .primary
                )

                overviewMetricTile(
                    titleKey: "track.hub.stat.best_lap",
                    value: summary.overallBestLapSeconds.map { TrackEngine.formatLapTime($0) } ?? "—",
                    tint: summary.overallBestLapSeconds == nil ? .secondary : .purple
                )
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private func activeSetupDiffBadge(for setup: VehicleSetup) -> some View {
        if setup.isRoadBaseline || setup.id == roadBaseline?.id {
            OverstintPillBadge(
                titleKey: "track.setup.baseline_badge",
                systemImage: "road.lanes",
                tint: .blue
            )
        } else if let diffCount = activeSetupDiffCount {
            if diffCount == 0 {
                OverstintPillBadge(
                    titleKey: "track.setup.matches_baseline",
                    systemImage: "equal.circle",
                    tint: .secondary
                )
            } else {
                OverstintPillBadge(
                    verbatim: L10n.format(
                        "track.setup.diff_count_vs_baseline",
                        language: activeLanguage,
                        Int64(diffCount)
                    ),
                    systemImage: "arrow.left.arrow.right",
                    tint: .purple
                )
            }
        }
    }

    private func overviewMetricTile(
        titleKey: String,
        value: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.string(titleKey, language: activeLanguage))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Quick Paddock Tools Grid

    private var quickPaddockToolsGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: OverstintSpacing.md),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
        let preProgress = checklistProgress(for: preTrackChecklist)
        let postProgress = checklistProgress(for: postTrackChecklist)

        return LazyVGrid(columns: columns, spacing: OverstintSpacing.md) {
            NavigationLink {
                SetupEditorDiffView(vehicle: vehicle)
            } label: {
                paddockToolCardContent(
                    title: L10n.string("track.hub.tool.setups_diff", language: activeLanguage),
                    subtitle: setupsToolSubtitle,
                    systemImage: "slider.horizontal.3",
                    tint: .purple,
                    progress: nil
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                TrackChecklistView(vehicle: vehicle, initialPhase: .preTrack)
            } label: {
                paddockToolCardContent(
                    title: L10n.string("preset.checklist.track_ready.title", language: activeLanguage),
                    subtitle: "\(preProgress.checked)/\(preProgress.total)",
                    systemImage: "flag.checkered",
                    tint: .orange,
                    progress: preProgress
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                TrackChecklistView(vehicle: vehicle, initialPhase: .postTrack)
            } label: {
                paddockToolCardContent(
                    title: L10n.string("preset.checklist.back_to_road.title", language: activeLanguage),
                    subtitle: "\(postProgress.checked)/\(postProgress.total)",
                    systemImage: "road.lanes",
                    tint: .blue,
                    progress: postProgress
                )
            }
            .buttonStyle(.plain)

            Button {
                isShowingBriefingSheet = true
            } label: {
                paddockToolCardContent(
                    title: L10n.string("track.hub.tool.pre_circuit_briefing", language: activeLanguage),
                    subtitle: latestCircuitName
                        ?? L10n.string("track.hub.tool.briefing_hint", language: activeLanguage),
                    systemImage: "sparkles",
                    tint: .purple,
                    progress: nil
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                CircuitDatabaseView()
            } label: {
                paddockToolCardContent(
                    title: L10n.string("circuit.database.title", language: activeLanguage),
                    subtitle: L10n.string("circuit.database.hub_subtitle", language: activeLanguage),
                    systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                    tint: .teal,
                    progress: nil
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var setupsToolSubtitle: String {
        if let diffCount = activeSetupDiffCount, diffCount > 0 {
            return L10n.format(
                "track.setup.diff_count_vs_baseline",
                language: activeLanguage,
                Int64(diffCount)
            )
        }
        return L10n.format(
            "track.hub.tool.setups_count_format",
            language: activeLanguage,
            Int64(vehicle.setups.count)
        )
    }

    private func paddockToolCardContent(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        progress: (checked: Int, total: Int)?
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(spacing: OverstintSpacing.sm) {
                Image(systemName: systemImage)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(tint.opacity(0.14))
                    )
                    .accessibilityHidden(true)

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(subtitle)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let progress, progress.total > 0 {
                    let isComplete = progress.checked == progress.total
                    ProgressView(
                        value: Double(progress.checked),
                        total: Double(progress.total)
                    )
                    .tint(isComplete ? .green : tint)
                }
            }
        }
        .padding(OverstintSpacing.md)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .contentShape(Rectangle())
        .overstintSurfaceCard(cornerRadius: OverstintSpacing.controlCornerRadius)
    }

    // MARK: - Tire & Heat-Cycle Telemetry Card

    private var tireHeatCycleTelemetryCard: some View {
        let components = tireAndHeatCycleComponents

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("track.hub.tires_section.title", language: activeLanguage),
                systemImage: "flame.fill"
            )
            .font(.headline)
            .foregroundStyle(.primary)

            ForEach(Array(components.enumerated()), id: \.element.id) { index, component in
                tireTelemetryRow(for: component)

                if index < components.count - 1 {
                    Divider()
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func tireTelemetryRow(for component: MaintenanceComponent) -> some View {
        let evaluation = WearEngine.evaluate(
            component: component,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit,
            calendar: calendar
        )

        return NavigationLink {
            ComponentDetailView(vehicle: vehicle, component: component)
        } label: {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                    Image(systemName: component.category.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(evaluation.status.color)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(evaluation.status.color.opacity(0.14))
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(component.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)

                        if let compound = normalizedNonEmpty(component.tireCompound) {
                            Text(compound)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: OverstintSpacing.xs)

                    StatusBadge(status: evaluation.status, prefixLabel: component.name)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.xs) {
                        heatCycleBadge(for: component, evaluation: evaluation)

                        if component.trackWearMultiplier > 1.0 {
                            let formattedMult = component.trackWearMultiplier.formatted(
                                .number
                                    .precision(.fractionLength(0...1))
                                    .locale(locale)
                            )
                            OverstintPillBadge(
                                verbatim: L10n.format(
                                    "badge.track_multiplier_format",
                                    language: activeLanguage,
                                    formattedMult
                                ),
                                systemImage: "flag.checkered",
                                tint: .purple
                            )
                        }

                        if let wearSide = component.dominantWearSide {
                            OverstintPillBadge(
                                titleKey: wearSide.localizationKey,
                                systemImage: wearSideSymbol(for: wearSide),
                                tint: .indigo
                            )
                        }

                        if component.usesTireWarmers {
                            OverstintPillBadge(
                                titleKey: "component.track.uses_tire_warmers",
                                systemImage: "thermometer.high",
                                tint: .red
                            )
                        }
                    }
                }
            }
            .padding(.vertical, OverstintSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func heatCycleBadge(
        for component: MaintenanceComponent,
        evaluation: WearEvaluation
    ) -> some View {
        let currentCycles = max(0, component.currentHeatCycles)
        if let maxCycles = component.maxHeatCycles, maxCycles > 0 {
            let progress = evaluation.heatCycleProgress ?? (Double(currentCycles) / Double(maxCycles))
            let tint: Color = progress >= 1.0
                ? .red
                : (progress >= component.warningThresholdPct ? .orange : .secondary)

            OverstintPillBadge(
                verbatim: L10n.format(
                    "wear.trigger.heat_cycles",
                    language: activeLanguage,
                    Int64(currentCycles),
                    Int64(maxCycles)
                ),
                systemImage: "flame.fill",
                tint: tint
            )
        } else {
            OverstintPillBadge(
                verbatim: L10n.format(
                    "component.track.heat_cycles_count_format",
                    language: activeLanguage,
                    Int64(currentCycles)
                ),
                systemImage: "flame.fill",
                tint: .secondary
            )
        }
    }

    // MARK: - Track Days History Card

    private var trackDaysHistoryCard: some View {
        let days = sortedTrackDays

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Text(L10n.string("track.hub.days_section.title", language: activeLanguage))
                    .font(.headline)

                Spacer(minLength: OverstintSpacing.xs)

                Button {
                    isShowingNewTrackDaySheet = true
                } label: {
                    Label(
                        L10n.string("track.hub.new_day_button", language: activeLanguage),
                        systemImage: "plus.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                }
            }

            if days.isEmpty {
                ContentUnavailableView {
                    Label(
                        L10n.string("track.hub.days.empty_title", language: activeLanguage),
                        systemImage: "flag.checkered.2.crossed"
                    )
                } description: {
                    Text(L10n.string("track.hub.days.empty_subtitle", language: activeLanguage))
                } actions: {
                    Button {
                        isShowingNewTrackDaySheet = true
                    } label: {
                        Label(
                            L10n.string("track.hub.days.empty_cta", language: activeLanguage),
                            systemImage: "plus.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, OverstintSpacing.sm)
            } else {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, trackDay in
                    trackDayRow(for: trackDay)

                    if index < days.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func trackDayRow(for trackDay: TrackDay) -> some View {
        let bestLap = TrackEngine.bestLapSeconds(for: trackDay).map { TrackEngine.formatLapTime($0) }
        let totalCost = trackDay.registrationCost + trackDay.logisticsCost
        let metricColumns = Array(
            repeating: GridItem(.flexible(), spacing: OverstintSpacing.sm),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 3
        )

        return NavigationLink {
            TrackDayDetailView(vehicle: vehicle, trackDay: trackDay, aiService: aiService)
        } label: {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trackDay.circuitName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)

                        Text(
                            trackDay.date.formatted(
                                Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: OverstintSpacing.xs)

                    OverstintPillBadge(
                        titleKey: trackDay.multiplierApplied
                            ? "track.day.wear_applied_badge"
                            : "track.hub.wear_pending_badge",
                        systemImage: trackDay.multiplierApplied
                            ? "checkmark.seal.fill"
                            : "clock.badge.exclamationmark",
                        tint: trackDay.multiplierApplied
                            ? .green
                            : (trackDay.trackUsageAmount > 0 ? .orange : .secondary)
                    )

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                        .accessibilityHidden(true)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.xs) {
                        OverstintPillBadge(
                            titleKey: trackDay.weatherCondition.localizationKey,
                            systemImage: weatherSymbol(for: trackDay.weatherCondition),
                            tint: .cyan
                        )

                        OverstintPillBadge(
                            verbatim: L10n.format(
                                "track.day.sessions.count_format",
                                language: activeLanguage,
                                Int64(trackDay.sessions.count)
                            ),
                            systemImage: "stopwatch",
                            tint: .purple
                        )
                    }
                }

                LazyVGrid(columns: metricColumns, alignment: .leading, spacing: OverstintSpacing.sm) {
                    trackDayMetricCell(
                        titleKey: "track.hub.day.usage_label",
                        value: OverstintFormatters.counter(
                            trackDay.trackUsageAmount,
                            unit: vehicle.usageUnit,
                            language: activeLanguage
                        ),
                        valueTint: .primary
                    )

                    trackDayMetricCell(
                        titleKey: "track.hub.day.best_lap_label",
                        value: bestLap ?? "—",
                        valueTint: bestLap == nil ? .secondary : .purple
                    )

                    trackDayMetricCell(
                        titleKey: "track.hub.day.cost_label",
                        value: resolvedPreferences.formatCurrency(totalCost, locale: locale),
                        valueTint: .primary
                    )
                }
            }
            .padding(.vertical, OverstintSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                trackDayToEdit = trackDay
            } label: {
                Label(
                    L10n.string("common.edit", language: activeLanguage),
                    systemImage: "pencil"
                )
            }

            Divider()

            Button(role: .destructive) {
                trackDayPendingDeletion = trackDay
            } label: {
                Label(
                    L10n.string("track.hub.delete_day.action", language: activeLanguage),
                    systemImage: "trash"
                )
            }
        }
    }

    private func trackDayMetricCell(
        titleKey: String,
        value: String,
        valueTint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.string(titleKey, language: activeLanguage))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(valueTint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Deletion & Helpers

    /// Delete dialog text. With undo data the amount is what "subtract" removes from the counter: min(usage, counter) (V12-L4).
    /// When the counter is now lower than the day's usage, the message names both amounts (clamped case).
    static func deleteDayMessage(for trackDay: TrackDay, vehicle: Vehicle, language: AppLanguage) -> String {
        var message = L10n.format(
            "track.hub.delete_day.confirm_message_format",
            language: language,
            trackDay.circuitName,
            Int64(trackDay.sessions.count)
        )
        if let undo = TrackEngine.appliedUsageUndo(for: trackDay, vehicle: vehicle) {
            let reduction = OverstintFormatters.counter(undo.counterReduction, unit: vehicle.usageUnit, language: language)
            if undo.counterReduction < trackDay.trackUsageAmount {
                let dayUsage = OverstintFormatters.counter(
                    trackDay.trackUsageAmount,
                    unit: vehicle.usageUnit,
                    language: language
                )
                message += " " + L10n.format(
                    "track.hub.delete_day.applied_clamped_message_format",
                    language: language,
                    dayUsage,
                    reduction
                )
            } else {
                message += " " + L10n.format("track.hub.delete_day.applied_message_format", language: language, reduction)
            }
            if !undo.keptComponentIDs.isEmpty {
                message += " " + L10n.string("track.hub.delete_day.kept_note", language: language)
            }
        } else if TrackEngine.isAppliedWithoutUndoData(trackDay) {
            message += " " + L10n.string("track.hub.delete_day.legacy_note", language: language)
        }
        return message
    }

    private func deleteTrackDay(_ trackDay: TrackDay, subtractingUsage: Bool) {
        trackDayPendingDeletion = nil

        let mediaPaths = collectMediaPaths(for: trackDay)

        if let appliedLog = TrackEngine.prepareTrackDayDeletion(
            trackDay,
            vehicle: vehicle,
            subtractingUsage: subtractingUsage
        ) {
            modelContext.delete(appliedLog)
        }

        vehicle.trackDays.removeAll { $0.id == trackDay.id }
        modelContext.delete(trackDay)

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            deleteErrorMessage = error.localizedDescription
            isShowingDeleteErrorAlert = true
            return
        }

        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: resolvedPreferences,
            language: activeLanguage
        )

        if !mediaPaths.isEmpty {
            Task.detached(priority: .utility) {
                await VehicleMediaCleanup.deleteFiles(at: mediaPaths)
            }
        }
    }

    private func collectMediaPaths(for trackDay: TrackDay) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for path in trackDay.sessions.flatMap(\.attachments).map(\.relativePath) {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    private func checklistProgress(for checklist: TrackChecklist?) -> (checked: Int, total: Int) {
        guard let checklist else { return (0, 0) }
        let items = checklist.items
        return (items.filter(\.isChecked).count, items.count)
    }

    private func tireCategorySortRank(_ category: ComponentCategory) -> Int {
        switch category {
        case .tiresFront: 0
        case .tiresRear: 1
        case .tireSetSummer: 2
        case .tireSetWinter: 3
        default: 4
        }
    }

    private func wearSideSymbol(for side: TireWearSide) -> String {
        switch side {
        case .left: "arrow.left.circle.fill"
        case .right: "arrow.right.circle.fill"
        case .balanced: "arrow.left.and.right.circle.fill"
        }
    }

    private func weatherSymbol(for weather: TrackWeather) -> String {
        switch weather {
        case .sunny: "sun.max.fill"
        case .cloudy: "cloud.fill"
        case .damp: "cloud.drizzle.fill"
        case .wet: "cloud.rain.fill"
        }
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
