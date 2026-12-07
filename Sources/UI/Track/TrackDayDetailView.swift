import SwiftData
import SwiftUI

/// Detailed Track Day hub pushed inside `VehicleDetailView`'s `NavigationStack` (never creates an inner stack).
/// Displays Track Day telemetry, applied setup link & diff count, idempotent Track Wear application,
/// Pre-Circuit AI Briefing launcher, chronological `TrackSession` logs with Pit Mode editing and
/// media-safe deletion, and a pinned Pit Mode session logger CTA.
struct TrackDayDetailView: View {
    private struct SessionPhotoPreviewItem: Identifiable, Sendable {
        let id: UUID
        let relativePath: String
        let caption: String?
    }

    @Bindable var vehicle: Vehicle
    @Bindable var trackDay: TrackDay
    let aiService: any LocalAIServiceProviding

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()
    @State private var isShowingEditSheet: Bool = false
    @State private var isShowingCompareSheet: Bool = false
    @State private var duplicatedTrackDay: TrackDay? = nil
    @State private var isShowingBriefingSheet: Bool = false
    @State private var isShowingNewSessionSheet: Bool = false
    @State private var sessionToEdit: TrackSession?
    @State private var sessionPendingDeletion: TrackSession?
    @State private var photoPreviewItem: SessionPhotoPreviewItem?
    @State private var wearAppliedTrigger: Int = 0
    @State private var sessionDeletedToken: Int = 0
    @State private var isShowingErrorAlert: Bool = false
    @State private var errorMessage: String = ""

