import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// High-contrast, glove-friendly Pit Mode session logger (`REQ-23`) supporting unit-aware
/// Hot & Return tire pressures, manual best-lap entry, tire condition photos (`vehicle == nil`),
/// tire heat-cycle updates, and bilingual `PaddockAssistantAI` voice/text prefill.
struct SessionLoggerSheet: View {
    private struct FormSnapshot: Equatable {
        var sessionNumber: Int
        var recordedAt: Date
        var frontHotText: String
        var rearHotText: String
        var frontReturnText: String
        var rearReturnText: String
        var bestLapText: String
        var lapsText: String
        var minutesText: String
        var countedAsHeatCycle: Bool
        var riderFeedback: String
        var setupDeltaNotes: String
    }

    private enum PressureField: CaseIterable {
        case frontHot
        case rearHot
        case frontReturn
        case rearReturn

        var labelKey: String {
            switch self {
            case .frontHot: "track.session.pressure.hot_front"
            case .rearHot: "track.session.pressure.hot_rear"
            case .frontReturn: "track.session.pressure.return_front"
            case .rearReturn: "track.session.pressure.return_rear"
            }
        }

        var isFront: Bool {
            switch self {
            case .frontHot, .frontReturn: true
            case .rearHot, .rearReturn: false
            }
        }

        var isHot: Bool {
            switch self {
            case .frontHot, .rearHot: true
            case .frontReturn, .rearReturn: false
            }
        }
    }

    private static let maxPhotoCount = 4
    private static let sessionNumberRange = 1...99
    private static let validPressureBarRange: ClosedRange<Double> = 0.1...10.0

