import Charts
import SwiftData
import SwiftUI

/// Spend & Ownership Analytics screen (`REQ-19`) powered by `AnalyticsEngine`,
/// `AppPreferences`, native Swift Charts (`SectorMark` + `BarMark`), and `GarageInsightsAI`.
struct AnalyticsView: View {
    @Query(sort: \Vehicle.createdAt, order: .reverse) private var vehicles: [Vehicle]

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppPreferences.self) private var preferences: AppPreferences?
    @Environment(AppRouter.self) private var router: AppRouter?

    @ScaledMetric(relativeTo: .caption) private var kpiIconSize: CGFloat = 24

    @State private var selectedPeriod: AnalyticsPeriod = .oneYear
    @State private var selectedVehicleID: UUID?
    @State private var includeTrackSeason: Bool = true
    @State private var insightsResult: GarageInsightsResult?
    @State private var isLoadingInsights: Bool = false
    @State private var activeInsightsRequestID: UUID?
    @State private var manualRefreshToken: Int = 0
    @State private var lastConsumedRefreshToken: Int = 0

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

    private var effectiveCurrencyCode: String {
        preferences?.effectiveCurrencyCode(locale: locale)
            ?? OverstintFormatters.effectiveCurrencyCode(locale: locale)
    }

    var body: some View {
        NavigationStack {
            Group {
                if vehicles.isEmpty {
                    emptyStateView
                } else {
                    populatedAnalyticsView
                }
            }
            .navigationTitle(L10n.string("tab.analytics", language: activeLanguage))
            .onChange(of: vehicles.map(\.id)) { _, newIDs in
                if let currentID = selectedVehicleID, !newIDs.contains(currentID) {
                    selectedVehicleID = nil
                }
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                L10n.string("analytics.empty.title", language: activeLanguage),
                systemImage: "chart.xyaxis.line"
            )
        } description: {
            Text(L10n.string("analytics.empty.subtitle", language: activeLanguage))
        } actions: {
            if let router {
                Button {
                    router.isShowingAddVehicle = true
                } label: {
                    Label(
                        L10n.string("garage.action.add_vehicle", language: activeLanguage),
                        systemImage: "plus.circle.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - Populated Analytics

    private var populatedAnalyticsView: some View {
        let activeFilterID = effectiveSelectedVehicleID
        let currencyCode = effectiveCurrencyCode
        let referenceDate = Date.now
        let vehicleSnapshots = vehicles.map {
            AnalyticsVehicleInput(vehicle: $0, referenceDate: referenceDate, calendar: calendar)
        }
        let targetSnapshots = activeFilterID.map { id in
            vehicleSnapshots.filter { $0.id == id }
        } ?? vehicleSnapshots
        let hasMixedUnits = Set(targetSnapshots.map(\.usageUnit)).count > 1

        let report = AnalyticsEngine.evaluate(
            vehicles: vehicleSnapshots,
            selectedVehicleID: activeFilterID,
            period: selectedPeriod,
            includeTrackSeason: includeTrackSeason,
            referenceDate: referenceDate,
            calendar: calendar
        )
        let filteredTrackDays = scopedTrackDays(
            selectedVehicleID: activeFilterID,
            period: selectedPeriod,
            referenceDate: referenceDate
        )

        let cacheKey = GarageInsightsAI.makeCacheKey(
            period: report.period,
            selectedVehicleID: activeFilterID,
            includeTrackSeason: report.includeTrackSeason,
            language: activeLanguage,
            currencyCode: currencyCode,
            report: report
        )
        let insightsTaskID = makeInsightsTaskID(
            cacheKey: cacheKey,
            targetVehicles: targetSnapshots,
            refreshToken: manualRefreshToken
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                filtersSection(report: report)

                kpiGridSection(
                    report: report,
                    currencyCode: currencyCode,
                    hasMixedUnits: hasMixedUnits
                )

                categoryBreakdownCard(
                    report: report,
                    currencyCode: currencyCode
                )

                monthlySpendCard(
                    report: report,
                    currencyCode: currencyCode
                )

                if report.kpis.hasTrackData && includeTrackSeason && !filteredTrackDays.isEmpty {
                    trackSeasonActivityCard(
                        items: Array(filteredTrackDays.prefix(5)),
                        totalTrackDayCount: filteredTrackDays.count,
                        showsVehicleName: activeFilterID == nil && vehicles.count > 1,
                        currencyCode: currencyCode
                    )
                }

                insightsCard(
                    report: report,
                    targetVehicles: targetSnapshots,
                    currencyCode: currencyCode
                )
            }
            .padding(.horizontal, OverstintSpacing.lg)
            .padding(.top, OverstintSpacing.sm)
            .padding(.bottom, OverstintSpacing.xxl)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task(id: insightsTaskID) {
            await refreshInsights(
                report: report,
                vehicles: vehicleSnapshots,
                selectedVehicleID: activeFilterID,
                currencyCode: currencyCode
            )
        }
    }

    // MARK: - Filters Section

    @ViewBuilder
    private func filtersSection(report: AnalyticsReport) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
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

            Picker(
                L10n.string("analytics.period.picker_label", language: activeLanguage),
                selection: $selectedPeriod
            ) {
                ForEach(AnalyticsPeriod.allCases) { period in
                    Text(L10n.string(period.localizationKey, language: activeLanguage))
                        .tag(period)
                }
            }
            .pickerStyle(.segmented)

            if report.kpis.hasTrackData {
                Toggle(isOn: $includeTrackSeason) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(
                            L10n.string("analytics.track_season.toggle_title", language: activeLanguage),
                            systemImage: "flag.checkered.2.crossed"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                        Text(L10n.string("analytics.track_season.toggle_subtitle", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.purple)
                .padding(OverstintSpacing.md)
                .overstintSurfaceCard()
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

    // MARK: - KPI Grid

    private var kpiGridColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible(), spacing: OverstintSpacing.md)]
        }
        return [
            GridItem(.flexible(), spacing: OverstintSpacing.md),
            GridItem(.flexible(), spacing: OverstintSpacing.md)
        ]
    }

    private func kpiGridSection(
        report: AnalyticsReport,
        currencyCode: String,
        hasMixedUnits: Bool
    ) -> some View {
        let kpis = report.kpis

        let totalSpendValue = OverstintFormatters.currency(
            kpis.totalSpend,
            currencyCode: currencyCode,
            locale: locale
        )
        let totalSpendSubtitle = activeScopeSubtitle()

        let costPerUnitValue: String
        let costPerUnitSubtitle: String
        if let costPerUnit = kpis.costPerUnit, let unit = kpis.costPerUnitUnit {
            let formattedAmount = OverstintFormatters.currency(
                costPerUnit,
                currencyCode: currencyCode,
                locale: locale
            )
            let unitSymbol = L10n.string(unit.shortUnitLocalizationKey, language: activeLanguage)
            costPerUnitValue = "\(formattedAmount) / \(unitSymbol)"
            let deltaText = OverstintFormatters.counter(
                kpis.costPerUnitUsageDelta,
                unit: unit,
                language: activeLanguage
            )
            costPerUnitSubtitle = L10n.format(
                "analytics.kpi.cost_per_unit_delta",
                language: activeLanguage,
                deltaText
            )
        } else {
            costPerUnitValue = "—"
            costPerUnitSubtitle = L10n.string(
                hasMixedUnits
                    ? "analytics.kpi.cost_per_unit_mixed_units"
                    : "analytics.kpi.cost_per_unit_no_delta",
                language: activeLanguage
            )
        }

        let savingsValue = OverstintFormatters.currency(
            kpis.totalEstimatedSavings,
            currencyCode: currencyCode,
            locale: locale
        )
        let savingsSubtitle: String
        if kpis.totalEstimatedSavings > 0 {
            let diyText = OverstintFormatters.currency(
                kpis.diyEstimatedSavings,
                currencyCode: currencyCode,
                locale: locale
            )
            let warrantyText = OverstintFormatters.currency(
                kpis.warrantyCoveredSavings,
                currencyCode: currencyCode,
                locale: locale
            )
            savingsSubtitle = L10n.format(
                "analytics.kpi.savings_breakdown",
                language: activeLanguage,
                diyText,
                warrantyText
            )
        } else {
            savingsSubtitle = L10n.string("analytics.kpi.savings_empty_hint", language: activeLanguage)
        }

        let activityValue = "\(kpis.serviceLogCount)"
        let baseActivitySubtitle = L10n.format(
            "analytics.kpi.activity_repairs_claims",
            language: activeLanguage,
            Int64(kpis.unexpectedRepairCount),
            Int64(kpis.warrantyClaimCount)
        )
        let activitySubtitle: String
        if report.includeTrackSeason && kpis.trackDayCount > 0 {
            let trackDaysText = L10n.format(
                "analytics.kpi.activity_track_days",
                language: activeLanguage,
                Int64(kpis.trackDayCount)
            )
            activitySubtitle = "\(baseActivitySubtitle) · \(trackDaysText)"
        } else {
            activitySubtitle = baseActivitySubtitle
        }

        return LazyVGrid(columns: kpiGridColumns, spacing: OverstintSpacing.md) {
            kpiCard(
                titleKey: "analytics.kpi.total_spend",
                value: totalSpendValue,
                subtitle: totalSpendSubtitle,
                systemImage: "banknote.fill",
                tint: .accentColor
            )

            kpiCard(
                titleKey: "analytics.kpi.cost_per_unit",
                value: costPerUnitValue,
                subtitle: costPerUnitSubtitle,
                systemImage: "gauge.with.dots.needle.67percent",
                tint: .blue
            )

            kpiCard(
                titleKey: "analytics.kpi.estimated_savings",
                value: savingsValue,
                subtitle: savingsSubtitle,
                systemImage: "checkmark.shield.fill",
                tint: .teal
            )

            kpiCard(
                titleKey: "analytics.kpi.activity_events",
                value: activityValue,
                subtitle: activitySubtitle,
                systemImage: "wrench.and.screwdriver.fill",
                tint: .orange
            )
        }
    }

    private func kpiCard(
        titleKey: String,
        value: String,
        subtitle: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        let title = L10n.string(titleKey, language: activeLanguage)

        return VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(spacing: OverstintSpacing.xs) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: kpiIconSize, height: kpiIconSize)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(tint.opacity(0.14))
                    )
                    .accessibilityHidden(true)

                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.75)
                .lineLimit(1)

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(OverstintSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overstintSurfaceCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(value), \(subtitle)")
    }

    // MARK: - Category Breakdown (SectorMark)

    private func categoryBreakdownCard(
        report: AnalyticsReport,
        currencyCode: String
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("analytics.chart.category_breakdown.title", language: activeLanguage),
                systemImage: "chart.pie.fill"
            )
            .font(.headline)

            if report.categorySlices.isEmpty {
                compactChartEmptyState(systemImage: "chart.pie")
            } else {
                Chart(report.categorySlices) { slice in
                    SectorMark(
                        angle: .value(
                            L10n.string("analytics.chart.amount_axis", language: activeLanguage),
                            slice.amount
                        ),
                        innerRadius: .ratio(0.58),
                        angularInset: 2
                    )
                    .cornerRadius(4)
                    .foregroundStyle(slice.category.chartColor)
                    .accessibilityLabel(L10n.string(slice.category.localizationKey, language: activeLanguage))
                    .accessibilityValue(
                        "\(OverstintFormatters.currency(slice.amount, currencyCode: currencyCode, locale: locale)) (\(formattedPercentage(slice.percentage)))"
                    )
                }
                .frame(height: 210)
                .chartBackground { chartProxy in
                    GeometryReader { geometry in
                        if let plotFrame = chartProxy.plotFrame {
                            let frame = geometry[plotFrame]
                            VStack(spacing: 2) {
                                Text(L10n.string("analytics.kpi.total_spend", language: activeLanguage))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                Text(
                                    OverstintFormatters.currency(
                                        report.kpis.totalSpend,
                                        currencyCode: currencyCode,
                                        locale: locale
                                    )
                                )
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(.primary)
                                .minimumScaleFactor(0.70)
                                .lineLimit(1)
                            }
                            .frame(width: frame.width * 0.50)
                            .position(x: frame.midX, y: frame.midY)
                            .accessibilityHidden(true)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    ForEach(Array(report.categorySlices.enumerated()), id: \.element.id) { index, slice in
                        categoryLegendRow(slice: slice, currencyCode: currencyCode)
                        if index < report.categorySlices.count - 1 {
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func categoryLegendRow(
        slice: AnalyticsCategorySlice,
        currencyCode: String
    ) -> some View {
        let categoryTitle = L10n.string(slice.category.localizationKey, language: activeLanguage)
        let amountText = OverstintFormatters.currency(
            slice.amount,
            currencyCode: currencyCode,
            locale: locale
        )
        let percentText = formattedPercentage(slice.percentage)
        let entriesText = L10n.format(
            "analytics.chart.entries_count",
            language: activeLanguage,
            Int64(slice.entryCount)
        )

        return HStack(alignment: .center, spacing: OverstintSpacing.sm) {
            Circle()
                .fill(slice.category.chartColor)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(categoryTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(entriesText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: OverstintSpacing.sm)

            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)

                Text(percentText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(categoryTitle)
        .accessibilityValue("\(amountText), \(percentText), \(entriesText)")
    }

    // MARK: - Monthly Spend Over Time (BarMark)

    private func monthlySpendCard(
        report: AnalyticsReport,
        currencyCode: String
    ) -> some View {
        let ordinaryLabel = L10n.string(AnalyticsSpendCategory.ordinary.localizationKey, language: activeLanguage)
        let repairLabel = L10n.string(AnalyticsSpendCategory.unexpectedRepair.localizationKey, language: activeLanguage)
        let bureaucracyLabel = L10n.string(AnalyticsSpendCategory.bureaucracy.localizationKey, language: activeLanguage)
        let trackLabel = L10n.string(AnalyticsSpendCategory.trackSeason.localizationKey, language: activeLanguage)

        let activeCategories = AnalyticsSpendCategory.allCases.filter { category in
            report.monthlySeries.contains { $0.category == category }
        }

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("analytics.chart.monthly_spend.title", language: activeLanguage),
                systemImage: "chart.bar.fill"
            )
            .font(.headline)

            if report.monthlySeries.isEmpty {
                compactChartEmptyState(systemImage: "chart.bar")
            } else {
                Chart(report.monthlySeries) { point in
                    BarMark(
                        x: .value(
                            L10n.string("analytics.chart.month_axis", language: activeLanguage),
                            point.monthStart,
                            unit: .month
                        ),
                        y: .value(
                            L10n.string("analytics.chart.amount_axis", language: activeLanguage),
                            point.amount
                        )
                    )
                    .foregroundStyle(
                        by: .value(
                            L10n.string("analytics.chart.category_axis", language: activeLanguage),
                            L10n.string(point.category.localizationKey, language: activeLanguage)
                        )
                    )
                    .cornerRadius(4)
                }
                .chartForegroundStyleScale([
                    ordinaryLabel: AnalyticsSpendCategory.ordinary.chartColor,
                    repairLabel: AnalyticsSpendCategory.unexpectedRepair.chartColor,
                    bureaucracyLabel: AnalyticsSpendCategory.bureaucracy.chartColor,
                    trackLabel: AnalyticsSpendCategory.trackSeason.chartColor
                ])
                .chartLegend(.hidden)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month, count: monthAxisStride(for: report.monthlyTotals))) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel(centered: true) {
                            if let date = value.as(Date.self) {
                                Text(
                                    date.formatted(
                                        .dateTime
                                            .month(.abbreviated)
                                            .year(.twoDigits)
                                            .locale(locale)
                                    )
                                )
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(
                                    OverstintFormatters.currency(
                                        amount,
                                        currencyCode: currencyCode,
                                        locale: locale
                                    )
                                )
                            }
                        }
                    }
                }
                .frame(height: 220)

                if !activeCategories.isEmpty {
                    monthlyLegendStrip(categories: activeCategories)
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func monthlyLegendStrip(categories: [AnalyticsSpendCategory]) -> some View {
        let columns = [GridItem(.adaptive(minimum: 120), alignment: .leading)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: OverstintSpacing.xs) {
            ForEach(categories) { category in
                HStack(spacing: OverstintSpacing.xs) {
                    Circle()
                        .fill(category.chartColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)

                    Text(L10n.string(category.localizationKey, language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func compactChartEmptyState(systemImage: String) -> some View {
        ContentUnavailableView {
            Label(
                L10n.string("analytics.chart.empty_title", language: activeLanguage),
                systemImage: systemImage
            )
        } description: {
            Text(L10n.string("analytics.chart.empty_subtitle", language: activeLanguage))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, OverstintSpacing.md)
    }

    // MARK: - Track Season Deep Links

    private func trackSeasonActivityCard(
        items: [(vehicle: Vehicle, trackDay: TrackDay)],
        totalTrackDayCount: Int,
        showsVehicleName: Bool,
        currencyCode: String
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Label(
                    L10n.string("analytics.track_season.recent_title", language: activeLanguage),
                    systemImage: "flag.checkered.2.crossed"
                )
                .font(.headline)
                .foregroundStyle(.primary)

                Spacer(minLength: OverstintSpacing.xs)

                Text(
                    L10n.format(
                        "analytics.kpi.activity_track_days",
                        language: activeLanguage,
                        Int64(totalTrackDayCount)
                    )
                )
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.purple)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                ForEach(Array(items.enumerated()), id: \.element.trackDay.id) { index, item in
                    trackSeasonDayRow(
                        item: item,
                        showsVehicleName: showsVehicleName,
                        currencyCode: currencyCode
                    )
                    if index < items.count - 1 {
                        Divider()
                    }
                }
            }

            if totalTrackDayCount > items.count {
                Text(
                    L10n.format(
                        "analytics.track_season.recent_overflow_format",
                        language: activeLanguage,
                        Int64(items.count),
                        Int64(totalTrackDayCount)
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func trackSeasonDayRow(
        item: (vehicle: Vehicle, trackDay: TrackDay),
        showsVehicleName: Bool,
        currencyCode: String
    ) -> some View {
        let trackDay = item.trackDay
        let vehicle = item.vehicle
        let trimmedCircuit = trackDay.circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayCircuit = trimmedCircuit.isEmpty
            ? L10n.string("analytics.category.track_season", language: activeLanguage)
            : trimmedCircuit
        let dateText = trackDay.date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        )
        let bestLapText = TrackEngine.bestLapSeconds(for: trackDay).map {
            TrackEngine.formatLapTime($0)
        }
        let registrationCost = trackDay.registrationCost.isFinite ? max(0, trackDay.registrationCost) : 0
        let logisticsCost = trackDay.logisticsCost.isFinite ? max(0, trackDay.logisticsCost) : 0
        let daySpendText = OverstintFormatters.currency(
            registrationCost + logisticsCost,
            currencyCode: currencyCode,
            locale: locale
        )

        let infoColumn = VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            if showsVehicleName {
                HStack(spacing: OverstintSpacing.xs) {
                    Circle()
                        .fill(Color(hex: vehicle.accentHexColor))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)

                    Text(vehicleDisplayName(for: vehicle))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
            }

            Text(displayCircuit)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)

            Text(dateText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        let spendAndLapSummary = VStack(
            alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing,
            spacing: OverstintSpacing.xs
        ) {
            Text(daySpendText)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)

            if let bestLapText {
                OverstintPillBadge(
                    verbatim: bestLapText,
                    systemImage: "stopwatch.fill",
                    tint: .purple
                )
            }
        }

        return NavigationLink {
            TrackDayDetailView(vehicle: vehicle, trackDay: trackDay)
        } label: {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                        infoColumn
                        spendAndLapSummary
                    }

                    Spacer(minLength: OverstintSpacing.xs)
                } else {
                    infoColumn

                    Spacer(minLength: OverstintSpacing.xs)

                    spendAndLapSummary
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, OverstintSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func scopedTrackDays(
        selectedVehicleID: UUID?,
        period: AnalyticsPeriod,
        referenceDate: Date
    ) -> [(vehicle: Vehicle, trackDay: TrackDay)] {
        let targetVehicles: [Vehicle]
        if let selectedVehicleID {
            targetVehicles = vehicles.filter { $0.id == selectedVehicleID }
        } else {
            targetVehicles = vehicles
        }

        let periodStart = period.startDate(relativeTo: referenceDate, calendar: calendar)
        var matches: [(vehicle: Vehicle, trackDay: TrackDay)] = []

        for vehicle in targetVehicles {
            for trackDay in vehicle.trackDays {
                if let periodStart {
                    guard trackDay.date >= periodStart && trackDay.date <= referenceDate else {
                        continue
                    }
                }
                matches.append((vehicle: vehicle, trackDay: trackDay))
            }
        }

        return matches.sorted { lhs, rhs in
            if lhs.trackDay.date != rhs.trackDay.date {
                return lhs.trackDay.date > rhs.trackDay.date
            }
            return lhs.trackDay.id.uuidString < rhs.trackDay.id.uuidString
        }
    }

    // MARK: - GarageInsightsAI Card

    private func insightsCard(
        report: AnalyticsReport,
        targetVehicles: [AnalyticsVehicleInput],
        currencyCode: String
    ) -> some View {
        let overdueNames = deduplicatedNames(targetVehicles.flatMap(\.overdueComponentNames))
        let displayedResult = insightsResult ?? GarageInsightsResult(
            insights: GarageInsightsAI.fallbackInsights(
                for: report,
                overdueComponentNames: overdueNames,
                currencyCode: currencyCode,
                language: activeLanguage,
                locale: locale
            ),
            generatedAt: .now,
            isAIGenerated: false,
            cacheKey: ""
        )

        let titleLabel = Label(
            L10n.string("analytics.insights.title", language: activeLanguage),
            systemImage: "sparkles"
        )
        .font(.headline)
        .foregroundStyle(displayedResult.isAIGenerated ? .purple : .primary)

        let modeBadge = OverstintPillBadge(
            titleKey: displayedResult.isAIGenerated
                ? "analytics.insights.badge.ai"
                : "analytics.insights.badge.offline",
            systemImage: displayedResult.isAIGenerated
                ? "sparkles"
                : "chart.line.uptrend.xyaxis",
            tint: displayedResult.isAIGenerated ? .purple : .secondary
        )

        let refreshButton = Button {
            manualRefreshToken += 1
        } label: {
            if isLoadingInsights {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(isLoadingInsights)
        .accessibilityLabel(L10n.string("analytics.insights.refresh", language: activeLanguage))
        .accessibilityHint(L10n.string("accessibility.hint.refresh_insights", language: activeLanguage))

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    titleLabel
                    HStack(spacing: OverstintSpacing.sm) {
                        modeBadge
                        Spacer(minLength: OverstintSpacing.xs)
                        refreshButton
                    }
                }
            } else {
                HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                    titleLabel
                    Spacer(minLength: OverstintSpacing.xs)
                    modeBadge
                    refreshButton
                }
            }

            if isLoadingInsights && insightsResult == nil {
                HStack(spacing: OverstintSpacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.string("analytics.insights.loading", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
            } else {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    ForEach(Array(displayedResult.insights.enumerated()), id: \.offset) { _, insight in
                        HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                            Image(systemName: displayedResult.isAIGenerated ? "sparkle" : "lightbulb.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(displayedResult.isAIGenerated ? .purple : .orange)
                                .padding(.top, 3)
                                .accessibilityHidden(true)

                            Text(insight)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if let loaded = insightsResult {
                let dateText = loaded.generatedAt.formatted(
                    Date.FormatStyle(date: .abbreviated, time: .shortened)
                        .locale(locale)
                )
                Text(
                    L10n.format(
                        loaded.isAIGenerated
                            ? "analytics.insights.footer_ai"
                            : "analytics.insights.footer_offline",
                        language: activeLanguage,
                        dateText
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    // MARK: - Helpers

    @MainActor
    private func refreshInsights(
        report: AnalyticsReport,
        vehicles: [AnalyticsVehicleInput],
        selectedVehicleID: UUID?,
        currencyCode: String
    ) async {
        let forceRefresh = manualRefreshToken != lastConsumedRefreshToken
        lastConsumedRefreshToken = manualRefreshToken

        let requestID = UUID()
        activeInsightsRequestID = requestID
        isLoadingInsights = true
        defer {
            if activeInsightsRequestID == requestID {
                isLoadingInsights = false
            }
        }

        let service = GarageInsightsAI()
        let result = await service.generateInsights(
            report: report,
            vehicles: vehicles,
            selectedVehicleID: selectedVehicleID,
            currencyCode: currencyCode,
            language: activeLanguage,
            locale: locale,
            forceRefresh: forceRefresh
        )

        guard !Task.isCancelled, activeInsightsRequestID == requestID else {
            return
        }
        insightsResult = result
    }

    private func makeInsightsTaskID(
        cacheKey: String,
        targetVehicles: [AnalyticsVehicleInput],
        refreshToken: Int
    ) -> String {
        let overdue = targetVehicles.flatMap(\.overdueComponentNames).joined(separator: ",")
        let upcoming = targetVehicles.flatMap(\.upcomingComponentNames).joined(separator: ",")
        return "\(cacheKey)#\(overdue)#\(upcoming)#\(refreshToken)"
    }

    private func activeScopeSubtitle() -> String {
        let periodLabel = L10n.string(selectedPeriod.localizationKey, language: activeLanguage)
        if let selectedID = effectiveSelectedVehicleID,
           let matched = vehicles.first(where: { $0.id == selectedID }) {
            return "\(vehicleDisplayName(for: matched)) · \(periodLabel)"
        }
        if vehicles.count == 1, let single = vehicles.first {
            return "\(vehicleDisplayName(for: single)) · \(periodLabel)"
        }
        let allLabel = L10n.string("dashboard.filter.all_vehicles", language: activeLanguage)
        return "\(allLabel) · \(periodLabel)"
    }

    private func vehicleDisplayName(for vehicle: Vehicle) -> String {
        let trimmed = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return L10n.string(vehicle.type.localizationKey, language: activeLanguage)
    }

    private func monthAxisStride(for monthlyTotals: [AnalyticsMonthlyTotal]) -> Int {
        guard let first = monthlyTotals.first?.monthStart,
              let last = monthlyTotals.last?.monthStart else {
            return 1
        }
        let spanMonths = max(1, (calendar.dateComponents([.month], from: first, to: last).month ?? 0) + 1)
        if spanMonths <= 6 { return 1 }
        if spanMonths <= 14 { return 2 }
        if spanMonths <= 26 { return 4 }
        return 6
    }

    private func formattedPercentage(_ percentage: Double) -> String {
        let ratio = max(0, percentage) / 100.0
        return ratio.formatted(
            .percent
                .precision(.fractionLength(0))
                .locale(locale)
        )
    }

    private func deduplicatedNames(_ rawNames: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in rawNames {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}

private extension AnalyticsSpendCategory {
    var chartColor: Color {
        switch self {
        case .ordinary: .blue
        case .unexpectedRepair: .orange
        case .bureaucracy: .teal
        case .trackSeason: .purple
        }
    }
}