    /// Creates a track-day detail screen bound to a SwiftData `Vehicle` and `TrackDay`.
    init(
        vehicle: Vehicle,
        trackDay: TrackDay,
        aiService: any LocalAIServiceProviding = LocalAIService.shared
    ) {
        self._vehicle = Bindable(wrappedValue: vehicle)
        self._trackDay = Bindable(wrappedValue: trackDay)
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

    private var appliedSetup: VehicleSetup? {
        guard let setupID = trackDay.appliedSetupID else { return nil }
        return vehicle.setups.first { $0.id == setupID }
    }

    private var roadBaseline: VehicleSetup? {
        vehicle.setups.first(where: \.isRoadBaseline)
    }

    private var appliedSetupDiffCount: Int? {
        guard let appliedSetup, !appliedSetup.isRoadBaseline, let roadBaseline else {
            return nil
        }
        return TrackEngine.computeSetupDiff(
            target: appliedSetup,
            baseline: roadBaseline,
            pressureUnit: activePressureUnit,
            language: activeLanguage
        ).count
    }

    private var eligibleMultiplierComponentsCount: Int {
        vehicle.components.filter { component in
            TrackEngine.extraTrackWear(
                trackUsageAmount: 1.0,
                multiplier: component.trackWearMultiplier,
                isActive: component.isActive,
                isPaused: component.isPaused,
                trackUsageMode: vehicle.trackUsageMode
            ) > 0
        }.count
    }

    private var canApplyTrackWear: Bool {
        !trackDay.multiplierApplied
            && trackDay.trackUsageAmount > 0
            && vehicle.trackUsageMode != .roadOnly
    }

    private var bestLapFormatted: String? {
        TrackEngine.bestLapSeconds(for: trackDay).map { TrackEngine.formatLapTime($0) }
    }

    private var sortedSessions: [TrackSession] {
        trackDay.sessions.sorted { lhs, rhs in
            if lhs.sessionNumber != rhs.sessionNumber {
                return lhs.sessionNumber < rhs.sessionNumber
            }
            if lhs.recordedAt != rhs.recordedAt {
                return lhs.recordedAt < rhs.recordedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var deleteSessionConfirmationBinding: Binding<Bool> {
        Binding(
            get: { sessionPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    sessionPendingDeletion = nil
                }
            }
        )
    }

    var body: some View {
        List {
            Section {
                overviewTelemetryRow
                appliedSetupNavigationRow
            }

            Section {
                trackWearRow
            }

            Section {
                briefingActionRow
            }

            sessionsSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(trackDay.circuitName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        isShowingEditSheet = true
                    } label: {
                        Label(
                            L10n.string("common.edit", language: activeLanguage),
                            systemImage: "pencil"
                        )
                    }

                    Button {
                        isShowingCompareSheet = true
                    } label: {
                        Label(
                            L10n.string("track.compare.action", language: activeLanguage),
                            systemImage: "arrow.left.arrow.right"
                        )
                    }

                    Button {
                        duplicateTrackDay()
                    } label: {
                        Label(
                            L10n.string("track.day.repeat_action", language: activeLanguage),
                            systemImage: "doc.on.doc"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            pitModeBottomBar
        }
        .sheet(isPresented: $isShowingEditSheet) {
            TrackDayFormSheet(vehicle: vehicle, trackDayToEdit: trackDay)
        }
        .sheet(isPresented: $isShowingCompareSheet) {
            TrackDayComparisonSheet(vehicle: vehicle, primaryDay: trackDay)
        }
        .sheet(item: $duplicatedTrackDay) { duplicated in
            TrackDayFormSheet(vehicle: vehicle, trackDayToEdit: duplicated)
        }
        .sheet(isPresented: $isShowingBriefingSheet) {
            CircuitBriefingSheet(
                vehicle: vehicle,
                initialCircuitName: trackDay.circuitName,
                weatherCondition: trackDay.weatherCondition,
                ambientTempC: trackDay.ambientTempC,
                trackTempC: trackDay.trackTempC,
                activeSetup: appliedSetup,
                aiService: aiService
            )
        }
        .sheet(isPresented: $isShowingNewSessionSheet) {
            SessionLoggerSheet(
                vehicle: vehicle,
                trackDay: trackDay,
                aiService: aiService
            )
        }
        .sheet(item: $sessionToEdit) { session in
            SessionLoggerSheet(
                vehicle: vehicle,
                trackDay: trackDay,
                sessionToEdit: session,
                aiService: aiService
            )
        }
        .sheet(item: $photoPreviewItem) { item in
            SessionPhotoPreviewSheet(
                relativePath: item.relativePath,
                caption: item.caption,
                language: activeLanguage
            )
        }
        .alert(
            L10n.string("track.day.session.delete_title", language: activeLanguage),
            isPresented: deleteSessionConfirmationBinding,
            presenting: sessionPendingDeletion
        ) { session in
            Button(
                L10n.string("track.day.session.delete_action", language: activeLanguage),
                role: .destructive
            ) {
                deleteSession(session)
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {
                sessionPendingDeletion = nil
            }
        } message: { session in
            Text(
                L10n.format(
                    "track.day.session.delete_message",
                    language: activeLanguage,
                    Int64(session.sessionNumber)
                )
            )
        }
        .alert(
            L10n.string("track.day.detail.error_title", language: activeLanguage),
            isPresented: $isShowingErrorAlert
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
        .sensoryFeedback(.success, trigger: wearAppliedTrigger)
        .sensoryFeedback(.warning, trigger: sessionDeletedToken)
    }

    // MARK: - Overview Section Rows

    private var overviewTelemetryRow: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(trackDay.circuitName)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)

                Text(
                    trackDay.date.formatted(
                        Date.FormatStyle(date: .long, time: .omitted).locale(locale)
                    )
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            OverstintFlowLayout(
                horizontalSpacing: OverstintSpacing.sm,
                verticalSpacing: OverstintSpacing.xs
            ) {
                OverstintPillBadge(
                    titleKey: trackDay.weatherCondition.localizationKey,
                    systemImage: weatherSymbol(for: trackDay.weatherCondition),
                    tint: .cyan
                )

                if let ambientTempC = trackDay.ambientTempC {
                    let ambientText = resolvedPreferences.formatTemperature(
                        fromCelsius: ambientTempC,
                        locale: locale
                    )
                    OverstintPillBadge(
                        verbatim: L10n.format(
                            "track.briefing.header.ambient_format",
                            language: activeLanguage,
                            ambientText
                        ),
                        systemImage: "thermometer.medium",
                        tint: .orange
                    )
                }

                if let trackTempC = trackDay.trackTempC {
                    let trackText = resolvedPreferences.formatTemperature(
                        fromCelsius: trackTempC,
                        locale: locale
                    )
                    OverstintPillBadge(
                        verbatim: L10n.format(
                            "track.briefing.header.track_format",
                            language: activeLanguage,
                            trackText
                        ),
                        systemImage: "road.lanes",
                        tint: .red
                    )
                }
            }

            Divider()

            let columns = [
                GridItem(.flexible(), spacing: OverstintSpacing.md),
                GridItem(.flexible(), spacing: OverstintSpacing.md)
            ]

            LazyVGrid(columns: columns, alignment: .leading, spacing: OverstintSpacing.md) {
                metricCell(
                    titleKey: "track.day.detail.metric.usage",
                    value: OverstintFormatters.counter(
                        trackDay.trackUsageAmount,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    ),
                    subtitle: nil,
                    valueColor: .primary
                )

                metricCell(
                    titleKey: "track.day.detail.metric.best_lap",
                    value: bestLapFormatted ?? "—",
                    subtitle: nil,
                    valueColor: bestLapFormatted == nil ? .secondary : .purple
                )
            }

            Divider()

            let totalCost = trackDay.registrationCost + trackDay.logisticsCost
            let regFormatted = resolvedPreferences.formatCurrency(trackDay.registrationCost, locale: locale)
            let logFormatted = resolvedPreferences.formatCurrency(trackDay.logisticsCost, locale: locale)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("track.day.detail.metric.total_cost", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(resolvedPreferences.formatCurrency(totalCost, locale: locale))
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)

                Text(
                    L10n.format(
                        "track.day.detail.metric.cost_breakdown_format",
                        language: activeLanguage,
                        regFormatted,
                        logFormatted
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if let notes = normalizedNonEmpty(trackDay.notes) {
                Divider()

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("track.day.detail.notes_label", language: activeLanguage))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    private var appliedSetupNavigationRow: some View {
        NavigationLink {
            SetupEditorDiffView(vehicle: vehicle)
        } label: {
            HStack(spacing: OverstintSpacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("track.day.detail.metric.applied_setup", language: activeLanguage))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text(appliedSetup?.name ?? L10n.string("common.none", language: activeLanguage))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }

                Spacer()

                if let appliedSetup {
                    if appliedSetup.isRoadBaseline {
                        OverstintPillBadge(
                            titleKey: "track.setup.baseline_badge",
                            systemImage: "road.lanes",
                            tint: .blue
                        )
                    } else if let diffCount = appliedSetupDiffCount {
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
            }
            .padding(.vertical, 2)
        }
    }

    private func metricCell(
        titleKey: String,
        value: String,
        subtitle: String?,
        valueColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.string(titleKey, language: activeLanguage))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(valueColor)

            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Idempotent Apply Track Wear Card

    private var trackWearRow: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(spacing: OverstintSpacing.sm) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.headline)
                    .foregroundStyle(trackDay.multiplierApplied ? Color.green : Color.orange)
                    .accessibilityHidden(true)

                Text(L10n.string("track.day.wear_card.title", language: activeLanguage))
                    .font(.headline)

                Spacer()

                if trackDay.multiplierApplied {
                    OverstintPillBadge(
                        titleKey: "track.day.wear_applied_badge",
                        systemImage: "checkmark.seal.fill",
                        tint: .green
                    )
                }
            }

            calculationLines

            if trackDay.multiplierApplied {
                Text(L10n.string("track.day.wear_applied_subtitle", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if vehicle.trackUsageMode == .roadOnly {
                    Text(L10n.string("track.day.wear_card.explanation_road_only", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if trackDay.trackUsageAmount <= 0 {
                    Text(L10n.string("track.day.wear_card.explanation_zero_usage", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    let usageFormatted = OverstintFormatters.counter(
                        trackDay.trackUsageAmount,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    )
                    Text(
                        L10n.format(
                            "track.day.wear_card.explanation_format",
                            language: activeLanguage,
                            usageFormatted,
                            Int64(eligibleMultiplierComponentsCount)
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    applyTrackWear()
                } label: {
                    Label(
                        L10n.string("track.day.wear_card.apply_button", language: activeLanguage),
                        systemImage: "bolt.badge.clock.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(!canApplyTrackWear)
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    // MARK: - Pre-Circuit Briefing Card

    private var briefingActionRow: some View {
        Button {
            isShowingBriefingSheet = true
        } label: {
            HStack(spacing: OverstintSpacing.md) {
                Image(systemName: "sparkles")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.purple)
                    .frame(width: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("track.day.briefing_button", language: activeLanguage))
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(L10n.string("track.day.briefing_subtitle", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, OverstintSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sessions Section

    @ViewBuilder
    private var sessionsSection: some View {
        Section {
            if sortedSessions.isEmpty {
                emptySessionsRow
            } else {
                ForEach(sortedSessions, id: \.id) { session in
                    sessionRow(for: session)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                sessionPendingDeletion = session
                            } label: {
                                Label(
                                    L10n.string("track.day.session.delete_action", language: activeLanguage),
                                    systemImage: "trash"
                                )
                            }
                        }
                        .contextMenu {
                            Button {
                                sessionToEdit = session
                            } label: {
                                Label(
                                    L10n.string("common.edit", language: activeLanguage),
                                    systemImage: "pencil"
                                )
                            }

                            Divider()

                            Button(role: .destructive) {
                                sessionPendingDeletion = session
                            } label: {
                                Label(
                                    L10n.string("track.day.session.delete_action", language: activeLanguage),
                                    systemImage: "trash"
                                )
                            }
                        }
                }
            }
        } header: {
            HStack {
                Text(L10n.string("track.day.sessions.section_title", language: activeLanguage))
                Spacer()
                if !sortedSessions.isEmpty {
                    Text(
                        L10n.format(
                            "track.day.sessions.count_format",
                            language: activeLanguage,
                            Int64(sortedSessions.count)
                        )
                    )
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.purple)
                }
            }
        }
    }

    private var emptySessionsRow: some View {
        VStack(spacing: OverstintSpacing.md) {
            Image(systemName: "stopwatch")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text(L10n.string("track.day.sessions.empty_title", language: activeLanguage))
                .font(.headline)
                .multilineTextAlignment(.center)

            Text(L10n.string("track.day.sessions.empty_subtitle", language: activeLanguage))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                isShowingNewSessionSheet = true
            } label: {
                Label(
                    L10n.string("track.day.sessions.empty_cta", language: activeLanguage),
                    systemImage: "bolt.shield.fill"
                )
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, OverstintSpacing.md)
                .padding(.vertical, OverstintSpacing.xs)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, OverstintSpacing.md)
    }

    private func lapsAndMinutesLine(for session: TrackSession) -> String? {
        var parts: [String] = []
        if let laps = session.lapCount {
            parts.append(L10n.format("track.day.session.laps_format", language: activeLanguage, Int64(laps)))
        }
        if let minutes = session.durationMinutes {
            parts.append(L10n.format("track.day.session.minutes_format", language: activeLanguage, Int64(minutes)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var calculationLines: some View {
        let laps = TrackEngine.totalLaps(trackDay.sessions.map(\.lapCount))
        let minutes = TrackEngine.totalMinutes(trackDay.sessions.map(\.durationMinutes))
        if let lengthMeters = trackDay.circuitLengthMeters,
           laps > 0,
           let distanceKm = TrackEngine.distanceKm(lengthMeters: lengthMeters, totalLaps: laps) {
            let isMiles = vehicle.usageUnit == .miles
            let distanceText = OverstintFormatters.counter(
                isMiles ? distanceKm * 1000.0 / TrackEngine.metersPerMile : distanceKm,
                unit: isMiles ? .miles : .kilometers,
                language: activeLanguage
            )
            let lapLengthNumber = (lengthMeters / 1000.0)
                .formatted(.number.precision(.fractionLength(3)).locale(locale))
            Text(
                L10n.format(
                    "track.day.distance_from_laps_format",
                    language: activeLanguage,
                    Int64(laps),
                    "\(lapLengthNumber) km",
                    distanceText
                )
            )
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if minutes > 0 {
            let hoursText = OverstintFormatters.counter(
                Double(minutes) / 60.0,
                unit: .hours,
                language: activeLanguage
            )
            Text(
                L10n.format(
                    "track.day.time_from_minutes_format",
                    language: activeLanguage,
                    Int64(minutes),
                    hoursText
                )
            )
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sessionRow(for session: TrackSession) -> some View {
        let sortedAttachments = session.attachments.sorted { $0.createdAt < $1.createdAt }

        return VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Button {
                sessionToEdit = session
            } label: {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                L10n.format(
                                    "track.day.session.number_format",
                                    language: activeLanguage,
                                    Int64(session.sessionNumber)
                                )
                            )
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)

                            Text(
                                session.recordedAt.formatted(
                                    Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)

                            if let lapsMinutesLine = lapsAndMinutesLine(for: session) {
                                Text(lapsMinutesLine)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        if let lapSeconds = session.manualBestLapSeconds,
                           lapSeconds.isFinite,
                           lapSeconds > 0 {
                            OverstintPillBadge(
                                verbatim: TrackEngine.formatLapTime(lapSeconds),
                                systemImage: "stopwatch.fill",
                                tint: .purple
                            )
                        }

                        if session.countedAsHeatCycle {
                            OverstintPillBadge(
                                titleKey: "track.day.session.heat_cycle_badge",
                                systemImage: "flame.fill",
                                tint: .orange
                            )
                        }
                    }

                    if let hotText = formattedPressurePair(
                        frontBar: session.frontPressureHotBar,
                        rearBar: session.rearPressureHotBar
                    ) {
                        labeledPressureLine(
                            labelKey: "track.day.session.pressures_hot_label",
                            valueText: hotText
                        )
                    }

                    if let returnText = formattedPressurePair(
                        frontBar: session.frontPressureReturnBar,
                        rearBar: session.rearPressureReturnBar
                    ) {
                        labeledPressureLine(
                            labelKey: "track.day.session.pressures_return_label",
                            valueText: returnText
                        )
                    }

                    if let feedback = normalizedNonEmpty(session.riderFeedback) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("track.day.session.feedback_label", language: activeLanguage))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(feedback)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let deltas = normalizedNonEmpty(session.setupDeltaNotes) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("track.day.session.setup_deltas_label", language: activeLanguage))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(deltas)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !sortedAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.sm) {
                        ForEach(sortedAttachments, id: \.id) { attachment in
                            Button {
                                photoPreviewItem = SessionPhotoPreviewItem(
                                    id: attachment.id,
                                    relativePath: attachment.relativePath,
                                    caption: normalizedNonEmpty(attachment.caption)
                                )
                            } label: {
                                AsyncLocalImageView(
                                    relativePath: attachment.relativePath,
                                    maxPixelSize: 256,
                                    contentMode: .fill
                                ) {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                                        .overlay {
                                            Image(systemName: "photo")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                }
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    private func labeledPressureLine(labelKey: String, valueText: String) -> some View {
        HStack(spacing: OverstintSpacing.xs) {
            Text(L10n.string(labelKey, language: activeLanguage))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(valueText)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }

    // MARK: - Bottom Pit Mode CTA

    private var pitModeBottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                isShowingNewSessionSheet = true
            } label: {
                HStack(spacing: OverstintSpacing.sm) {
                    Image(systemName: "bolt.shield.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.yellow)
                        .accessibilityHidden(true)

                    Text(L10n.string("track.day.pit_mode_cta", language: activeLanguage))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(PitModeTokens.highContrastForeground)
                }
                .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .fill(PitModeTokens.highContrastBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.string("accessibility.hint.open_pit_mode", language: activeLanguage))
            .padding(.horizontal, OverstintSpacing.lg)
            .padding(.vertical, OverstintSpacing.sm)
        }
        .background(.bar)
    }

    // MARK: - Actions & Formatting Helpers

    private func applyTrackWear() {
        guard canApplyTrackWear else { return }
        TrackEngine.applyTrackDay(trackDay, to: vehicle)

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
            isShowingErrorAlert = true
            return
        }

        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: resolvedPreferences,
            language: activeLanguage
        )
        wearAppliedTrigger += 1
    }

    private func deleteSession(_ session: TrackSession) {
        sessionPendingDeletion = nil

        TrackEngine.revertHeatCycleIfNeeded(
            countedAsHeatCycle: session.countedAsHeatCycle,
            from: vehicle.components
        )
        let mediaPaths = session.attachments.map(\.relativePath)

        TrackEngine.protectManualUsageBeforeSessionChange(trackDay)
        trackDay.sessions.removeAll { $0.id == session.id }
        modelContext.delete(session)
        _ = TrackEngine.refreshComputedTrackUsage(trackDay, unit: vehicle.usageUnit)

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
            isShowingErrorAlert = true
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
        sessionDeletedToken += 1
    }

    private func formattedPressurePair(frontBar: Double?, rearBar: Double?) -> String? {
        let front = positiveFiniteOrNil(frontBar).map {
            resolvedPreferences.formatPressure(fromBar: $0, locale: locale)
        }
        let rear = positiveFiniteOrNil(rearBar).map {
            resolvedPreferences.formatPressure(fromBar: $0, locale: locale)
        }

        switch (front, rear) {
        case let (f?, r?):
            return L10n.format(
                "track.day.session.pressure_pair_format",
                language: activeLanguage,
                f,
                r
            )
        case let (f?, nil):
            return L10n.format(
                "track.briefing.pressure_front",
                language: activeLanguage,
                f
            )
        case let (nil, r?):
            return L10n.format(
                "track.briefing.pressure_rear",
                language: activeLanguage,
                r
            )
        case (nil, nil):
            return nil
        }
    }

    private func positiveFiniteOrNil(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    private func duplicateTrackDay() {
        let copy = TrackDay(
            vehicle: vehicle,
            circuitName: trackDay.circuitName,
            date: .now,
            trackUsageAmount: 0,
            ambientTempC: trackDay.ambientTempC,
            trackTempC: trackDay.trackTempC,
            weatherCondition: trackDay.weatherCondition,
            appliedSetupID: trackDay.appliedSetupID,
            registrationCost: trackDay.registrationCost,
            logisticsCost: trackDay.logisticsCost,
            notes: trackDay.notes
        )
        modelContext.insert(copy)
        vehicle.trackDays.append(copy)
        do {
            try modelContext.save()
            duplicatedTrackDay = copy
        } catch {
            errorMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func weatherSymbol(for weather: TrackWeather) -> String {
        switch weather {
        case .sunny: "sun.max.fill"
        case .cloudy: "cloud.fill"
        case .damp: "cloud.drizzle.fill"
        case .wet: "cloud.rain.fill"
        }
    }
}

/// Full-screen modal photo preview displaying a high-resolution tire wear `TrackSession` attachment.
private struct SessionPhotoPreviewSheet: View {
    let relativePath: String
    let caption: String?
    let language: AppLanguage

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()

                AsyncLocalImageView(
                    relativePath: relativePath,
                    maxPixelSize: 2048,
                    contentMode: .fit
                ) {
                    ProgressView()
                        .tint(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(OverstintSpacing.md)

                if let caption, !caption.isEmpty {
                    Text(caption)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, OverstintSpacing.lg)
                        .padding(.vertical, OverstintSpacing.sm)
                        .overstintGlassPill()
                        .padding(.bottom, OverstintSpacing.lg)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.done", language: language)) {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .tint(.white)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }
}