    let vehicle: Vehicle
    let trackDay: TrackDay
    let sessionToEdit: TrackSession?
    let aiService: any LocalAIServiceProviding
    let onSaved: (@MainActor (TrackSession) -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()

    // Pit Mode state
    @State private var isPitMode: Bool = true

    // Session fields
    @State private var sessionNumber: Int = 1
    @State private var recordedAt: Date = .now
    @State private var frontHotText: String = ""
    @State private var rearHotText: String = ""
    @State private var frontReturnText: String = ""
    @State private var rearReturnText: String = ""
    @State private var bestLapText: String = ""
    @State private var lapsText: String = ""
    @State private var minutesText: String = ""
    @State private var countedAsHeatCycle: Bool = false
    @State private var previousCountedAsHeatCycle: Bool = false
    @State private var riderFeedback: String = ""
    @State private var setupDeltaNotes: String = ""

    // Tire photos state
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var photoPaths: [String] = []
    @State private var sessionCreatedPhotoPaths: Set<String> = []
    @State private var existingAttachmentsByPath: [String: MediaAttachment] = [:]
    @State private var removedExistingAttachments: [MediaAttachment] = []
    @State private var photoImportTask: Task<Void, Never>?
    @State private var isImportingPhotos: Bool = false
    @State private var isShowingCamera: Bool = false
    @State private var isShowingPhotoError: Bool = false
    @State private var photoErrorMessage: String = ""

    // AI & Lifecycle state
    @State private var isShowingAISheet: Bool = false
    @State private var didInitialize: Bool = false
    @State private var initialSnapshot: FormSnapshot?
    @State private var initializedPressureUnit: TrackEngine.PressureUnitPreference?
    @State private var isSaving: Bool = false
    @State private var isCanceling: Bool = false
    @State private var didSaveTrigger: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    /// Creates a Pit Mode session logger for creating a new `TrackSession` or editing an existing one.
    init(
        vehicle: Vehicle,
        trackDay: TrackDay,
        sessionToEdit: TrackSession? = nil,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        onSaved: (@MainActor (TrackSession) -> Void)? = nil
    ) {
        self.vehicle = vehicle
        self.trackDay = trackDay
        self.sessionToEdit = sessionToEdit
        self.aiService = aiService
        self.onSaved = onSaved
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

    private var activeTemperatureUnit: TemperatureUnitPreference {
        resolvedPreferences.effectiveTemperatureUnit(locale: locale)
    }

    private var controlMinHeight: CGFloat {
        isPitMode ? PitModeTokens.minTouchTarget : 48
    }

    private var cardCornerRadius: CGFloat {
        OverstintSpacing.cardCornerRadius
    }

    private var resolvedSetup: VehicleSetup? {
        let setupID = trackDay.appliedSetupID ?? vehicle.activeSetupID
        guard let setupID else { return nil }
        return vehicle.setups.first { $0.id == setupID }
    }

    private var eligibleHeatCycleComponents: [MaintenanceComponent] {
        vehicle.components.filter { component in
            TrackEngine.shouldCountHeatCycle(
                category: component.category,
                maxHeatCycles: component.maxHeatCycles,
                isActive: component.isActive,
                isPaused: component.isPaused
            )
        }
    }

    private var parsedFrontHotBar: (value: Double?, isValid: Bool) {
        parseOptionalPressureBar(frontHotText)
    }

    private var parsedRearHotBar: (value: Double?, isValid: Bool) {
        parseOptionalPressureBar(rearHotText)
    }

    private var parsedFrontReturnBar: (value: Double?, isValid: Bool) {
        parseOptionalPressureBar(frontReturnText)
    }

    private var parsedRearReturnBar: (value: Double?, isValid: Bool) {
        parseOptionalPressureBar(rearReturnText)
    }

    private var arePressuresValid: Bool {
        parsedFrontHotBar.isValid
            && parsedRearHotBar.isValid
            && parsedFrontReturnBar.isValid
            && parsedRearReturnBar.isValid
    }

    private var trimmedBestLapText: String {
        bestLapText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedBestLapSeconds: Double? {
        guard !trimmedBestLapText.isEmpty else { return nil }
        return TrackEngine.parseLapTime(trimmedBestLapText)
    }

    private var isBestLapValid: Bool {
        trimmedBestLapText.isEmpty || parsedBestLapSeconds != nil
    }

    private var parsedLaps: (value: Int?, isValid: Bool) {
        TrackEngine.parseLapCount(lapsText)
    }

    private var parsedMinutes: (value: Int?, isValid: Bool) {
        TrackEngine.parseSessionMinutes(minutesText)
    }

    private var remainingPhotoSlots: Int {
        max(0, Self.maxPhotoCount - photoPaths.count)
    }

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            sessionNumber: sessionNumber,
            recordedAt: recordedAt,
            frontHotText: frontHotText.trimmingCharacters(in: .whitespacesAndNewlines),
            rearHotText: rearHotText.trimmingCharacters(in: .whitespacesAndNewlines),
            frontReturnText: frontReturnText.trimmingCharacters(in: .whitespacesAndNewlines),
            rearReturnText: rearReturnText.trimmingCharacters(in: .whitespacesAndNewlines),
            bestLapText: trimmedBestLapText,
            lapsText: lapsText.trimmingCharacters(in: .whitespacesAndNewlines),
            minutesText: minutesText.trimmingCharacters(in: .whitespacesAndNewlines),
            countedAsHeatCycle: countedAsHeatCycle,
            riderFeedback: riderFeedback.trimmingCharacters(in: .whitespacesAndNewlines),
            setupDeltaNotes: setupDeltaNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var hasUnsavedChanges: Bool {
        if !sessionCreatedPhotoPaths.isEmpty || !removedExistingAttachments.isEmpty {
            return true
        }
        if let initialSnapshot {
            return currentSnapshot != initialSnapshot
        }
        return false
    }

    private var canSave: Bool {
        arePressuresValid
            && isBestLapValid
            && parsedLaps.isValid
            && parsedMinutes.isValid
            && !isSaving
            && !isCanceling
            && !isImportingPhotos
    }

    private var navigationTitleKey: String {
        sessionToEdit == nil ? "track.session.nav_title_new" : "track.session.nav_title_edit"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: OverstintSpacing.lg) {
                    pitModeToggleCard
                    weatherAndSetupStripIfNeeded
                    aiNoteButton
                    sessionHeaderCard
                    lapsAndTimeCard
                    pressuresCard
                    bestLapCard
                    heatCycleCard
                    notesCard
                    photosCard
                    saveButton
                }
                .padding(.horizontal, OverstintSpacing.lg)
                .padding(.vertical, OverstintSpacing.md)
            }
            .background(
                (isPitMode
                    ? PitModeTokens.highContrastBackground
                    : Color(uiColor: .systemGroupedBackground))
                .ignoresSafeArea()
            )
            .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : Color.primary)
            .navigationTitle(L10n.string(navigationTitleKey, language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        Task {
                            await cancelForm()
                        }
                    }
                    .disabled(isSaving || isCanceling)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        saveSession()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(hasUnsavedChanges || isImportingPhotos || isSaving)
            .sensoryFeedback(.success, trigger: didSaveTrigger)
            .onAppear(perform: initializeIfNeeded)
            .onChange(of: activePressureUnit) { oldUnit, newUnit in
                convertVisiblePressures(from: oldUnit, to: newUnit)
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                let items = newItems
                selectedPhotoItems = []
                startPickedPhotosImport(items)
            }
            .sheet(isPresented: $isShowingAISheet) {
                PaddockNoteAISheet(
                    pressureUnit: activePressureUnit,
                    aiService: aiService
                ) { prefill in
                    applyAIPrefill(prefill)
                }
            }
            .sheet(isPresented: $isShowingCamera) {
                CameraImagePicker(
                    onCapture: { data in
                        isShowingCamera = false
                        startCameraDataImport(data)
                    },
                    onCancel: {
                        isShowingCamera = false
                    }
                )
            }
            .alert(
                L10n.string("track.session.error.photo_title", language: activeLanguage),
                isPresented: $isShowingPhotoError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(photoErrorMessage)
            }
            .alert(
                L10n.string("track.session.error.save_title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
        .preferredColorScheme(isPitMode ? .dark : nil)
    }

    // MARK: - Pit Mode Toggle & Reference Strip

    private var pitModeToggleCard: some View {
        Button {
            withAnimation(.snappy) {
                isPitMode.toggle()
            }
        } label: {
            HStack(spacing: OverstintSpacing.md) {
                Image(systemName: isPitMode ? "bolt.shield.fill" : "sun.max.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(isPitMode ? Color.yellow : Color.accentColor)
                    .frame(width: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("track.pit.mode_toggle", language: activeLanguage))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : Color.primary)

                    Text(L10n.string("track.pit.mode_subtitle", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(isPitMode ? Color.white.opacity(0.76) : Color.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: isPitMode ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(isPitMode ? Color.green : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(PitModeTokens.cardPadding)
            .frame(minHeight: PitModeTokens.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPitMode ? .isSelected : [])
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    @ViewBuilder
    private var weatherAndSetupStripIfNeeded: some View {
        let hasSetupTargets = resolvedSetup.map {
            $0.targetColdFrontBar != nil
                || $0.targetColdRearBar != nil
                || $0.targetHotFrontBar != nil
                || $0.targetHotRearBar != nil
        } ?? false
        let hasWeatherOrSetup = resolvedSetup != nil
            || trackDay.ambientTempC != nil
            || trackDay.trackTempC != nil

        if hasWeatherOrSetup {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.sm) {
                        referencePill(
                            text: L10n.string(trackDay.weatherCondition.localizationKey, language: activeLanguage),
                            systemImage: weatherSymbol(for: trackDay.weatherCondition),
                            tint: .cyan
                        )

                        if let ambientTempC = trackDay.ambientTempC {
                            let formattedAmbient = OverstintFormatters.temperature(
                                fromCelsius: ambientTempC,
                                temperatureUnit: activeTemperatureUnit,
                                locale: locale
                            )
                            referencePill(
                                text: L10n.format(
                                    "track.session.weather_ambient_format",
                                    language: activeLanguage,
                                    formattedAmbient
                                ),
                                systemImage: "thermometer.medium",
                                tint: .orange
                            )
                        }

                        if let trackTempC = trackDay.trackTempC {
                            let formattedTrack = OverstintFormatters.temperature(
                                fromCelsius: trackTempC,
                                temperatureUnit: activeTemperatureUnit,
                                locale: locale
                            )
                            referencePill(
                                text: L10n.format(
                                    "track.session.weather_track_format",
                                    language: activeLanguage,
                                    formattedTrack
                                ),
                                systemImage: "road.lanes",
                                tint: .red
                            )
                        }

                        if let setup = resolvedSetup {
                            referencePill(
                                text: setup.name,
                                systemImage: "slider.horizontal.3",
                                tint: .green
                            )
                        }
                    }
                }

                if let setup = resolvedSetup, hasSetupTargets {
                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        if setup.targetColdFrontBar != nil || setup.targetColdRearBar != nil {
                            Text(
                                L10n.format(
                                    "track.session.setup_target_cold_format",
                                    language: activeLanguage,
                                    formattedOptionalPressure(setup.targetColdFrontBar),
                                    formattedOptionalPressure(setup.targetColdRearBar)
                                )
                            )
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isPitMode ? Color.white.opacity(0.88) : Color.secondary)
                        }

                        if setup.targetHotFrontBar != nil || setup.targetHotRearBar != nil {
                            Text(
                                L10n.format(
                                    "track.session.setup_target_hot_format",
                                    language: activeLanguage,
                                    formattedOptionalPressure(setup.targetHotFrontBar),
                                    formattedOptionalPressure(setup.targetHotRearBar)
                                )
                            )
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isPitMode ? Color.yellow : Color.accentColor)
                        }
                    }
                }
            }
            .padding(PitModeTokens.cardPadding)
            .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
        }
    }

    // MARK: - AI Button & Session Header

    private var aiNoteButton: some View {
        Button {
            isShowingAISheet = true
        } label: {
            HStack(spacing: OverstintSpacing.sm) {
                Image(systemName: "mic.and.signal.meter")
                    .font(.title3.weight(.semibold))
                Text(L10n.string("track.session.ai_button", language: activeLanguage))
                    .font(.headline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
        }
        .buttonStyle(.borderedProminent)
        .tint(.purple)
        .disabled(isSaving || isCanceling)
    }

    private var sessionHeaderCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            sectionHeaderLabel("track.session.section.header")

            HStack(spacing: OverstintSpacing.md) {
                Text(
                    L10n.format(
                        "track.session.field.number_format",
                        language: activeLanguage,
                        Int64(sessionNumber)
                    )
                )
                .font(
                    isPitMode
                        ? .system(size: PitModeTokens.statFontSize, weight: .bold, design: .monospaced)
                        : .title2.weight(.bold).monospacedDigit()
                )
                .monospacedDigit()

                Spacer()

                HStack(spacing: OverstintSpacing.sm) {
                    nudgeButton(
                        systemImage: "minus",
                        accessibilityLabel: L10n.string(
                            "track.session.number_decrement_accessibility",
                            language: activeLanguage
                        ),
                        isDisabled: sessionNumber <= Self.sessionNumberRange.lowerBound
                    ) {
                        sessionNumber = max(Self.sessionNumberRange.lowerBound, sessionNumber - 1)
                    }

                    nudgeButton(
                        systemImage: "plus",
                        accessibilityLabel: L10n.string(
                            "track.session.number_increment_accessibility",
                            language: activeLanguage
                        ),
                        isDisabled: sessionNumber >= Self.sessionNumberRange.upperBound
                    ) {
                        sessionNumber = min(Self.sessionNumberRange.upperBound, sessionNumber + 1)
                    }
                }
            }

            Divider()
                .overlay(isPitMode ? Color.white.opacity(0.22) : Color.primary.opacity(0.10))

            DatePicker(
                L10n.string("track.session.field.recorded_at", language: activeLanguage),
                selection: $recordedAt,
                displayedComponents: [.date, .hourAndMinute]
            )
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: controlMinHeight)
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    // MARK: - Laps and Time Card

    private var lapsAndTimeCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            sectionHeaderLabel("track.session.section.laps_time")

            usageNumberField(
                titleKey: "track.session.field.laps",
                placeholderKey: "track.session.field.laps_placeholder",
                text: $lapsText,
                isValid: parsedLaps.isValid
            )
            if !parsedLaps.isValid {
                usageInvalidLabel("track.session.laps_invalid")
            }

            usageNumberField(
                titleKey: "track.session.field.minutes",
                placeholderKey: "track.session.field.minutes_placeholder",
                text: $minutesText,
                isValid: parsedMinutes.isValid
            )
            if !parsedMinutes.isValid {
                usageInvalidLabel("track.session.minutes_invalid")
            } else {
                Text(L10n.string("track.session.field.minutes_hint", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(isPitMode ? Color.white.opacity(0.72) : Color.secondary)
            }

            if trackDay.multiplierApplied {
                Label(
                    L10n.string("track.session.usage_locked_note", language: activeLanguage),
                    systemImage: "lock.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(isPitMode ? Color.white.opacity(0.80) : Color.secondary)
            }
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    private func usageNumberField(
        titleKey: String,
        placeholderKey: String,
        text: Binding<String>,
        isValid: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            Text(L10n.string(titleKey, language: activeLanguage))
                .font(.subheadline.weight(.semibold))
            TextField(
                L10n.string(placeholderKey, language: activeLanguage),
                text: text
            )
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(
                isPitMode
                    ? .system(size: PitModeTokens.statFontSize, weight: .bold, design: .monospaced)
                    : .title2.weight(.bold).monospacedDigit()
            )
            .monospacedDigit()
            .frame(minHeight: PitModeTokens.minTouchTarget)
            .padding(.horizontal, OverstintSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(isPitMode ? Color.white.opacity(0.10) : Color(uiColor: .tertiarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .strokeBorder(
                        isValid
                            ? (isPitMode ? Color.white.opacity(0.28) : Color.primary.opacity(0.10))
                            : Color.red,
                        lineWidth: isValid ? 1 : 2
                    )
            )
            .disabled(trackDay.multiplierApplied)
        }
    }

    private func usageInvalidLabel(_ key: String) -> some View {
        Label(
            L10n.string(key, language: activeLanguage),
            systemImage: "exclamationmark.triangle.fill"
        )
        .font(.caption.weight(.semibold))
        .foregroundStyle(.red)
    }

    // MARK: - Tire Pressures Card

    private var pressuresCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                sectionHeaderLabel("track.session.section.pressures")
                Spacer()
                Text(L10n.string(activePressureUnit.localizationKey, language: activeLanguage))
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .padding(.horizontal, OverstintSpacing.sm)
                    .padding(.vertical, OverstintSpacing.xs)
                    .background(
                        Capsule()
                            .fill(isPitMode ? Color.white.opacity(0.18) : Color.accentColor.opacity(0.14))
                    )
                    .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : Color.accentColor)
            }

            if sessionToEdit == nil,
               let setup = resolvedSetup,
               setup.targetHotFrontBar != nil || setup.targetHotRearBar != nil {
                Button {
                    applySetupHotTargets(setup)
                } label: {
                    Label(
                        L10n.string("track.session.fill_hot_targets", language: activeLanguage),
                        systemImage: "arrow.down.doc.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: controlMinHeight)
                }
                .buttonStyle(.bordered)
                .tint(isPitMode ? .yellow : .accentColor)
            }

            pressureRow(
                field: .frontHot,
                text: $frontHotText,
                parsed: parsedFrontHotBar,
                targetSuggestionBar: resolvedSetup?.targetHotFrontBar
            )

            pressureRow(
                field: .rearHot,
                text: $rearHotText,
                parsed: parsedRearHotBar,
                targetSuggestionBar: resolvedSetup?.targetHotRearBar
            )

            pressureRow(
                field: .frontReturn,
                text: $frontReturnText,
                parsed: parsedFrontReturnBar,
                targetSuggestionBar: nil
            )

            pressureRow(
                field: .rearReturn,
                text: $rearReturnText,
                parsed: parsedRearReturnBar,
                targetSuggestionBar: nil
            )

            if !arePressuresValid {
                Text(L10n.string("track.session.pressure.invalid_hint", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            }
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    private func pressureRow(
        field: PressureField,
        text: Binding<String>,
        parsed: (value: Double?, isValid: Bool),
        targetSuggestionBar: Double?
    ) -> some View {
        let label = L10n.string(field.labelKey, language: activeLanguage)
        let placeholderText: String = {
            if let targetSuggestionBar {
                return formatPressureInputNumber(
                    TrackEngine.convertPressureFromBar(targetSuggestionBar, to: activePressureUnit)
                )
            }
            return formatPressureInputNumber(activePressureUnit == .bar ? 2.10 : 30.5)
        }()

        return VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isPitMode ? Color.white.opacity(0.84) : Color.secondary)

            HStack(spacing: OverstintSpacing.sm) {
                nudgeButton(
                    systemImage: "minus",
                    accessibilityLabel: L10n.format(
                        "track.session.pressure.decrease_accessibility",
                        language: activeLanguage,
                        label
                    ),
                    isDisabled: false
                ) {
                    nudgePressure(
                        text: text,
                        deltaDisplayUnits: -pressureStep,
                        field: field,
                        seedBar: targetSuggestionBar
                    )
                }

                TextField(placeholderText, text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .font(
                        isPitMode
                            ? .system(size: PitModeTokens.statFontSize, weight: .bold, design: .monospaced)
                            : .title3.weight(.bold).monospacedDigit()
                    )
                    .monospacedDigit()
                    .frame(minHeight: controlMinHeight)
                    .padding(.horizontal, OverstintSpacing.sm)
                    .background(
                        RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                            .fill(isPitMode ? Color.white.opacity(0.10) : Color(uiColor: .tertiarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                            .strokeBorder(
                                parsed.isValid
                                    ? (isPitMode ? Color.white.opacity(0.28) : Color.primary.opacity(0.10))
                                    : Color.red,
                                lineWidth: parsed.isValid ? 1 : 2
                            )
                    )

                nudgeButton(
                    systemImage: "plus",
                    accessibilityLabel: L10n.format(
                        "track.session.pressure.increase_accessibility",
                        language: activeLanguage,
                        label
                    ),
                    isDisabled: false
                ) {
                    nudgePressure(
                        text: text,
                        deltaDisplayUnits: pressureStep,
                        field: field,
                        seedBar: targetSuggestionBar
                    )
                }
            }
        }
    }

    // MARK: - Best Lap Card

    private var bestLapCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            sectionHeaderLabel("track.session.section.best_lap")

            TextField(
                L10n.string("track.session.best_lap_placeholder", language: activeLanguage),
                text: $bestLapText
            )
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled(true)
            .textInputAutocapitalization(.never)
            .multilineTextAlignment(.center)
            .font(
                isPitMode
                    ? .system(size: PitModeTokens.statFontSize, weight: .bold, design: .monospaced)
                    : .title2.weight(.bold).monospacedDigit()
            )
            .monospacedDigit()
            .frame(minHeight: PitModeTokens.minTouchTarget)
            .padding(.horizontal, OverstintSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(isPitMode ? Color.white.opacity(0.10) : Color(uiColor: .tertiarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .strokeBorder(
                        isBestLapValid
                            ? (isPitMode ? Color.white.opacity(0.28) : Color.primary.opacity(0.10))
                            : Color.red,
                        lineWidth: isBestLapValid ? 1 : 2
                    )
            )

            if let parsedSeconds = parsedBestLapSeconds {
                let digits = preferredLapFractionDigits(for: trimmedBestLapText)
                let formattedLap = TrackEngine.formatLapTime(parsedSeconds, fractionalDigits: digits)
                Label(
                    L10n.format("track.session.best_lap_parsed_format", language: activeLanguage, formattedLap),
                    systemImage: "checkmark.circle.fill"
                )
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.green)
            } else if !trimmedBestLapText.isEmpty {
                Label(
                    L10n.string("track.session.best_lap_invalid", language: activeLanguage),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
            } else {
                Text(L10n.string("track.session.best_lap_hint", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(isPitMode ? Color.white.opacity(0.72) : Color.secondary)
            }
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    // MARK: - Tire Heat Cycles Card

    private var heatCycleCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            sectionHeaderLabel("track.session.section.heat_cycles")

            Toggle(isOn: $countedAsHeatCycle) {
                Text(L10n.string("track.session.heat_cycle_toggle", language: activeLanguage))
                    .font(.headline.weight(.semibold))
            }
            .frame(minHeight: controlMinHeight)

            Group {
                if eligibleHeatCycleComponents.isEmpty {
                    Text(L10n.string("track.session.heat_cycle_no_components", language: activeLanguage))
                } else if countedAsHeatCycle {
                    Text(
                        L10n.format(
                            "track.session.heat_cycle_count_format",
                            language: activeLanguage,
                            Int64(eligibleHeatCycleComponents.count)
                        )
                    )
                } else {
                    Text(L10n.string("track.session.heat_cycle_skipped_hint", language: activeLanguage))
                }
            }
            .font(.caption)
            .foregroundStyle(isPitMode ? Color.white.opacity(0.76) : Color.secondary)
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    // MARK: - Notes Card

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            sectionHeaderLabel("track.session.section.notes")

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("track.session.field.rider_feedback", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPitMode ? Color.white.opacity(0.80) : Color.secondary)

                TextField(
                    L10n.string("track.session.field.rider_feedback_placeholder", language: activeLanguage),
                    text: $riderFeedback,
                    axis: .vertical
                )
                .lineLimit(3...6)
                .padding(OverstintSpacing.md)
                .background(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .fill(isPitMode ? Color.white.opacity(0.10) : Color(uiColor: .tertiarySystemGroupedBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .strokeBorder(
                            isPitMode ? Color.white.opacity(0.24) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                )
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("track.session.field.setup_deltas", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPitMode ? Color.white.opacity(0.80) : Color.secondary)

                TextField(
                    L10n.string("track.session.field.setup_deltas_placeholder", language: activeLanguage),
                    text: $setupDeltaNotes,
                    axis: .vertical
                )
                .lineLimit(2...5)
                .padding(OverstintSpacing.md)
                .background(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .fill(isPitMode ? Color.white.opacity(0.10) : Color(uiColor: .tertiarySystemGroupedBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .strokeBorder(
                            isPitMode ? Color.white.opacity(0.24) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                )
            }
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    // MARK: - Tire Photos Card

    private var photosCard: some View {
        let pickLibraryTitle = L10n.string("track.session.photos.pick_library", language: activeLanguage)

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                sectionHeaderLabel("track.session.section.photos")
                Spacer()
                if isImportingPhotos {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(
                    L10n.format(
                        "track.session.photos.count_format",
                        language: activeLanguage,
                        Int64(photoPaths.count),
                        Int64(Self.maxPhotoCount)
                    )
                )
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(isPitMode ? Color.white.opacity(0.80) : Color.secondary)
            }

            HStack(spacing: OverstintSpacing.sm) {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: max(1, remainingPhotoSlots),
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label(
                        pickLibraryTitle,
                        systemImage: "photo.on.rectangle.angled"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
                }
                .buttonStyle(.bordered)
                .tint(isPitMode ? .white : .accentColor)
                .disabled(remainingPhotoSlots == 0 || isSaving || isCanceling)

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        isShowingCamera = true
                    } label: {
                        Label(
                            L10n.string("track.session.photos.take_camera", language: activeLanguage),
                            systemImage: "camera.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .tint(isPitMode ? .yellow : .accentColor)
                    .disabled(remainingPhotoSlots == 0 || isSaving || isCanceling)
                }
            }

            if !photoPaths.isEmpty {
                let columns = [
                    GridItem(.adaptive(minimum: 96, maximum: 140), spacing: OverstintSpacing.sm)
                ]
                LazyVGrid(columns: columns, spacing: OverstintSpacing.sm) {
                    ForEach(photoPaths, id: \.self) { path in
                        photoThumbnail(path: path)
                    }
                }
            }
        }
        .padding(PitModeTokens.cardPadding)
        .modifier(PitModeCardModifier(isPitMode: isPitMode, cornerRadius: cardCornerRadius))
    }

    private func photoThumbnail(path: String) -> some View {
        ZStack(alignment: .topTrailing) {
            AsyncLocalImageView(
                relativePath: path,
                maxPixelSize: 512,
                contentMode: .fill
            ) {
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(isPitMode ? Color.white.opacity(0.10) : Color(uiColor: .tertiarySystemGroupedBackground))
                    .overlay {
                        ProgressView()
                            .controlSize(.small)
                    }
            }
            .frame(height: 108)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .strokeBorder(
                        isPitMode ? Color.white.opacity(0.28) : Color.primary.opacity(0.10),
                        lineWidth: 1
                    )
            )

            Button {
                removePhoto(path: path)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.black.opacity(0.80))
                    .frame(minWidth: controlMinHeight, minHeight: controlMinHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                L10n.string("track.session.photos.remove_accessibility", language: activeLanguage)
            )
        }
    }

    private var saveButton: some View {
        Button {
            saveSession()
        } label: {
            HStack(spacing: OverstintSpacing.sm) {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                }
                Text(L10n.string("track.session.save_cta", language: activeLanguage))
                    .font(.headline.weight(.bold))
            }
            .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
        }
        .buttonStyle(.borderedProminent)
        .tint(isPitMode ? .green : .accentColor)
        .disabled(!canSave)
    }

    // MARK: - Reusable Subviews

    private func sectionHeaderLabel(_ key: String) -> some View {
        Text(L10n.string(key, language: activeLanguage))
            .font(.headline.weight(.bold))
            .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : Color.primary)
    }

    private func referencePill(text: String, systemImage: String, tint: Color) -> some View {
        OverstintPillBadge(
            verbatim: text,
            systemImage: systemImage,
            tint: isPitMode ? .white : tint
        )
    }

    private func nudgeButton(
        systemImage: String,
        accessibilityLabel: String,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .frame(
                    minWidth: PitModeTokens.minTouchTarget,
                    minHeight: PitModeTokens.minTouchTarget
                )
        }
        .buttonStyle(.bordered)
        .tint(isPitMode ? .white : .accentColor)
        .disabled(isDisabled || isSaving || isCanceling)
        .accessibilityLabel(accessibilityLabel)
    }

    private func weatherSymbol(for weather: TrackWeather) -> String {
        switch weather {
        case .sunny: "sun.max.fill"
        case .cloudy: "cloud.fill"
        case .damp: "cloud.drizzle.fill"
        case .wet: "cloud.rain.fill"
        }
    }

    // MARK: - Initialization & Pressure Helpers

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        let unit = activePressureUnit
        initializedPressureUnit = unit

        if let existing = sessionToEdit {
            sessionNumber = max(
                Self.sessionNumberRange.lowerBound,
                min(Self.sessionNumberRange.upperBound, existing.sessionNumber)
            )
            recordedAt = existing.recordedAt
            frontHotText = existing.frontPressureHotBar.map {
                formatPressureInputNumber(TrackEngine.convertPressureFromBar($0, to: unit))
            } ?? ""
            rearHotText = existing.rearPressureHotBar.map {
                formatPressureInputNumber(TrackEngine.convertPressureFromBar($0, to: unit))
            } ?? ""
            frontReturnText = existing.frontPressureReturnBar.map {
                formatPressureInputNumber(TrackEngine.convertPressureFromBar($0, to: unit))
            } ?? ""
            rearReturnText = existing.rearPressureReturnBar.map {
                formatPressureInputNumber(TrackEngine.convertPressureFromBar($0, to: unit))
            } ?? ""
            bestLapText = existing.manualBestLapSeconds.flatMap { seconds in
                seconds.isFinite && seconds > 0 ? TrackEngine.formatLapTime(seconds) : nil
            } ?? ""
            lapsText = existing.lapCount.map { String($0) } ?? ""
            minutesText = existing.durationMinutes.map { String($0) } ?? ""
            countedAsHeatCycle = existing.countedAsHeatCycle
            previousCountedAsHeatCycle = existing.countedAsHeatCycle
            riderFeedback = existing.riderFeedback ?? ""
            setupDeltaNotes = existing.setupDeltaNotes ?? ""

            let sortedAttachments = existing.attachments.sorted { $0.createdAt < $1.createdAt }
            var loadedPaths: [String] = []
            var lookup: [String: MediaAttachment] = [:]
            for attachment in sortedAttachments {
                let path = attachment.relativePath
                guard !path.isEmpty, lookup[path] == nil else { continue }
                loadedPaths.append(path)
                lookup[path] = attachment
            }
            photoPaths = loadedPaths
            existingAttachmentsByPath = lookup
        } else {
            let maxSessionNumber = trackDay.sessions.map(\.sessionNumber).max() ?? 0
            sessionNumber = min(Self.sessionNumberRange.upperBound, max(1, maxSessionNumber + 1))
            recordedAt = .now
            let previousWithMinutes = trackDay.sessions
                .filter { $0.durationMinutes != nil }
                .max { $0.sessionNumber < $1.sessionNumber }
            minutesText = previousWithMinutes?.durationMinutes.map { String($0) } ?? ""
            let hasHeatCycleTargets = !eligibleHeatCycleComponents.isEmpty
            countedAsHeatCycle = hasHeatCycleTargets
            previousCountedAsHeatCycle = false
        }

        initialSnapshot = currentSnapshot
    }

    private func convertVisiblePressures(
        from oldUnit: TrackEngine.PressureUnitPreference,
        to newUnit: TrackEngine.PressureUnitPreference
    ) {
        guard didInitialize, oldUnit != newUnit else {
            initializedPressureUnit = newUnit
            return
        }
        initializedPressureUnit = newUnit

        frontHotText = convertedPressureString(frontHotText, from: oldUnit, to: newUnit)
        rearHotText = convertedPressureString(rearHotText, from: oldUnit, to: newUnit)
        frontReturnText = convertedPressureString(frontReturnText, from: oldUnit, to: newUnit)
        rearReturnText = convertedPressureString(rearReturnText, from: oldUnit, to: newUnit)
    }

    private func convertedPressureString(
        _ raw: String,
        from oldUnit: TrackEngine.PressureUnitPreference,
        to newUnit: TrackEngine.PressureUnitPreference
    ) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let value = DashboardEngine.parseCounterInput(trimmed, locale: locale),
              value.isFinite,
              value > 0 else {
            return raw
        }
        let bar = TrackEngine.convertPressureToBar(value, from: oldUnit)
        let converted = TrackEngine.convertPressureFromBar(bar, to: newUnit)
        return formatPressureInputNumber(converted, unit: newUnit)
    }

    private var pressureStep: Double {
        activePressureUnit == .bar ? 0.05 : 0.5
    }

    private func applySetupHotTargets(_ setup: VehicleSetup) {
        if let frontBar = setup.targetHotFrontBar, frontBar.isFinite, frontBar > 0 {
            frontHotText = formatPressureInputNumber(
                TrackEngine.convertPressureFromBar(frontBar, to: activePressureUnit)
            )
        }
        if let rearBar = setup.targetHotRearBar, rearBar.isFinite, rearBar > 0 {
            rearHotText = formatPressureInputNumber(
                TrackEngine.convertPressureFromBar(rearBar, to: activePressureUnit)
            )
        }
    }

    private func nudgePressure(
        text: Binding<String>,
        deltaDisplayUnits: Double,
        field: PressureField,
        seedBar: Double?
    ) {
        let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let step = pressureStep
        let minDisplay = activePressureUnit == .bar ? 0.50 : 7.0
        let maxDisplay = activePressureUnit == .bar ? 5.00 : 72.5

        let nextValue: Double
        if trimmed.isEmpty {
            let defaultBar = seedBar ?? (field.isFront ? 2.10 : 1.90)
            let baseDisplay = TrackEngine.convertPressureFromBar(defaultBar, to: activePressureUnit)
            if seedBar != nil && field.isHot {
                nextValue = snapPressureValue(baseDisplay, step: step)
            } else {
                nextValue = snapPressureValue(baseDisplay + deltaDisplayUnits, step: step)
            }
        } else if let current = DashboardEngine.parseCounterInput(trimmed, locale: locale),
                  current.isFinite,
                  current > 0 {
            nextValue = snapPressureValue(current + deltaDisplayUnits, step: step)
        } else {
            let defaultBar = seedBar ?? (field.isFront ? 2.10 : 1.90)
            let baseDisplay = TrackEngine.convertPressureFromBar(defaultBar, to: activePressureUnit)
            nextValue = snapPressureValue(baseDisplay, step: step)
        }

        let clamped = min(maxDisplay, max(minDisplay, nextValue))
        text.wrappedValue = formatPressureInputNumber(clamped)
    }

    private func snapPressureValue(_ value: Double, step: Double) -> Double {
        ((value / step).rounded()) * step
    }

    private func parseOptionalPressureBar(_ raw: String) -> (value: Double?, isValid: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, true)
        }
        guard let parsed = DashboardEngine.parseCounterInput(trimmed, locale: locale),
              parsed.isFinite,
              parsed > 0 else {
            return (nil, false)
        }
        let bar = TrackEngine.convertPressureToBar(parsed, from: activePressureUnit)
        guard bar.isFinite, Self.validPressureBarRange.contains(bar) else {
            return (nil, false)
        }
        return (bar, true)
    }

    private func formatPressureInputNumber(
        _ value: Double,
        unit: TrackEngine.PressureUnitPreference? = nil
    ) -> String {
        let resolvedUnit = unit ?? activePressureUnit
        let digits = resolvedUnit == .bar ? 2 : 1
        return max(0, value).formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(digits))
                .locale(locale)
        )
    }

    private func formattedOptionalPressure(_ bar: Double?) -> String {
        guard let bar, bar.isFinite, bar > 0 else {
            return "—"
        }
        return OverstintFormatters.pressure(
            fromBar: bar,
            pressureUnit: activePressureUnit,
            locale: locale
        )
    }

    private func preferredLapFractionDigits(for raw: String) -> Int {
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        if let dotIndex = normalized.lastIndex(of: ".") {
            let fractionalCount = normalized.distance(from: normalized.index(after: dotIndex), to: normalized.endIndex)
            if fractionalCount >= 3 {
                return 3
            }
        }
        return 2
    }

    // MARK: - AI Prefill Application

    private func applyAIPrefill(_ prefill: PaddockSessionAIPrefill) {
        if let frontHotBar = prefill.frontPressureHotBar, frontHotBar.isFinite, frontHotBar > 0 {
            frontHotText = formatPressureInputNumber(
                TrackEngine.convertPressureFromBar(frontHotBar, to: activePressureUnit)
            )
        }
        if let rearHotBar = prefill.rearPressureHotBar, rearHotBar.isFinite, rearHotBar > 0 {
            rearHotText = formatPressureInputNumber(
                TrackEngine.convertPressureFromBar(rearHotBar, to: activePressureUnit)
            )
        }
        if let frontReturnBar = prefill.frontPressureReturnBar, frontReturnBar.isFinite, frontReturnBar > 0 {
            frontReturnText = formatPressureInputNumber(
                TrackEngine.convertPressureFromBar(frontReturnBar, to: activePressureUnit)
            )
        }
        if let rearReturnBar = prefill.rearPressureReturnBar, rearReturnBar.isFinite, rearReturnBar > 0 {
            rearReturnText = formatPressureInputNumber(
                TrackEngine.convertPressureFromBar(rearReturnBar, to: activePressureUnit)
            )
        }
        if let bestLapSeconds = prefill.manualBestLapSeconds,
           bestLapSeconds.isFinite,
           bestLapSeconds > 0 {
            bestLapText = TrackEngine.formatLapTime(bestLapSeconds)
        }
        if let incomingFeedback = sanitizedOptional(prefill.riderFeedback) {
            riderFeedback = mergeNoteText(existing: riderFeedback, incoming: incomingFeedback)
        }
        if let incomingDeltas = sanitizedOptional(prefill.setupDeltaNotes) {
            setupDeltaNotes = mergeNoteText(existing: setupDeltaNotes, incoming: incomingDeltas)
        }
    }

    private func mergeNoteText(existing: String, incoming: String) -> String {
        let trimmedExisting = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedExisting.isEmpty {
            return incoming
        }
        if trimmedExisting.localizedCaseInsensitiveContains(incoming) {
            return existing
        }
        return "\(trimmedExisting)\n\(incoming)"
    }

    // MARK: - Tire Photo Import & Cleanup

    private func startPickedPhotosImport(_ items: [PhotosPickerItem]) {
        let previousTask = photoImportTask
        photoImportTask = Task {
            if let previousTask {
                await previousTask.value
            }
            await importPickedPhotos(items)
        }
    }

    private func startCameraDataImport(_ data: Data) {
        let previousTask = photoImportTask
        photoImportTask = Task {
            if let previousTask {
                await previousTask.value
            }
            await importRawPhotoData(data)
        }
    }

    private func importPickedPhotos(_ items: [PhotosPickerItem]) async {
        guard !isCanceling else { return }
        isImportingPhotos = true
        defer { isImportingPhotos = false }

        var hadFailure = false

        for item in items {
            if Task.isCancelled || isCanceling || remainingPhotoSlots == 0 {
                break
            }

            do {
                guard let rawData = try await item.loadTransferable(type: Data.self),
                      !rawData.isEmpty else {
                    hadFailure = true
                    continue
                }

                if Task.isCancelled || isCanceling {
                    break
                }

                let savedPath = try await LocalMediaStore.shared.saveImageData(
                    rawData,
                    subdirectory: "track_sessions",
                    maxPixelSize: 1024
                )

                if Task.isCancelled || isCanceling || remainingPhotoSlots == 0 {
                    try? await LocalMediaStore.shared.delete(relativePath: savedPath)
                    break
                }

                sessionCreatedPhotoPaths.insert(savedPath)
                photoPaths.append(savedPath)
            } catch {
                hadFailure = true
            }
        }

        if hadFailure && !isCanceling {
            photoErrorMessage = L10n.string("track.session.error.photo_message", language: activeLanguage)
            isShowingPhotoError = true
        }
    }

    private func importRawPhotoData(_ data: Data) async {
        guard !isCanceling, !data.isEmpty, remainingPhotoSlots > 0 else { return }
        isImportingPhotos = true
        defer { isImportingPhotos = false }

        do {
            let savedPath = try await LocalMediaStore.shared.saveImageData(
                data,
                subdirectory: "track_sessions",
                maxPixelSize: 1024
            )

            if Task.isCancelled || isCanceling || remainingPhotoSlots == 0 {
                try? await LocalMediaStore.shared.delete(relativePath: savedPath)
                return
            }

            sessionCreatedPhotoPaths.insert(savedPath)
            photoPaths.append(savedPath)
        } catch {
            if !isCanceling {
                photoErrorMessage = L10n.string("track.session.error.photo_message", language: activeLanguage)
                isShowingPhotoError = true
            }
        }
    }

    private func removePhoto(path: String) {
        photoPaths.removeAll { $0 == path }
        if sessionCreatedPhotoPaths.remove(path) != nil {
            Task.detached(priority: .utility) {
                try? await LocalMediaStore.shared.delete(relativePath: path)
            }
        } else if let existingAttachment = existingAttachmentsByPath.removeValue(forKey: path) {
            removedExistingAttachments.append(existingAttachment)
        }
    }

    private func cancelForm() async {
        isCanceling = true
        photoImportTask?.cancel()
        if let photoImportTask {
            await photoImportTask.value
        }

        let pathsToDelete = Array(sessionCreatedPhotoPaths)
        sessionCreatedPhotoPaths.removeAll()
        photoPaths.removeAll()

        for path in pathsToDelete {
            try? await LocalMediaStore.shared.delete(relativePath: path)
        }

        dismiss()
    }

    // MARK: - Persistence & Notifications

    private func saveSession() {
        guard canSave else { return }
        isSaving = true

        let hotFrontBar = parsedFrontHotBar.value
        let hotRearBar = parsedRearHotBar.value
        let returnFrontBar = parsedFrontReturnBar.value
        let returnRearBar = parsedRearReturnBar.value
        let bestLapSeconds = parsedBestLapSeconds
        let feedback = sanitizedOptional(riderFeedback)
        let deltas = sanitizedOptional(setupDeltaNotes)
        let lapsValue = parsedLaps.value
        let minutesValue = parsedMinutes.value
        let usageLocked = trackDay.multiplierApplied
        TrackEngine.protectManualUsageBeforeSessionChange(trackDay)

        let session: TrackSession
        if let existing = sessionToEdit {
            existing.sessionNumber = sessionNumber
            existing.recordedAt = recordedAt
            existing.frontPressureHotBar = hotFrontBar
            existing.rearPressureHotBar = hotRearBar
            existing.frontPressureReturnBar = returnFrontBar
            existing.rearPressureReturnBar = returnRearBar
            existing.manualBestLapSeconds = bestLapSeconds
            existing.countedAsHeatCycle = countedAsHeatCycle
            existing.riderFeedback = feedback
            existing.setupDeltaNotes = deltas
            if !usageLocked {
                existing.lapCount = lapsValue
                existing.durationMinutes = minutesValue
            }
            session = existing

            if !previousCountedAsHeatCycle && countedAsHeatCycle {
                TrackEngine.applyHeatCycleIfNeeded(countedAsHeatCycle: true, to: vehicle.components)
            } else if previousCountedAsHeatCycle && !countedAsHeatCycle {
                TrackEngine.revertHeatCycleIfNeeded(countedAsHeatCycle: true, from: vehicle.components)
            }
        } else {
            let newSession = TrackSession(
                trackDay: trackDay,
                sessionNumber: sessionNumber,
                recordedAt: recordedAt,
                frontPressureHotBar: hotFrontBar,
                rearPressureHotBar: hotRearBar,
                frontPressureReturnBar: returnFrontBar,
                rearPressureReturnBar: returnRearBar,
                manualBestLapSeconds: bestLapSeconds,
                countedAsHeatCycle: countedAsHeatCycle,
                riderFeedback: feedback,
                setupDeltaNotes: deltas,
                lapCount: usageLocked ? nil : lapsValue,
                durationMinutes: usageLocked ? nil : minutesValue
            )
            modelContext.insert(newSession)
            trackDay.sessions.append(newSession)
            session = newSession

            TrackEngine.applyHeatCycleIfNeeded(countedAsHeatCycle: countedAsHeatCycle, to: vehicle.components)
        }

        var pathsToDeleteAfterSave: [String] = []
        for removed in removedExistingAttachments {
            pathsToDeleteAfterSave.append(removed.relativePath)
            session.attachments.removeAll { $0.id == removed.id }
            modelContext.delete(removed)
        }

        let photoCaption = L10n.string("track.session.photo_caption", language: activeLanguage)
        for path in photoPaths where existingAttachmentsByPath[path] == nil {
            // CRITICAL INVARIANT: TrackSession attachments must keep vehicle == nil and serviceLog == nil.
            let attachment = MediaAttachment(
                relativePath: path,
                caption: photoCaption,
                vehicle: nil,
                serviceLog: nil,
                trackSession: session
            )
            modelContext.insert(attachment)
            session.attachments.append(attachment)
        }

        _ = TrackEngine.refreshComputedTrackUsage(trackDay, unit: vehicle.usageUnit)

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            isSaving = false
            saveErrorMessage = L10n.string("track.session.error.save_message", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        let savedSet = Set(photoPaths)
        let orphanNewPaths = sessionCreatedPhotoPaths.subtracting(savedSet)
        let cleanupPaths = Array(Set(pathsToDeleteAfterSave).union(orphanNewPaths))
        if !cleanupPaths.isEmpty {
            Task.detached(priority: .utility) {
                for path in cleanupPaths {
                    try? await LocalMediaStore.shared.delete(relativePath: path)
                }
            }
        }
        sessionCreatedPhotoPaths.removeAll()
        removedExistingAttachments.removeAll()

        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: resolvedPreferences,
            language: activeLanguage
        )

        didSaveTrigger.toggle()
        onSaved?(session)
        dismiss()
    }

    private func sanitizedOptional(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// Applies high-contrast Pit Mode black/white card framing or standard Overstint grouped card styling.
private struct PitModeCardModifier: ViewModifier {
    let isPitMode: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if isPitMode {
            content
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
                )
        } else {
            content
                .overstintSurfaceCard(cornerRadius: cornerRadius)
        }
    }
}
