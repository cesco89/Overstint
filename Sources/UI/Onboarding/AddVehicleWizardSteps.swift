import SwiftUI

// MARK: - Wizard Draft Value Types

/// Pure `Sendable` onboarding draft representing a single editable `MaintenanceComponent`.
struct WizardComponentDraft: Identifiable, Sendable, Hashable {
    var id: UUID
    var category: ComponentCategory
    var name: String
    var triggerMode: TriggerMode
    var usageInterval: Double?
    var timeIntervalMonths: Int?
    var isIncluded: Bool
    var isPaused: Bool
    var trackWearMultiplier: Double
    var maxHeatCycles: Int?
    var usesTireWarmers: Bool
    var warningThresholdPct: Double
    var partNumber: String
    var technicalSpec: String
    /// Typed "used since last service" (vehicle unit); nil = calculated (total counter modulo interval).
    var usedSinceService: Double? = nil
    /// Typed "last service" date; nil = calculated from the vehicle age.
    var lastServiceDate: Date? = nil
    /// Current tyre heat cycles (asked only on track vehicles with heat-cycle tracking).
    var currentHeatCycles: Int = 0

    /// Creates a draft directly from a `PresetFactory.ComponentPreset` blueprint.
    init(preset: PresetFactory.ComponentPreset) {
        self.id = UUID()
        self.category = preset.category
        self.name = preset.localizedName
        self.triggerMode = preset.triggerMode
        self.usageInterval = preset.usageInterval
        self.timeIntervalMonths = preset.timeIntervalMonths
        self.isIncluded = true
        self.isPaused = preset.isPaused
        self.trackWearMultiplier = preset.trackWearMultiplier
        self.maxHeatCycles = preset.maxHeatCycles
        self.usesTireWarmers = preset.usesTireWarmers
        self.warningThresholdPct = preset.warningThresholdPct
        self.partNumber = ""
        self.technicalSpec = ""
    }

    /// Creates a custom component draft.
    init(
        id: UUID = UUID(),
        category: ComponentCategory = .custom,
        name: String = "",
        triggerMode: TriggerMode = .bothFirstWins,
        usageInterval: Double? = nil,
        timeIntervalMonths: Int? = 12,
        isIncluded: Bool = true,
        isPaused: Bool = false,
        trackWearMultiplier: Double = 1.0,
        maxHeatCycles: Int? = nil,
        usesTireWarmers: Bool = false,
        warningThresholdPct: Double = 0.85,
        partNumber: String = "",
        technicalSpec: String = ""
    ) {
        self.id = id
        self.category = category
        self.name = name
        self.triggerMode = triggerMode
        self.usageInterval = usageInterval
        self.timeIntervalMonths = timeIntervalMonths
        self.isIncluded = isIncluded
        self.isPaused = isPaused
        self.trackWearMultiplier = trackWearMultiplier
        self.maxHeatCycles = maxHeatCycles
        self.usesTireWarmers = usesTireWarmers
        self.warningThresholdPct = warningThresholdPct
        self.partNumber = partNumber
        self.technicalSpec = technicalSpec
    }
}

/// Pure `Sendable` onboarding draft representing road legal deadlines and warranty coverage.
struct WizardBureaucracyDraft: Sendable, Hashable {
    var hasRegistrationDate: Bool
    var registrationDate: Date
    var enableInspection: Bool
    var inspectionDate: Date
    var hasManualInspectionOverride: Bool
    var enableInsurance: Bool
    var insuranceDate: Date
    var insuranceCost: Double?
    var insuranceProvider: String
    var insurancePolicyNumber: String
    var insuranceDocumentPath: String?
    var enableRoadTax: Bool
    var roadTaxDate: Date
    var roadTaxCost: Double?
    var roadTaxDocumentPath: String?
    var enableManufacturerWarranty: Bool
    var manufacturerWarrantyDate: Date
    var manufacturerWarrantyCounterLimit: Double?
    var enableExtendedWarranty: Bool
    var extendedWarrantyDate: Date
    var extendedWarrantyCounterLimit: Double?
    var inspectionSchedule: BureaucracyEngine.ScheduledDueDate? = nil
    var inspectionChoice: BureaucracyEngine.PastDueChoice? = nil
    var inspectionCompletionDate: Date = .now
    var roadTaxSchedule: BureaucracyEngine.ScheduledDueDate? = nil
    var roadTaxChoice: BureaucracyEngine.PastDueChoice? = nil
    var hasManualRoadTaxOverride: Bool = false
    var insuranceNotes: String = ""
    var roadTaxNotes: String = ""
    /// Fields the user typed in each card: a document read later never overwrites them.
    /// Kept in the draft so they survive moving between wizard steps.
    var insuranceEditedFields: Set<DeadlineDocumentField> = []
    var roadTaxEditedFields: Set<DeadlineDocumentField> = []
    /// True once the registration date was picked by the user or read from the registration document.
    /// The untouched default (today) is not used to place a road tax receipt; everything else still uses it.
    var isRegistrationDateSet: Bool = false
    /// Payment date of the last road tax receipt read in the wizard (nil: none, or no date on it).
    var roadTaxReceiptPaymentDate: Date? = nil
    /// True while the road tax date is the one proposed from that receipt (not picked by the user).
    var isRoadTaxDateFromReceipt: Bool = false

    /// Registration date used to place a road tax receipt: nil while it is off or still the untouched default.
    var registrationDateForReceipts: Date? {
        hasRegistrationDate && isRegistrationDateSet ? registrationDate : nil
    }

    /// Builds smart bureaucracy defaults using `BureaucracyEngine` for the chosen `TrackUsageMode`.
    static func makeDefault(
        for trackUsageMode: TrackUsageMode,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WizardBureaucracyDraft {
        let isRoadLegal = BureaucracyEngine.shouldGenerateRoadDeadlines(for: trackUsageMode)
        let startDay = calendar.startOfDay(for: referenceDate)
        let oneYearAhead = calendar.date(byAdding: .year, value: 1, to: startDay) ?? startDay
        let twoYearsAhead = calendar.date(byAdding: .year, value: 2, to: startDay) ?? startDay
        let threeYearsAhead = calendar.date(byAdding: .year, value: 3, to: startDay) ?? startDay

        var draft = WizardBureaucracyDraft(
            hasRegistrationDate: isRoadLegal,
            registrationDate: startDay,
            enableInspection: isRoadLegal,
            inspectionDate: BureaucracyEngine.inspectionSchedule(
                registrationDate: startDay,
                referenceDate: referenceDate,
                calendar: calendar
            ).date,
            hasManualInspectionOverride: false,
            enableInsurance: false,
            insuranceDate: oneYearAhead,
            insuranceCost: nil,
            insuranceProvider: "",
            insurancePolicyNumber: "",
            insuranceDocumentPath: nil,
            enableRoadTax: false,
            roadTaxDate: BureaucracyEngine.roadTaxSchedule(
                registrationDate: startDay,
                referenceDate: referenceDate,
                calendar: calendar
            ).date,
            roadTaxCost: nil,
            roadTaxDocumentPath: nil,
            enableManufacturerWarranty: false,
            manufacturerWarrantyDate: twoYearsAhead,
            manufacturerWarrantyCounterLimit: nil,
            enableExtendedWarranty: false,
            extendedWarrantyDate: threeYearsAhead,
            extendedWarrantyCounterLimit: nil
        )
        draft.recalculateRoadDeadlines(referenceDate: referenceDate, calendar: calendar)
        return draft
    }

    /// Single entry point after any registration-date change. Respects manual overrides, resets an answer when the past-due date it refers to changes, and detaches the dates when the registration date is turned off.
    mutating func recalculateRoadDeadlines(referenceDate: Date = .now, calendar: Calendar = .current) {
        guard hasRegistrationDate else {
            detachFromRegistration(referenceDate: referenceDate, calendar: calendar)
            return
        }

        if hasManualInspectionOverride {
            inspectionSchedule = nil
            inspectionChoice = nil
        } else {
            let schedule = BureaucracyEngine.inspectionSchedule(
                registrationDate: registrationDate,
                referenceDate: referenceDate,
                calendar: calendar
            )
            if schedule != inspectionSchedule {
                inspectionChoice = nil
                inspectionCompletionDate = schedule.date
            }
            inspectionSchedule = schedule
            inspectionDate = schedule.date
        }

        if hasManualRoadTaxOverride {
            roadTaxSchedule = nil
            roadTaxChoice = nil
        } else {
            let schedule = BureaucracyEngine.roadTaxSchedule(
                registrationDate: registrationDate,
                referenceDate: referenceDate,
                calendar: calendar
            )
            if schedule != roadTaxSchedule {
                roadTaxChoice = nil
            }
            roadTaxSchedule = schedule
            roadTaxDate = schedule.date
        }
    }

    /// Registration date turned off: each rule-based date becomes the plain date that would be saved now
    /// (the user's answer applied). If that date is overdue, the past-due question stays for it; otherwise
    /// no question is shown. Manual dates and dates without a schedule are left untouched. Idempotent.
    private mutating func detachFromRegistration(referenceDate: Date, calendar: Calendar) {
        if !hasManualInspectionOverride, inspectionSchedule != nil {
            let current = resolvedInspectionDate(calendar: calendar)
            let detached = BureaucracyEngine.scheduleForDueDate(
                kind: .revisione,
                dueDate: current,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let newSchedule: BureaucracyEngine.ScheduledDueDate? = detached.isPastDue ? detached : nil
            if newSchedule != inspectionSchedule {
                inspectionChoice = nil
                inspectionCompletionDate = current
            }
            inspectionSchedule = newSchedule
            inspectionDate = current
        }

        if !hasManualRoadTaxOverride, roadTaxSchedule != nil {
            let current = resolvedRoadTaxDate(calendar: calendar)
            let detached = BureaucracyEngine.scheduleForDueDate(
                kind: .bollo,
                dueDate: current,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let newSchedule: BureaucracyEngine.ScheduledDueDate? = detached.isPastDue ? detached : nil
            if newSchedule != roadTaxSchedule {
                roadTaxChoice = nil
            }
            roadTaxSchedule = newSchedule
            roadTaxDate = current
        }
    }

    /// Inspection date to persist: the manual date, or the schedule resolved with the user's answer.
    func resolvedInspectionDate(calendar: Calendar = .current) -> Date {
        guard !hasManualInspectionOverride, let schedule = inspectionSchedule else { return inspectionDate }
        return BureaucracyEngine.resolveDueDate(
            kind: .revisione,
            schedule: schedule,
            choice: inspectionChoice,
            completionDate: inspectionCompletionDate,
            calendar: calendar
        )
    }

    /// Road tax date to persist: the manual date, or the schedule resolved with the user's answer.
    func resolvedRoadTaxDate(calendar: Calendar = .current) -> Date {
        guard !hasManualRoadTaxOverride, let schedule = roadTaxSchedule else { return roadTaxDate }
        return BureaucracyEngine.resolveDueDate(
            kind: .bollo,
            schedule: schedule,
            choice: roadTaxChoice,
            completionDate: roadTaxDate,
            calendar: calendar
        )
    }

    /// Due year settled by the loaded road tax receipt in the registration month, when both are known.
    func loadedRoadTaxReceiptOutcome(calendar: Calendar = .current) -> BureaucracyEngine.RoadTaxReceiptOutcome? {
        guard let registration = registrationDateForReceipts,
              let paymentDate = roadTaxReceiptPaymentDate,
              let dueMonth = BureaucracyEngine.roadTaxDueMonth(
                  registrationDate: registration,
                  recordedDueDate: nil,
                  calendar: calendar
              )
        else {
            return nil
        }
        return BureaucracyEngine.roadTaxReceiptOutcome(paymentDate: paymentDate, dueMonth: dueMonth, calendar: calendar)
    }

    /// Call after `recalculateRoadDeadlines` when the registration date is set, changed or turned on.
    /// With a road tax receipt already read, the road tax date becomes the receipt's next due date in the
    /// registration month (marked as a receipt date, so a later registration change moves it again).
    /// A receipt older than the rule's date leaves the rule's date, as when it is read. A road tax date the
    /// user picked is never changed.
    mutating func applyLoadedRoadTaxReceipt(referenceDate: Date = .now, calendar: Calendar = .current) {
        guard let registration = registrationDateForReceipts,
              !roadTaxEditedFields.contains(.expiryDate),
              !hasManualRoadTaxOverride || isRoadTaxDateFromReceipt,
              let outcome = loadedRoadTaxReceiptOutcome(calendar: calendar)
        else {
            return
        }
        let ruleDate = BureaucracyEngine.roadTaxSchedule(
            registrationDate: registration,
            referenceDate: referenceDate,
            calendar: calendar
        ).date
        guard calendar.startOfDay(for: outcome.nextDueDate) >= calendar.startOfDay(for: ruleDate) else {
            if isRoadTaxDateFromReceipt {
                hasManualRoadTaxOverride = false
                isRoadTaxDateFromReceipt = false
                recalculateRoadDeadlines(referenceDate: referenceDate, calendar: calendar)
            }
            return
        }
        roadTaxDate = outcome.nextDueDate
        hasManualRoadTaxOverride = true
        roadTaxSchedule = nil
        roadTaxChoice = nil
        isRoadTaxDateFromReceipt = true
    }

    /// A new road tax receipt without a payment date replaced the loaded one. A road tax date proposed from
    /// the old receipt is no longer backed by any receipt, so the rule's date comes back. A date the user
    /// picked is kept (it is never marked as a receipt date).
    mutating func forgetRoadTaxReceiptDate(referenceDate: Date = .now, calendar: Calendar = .current) {
        roadTaxReceiptPaymentDate = nil
        guard isRoadTaxDateFromReceipt else { return }
        isRoadTaxDateFromReceipt = false
        hasManualRoadTaxOverride = false
        recalculateRoadDeadlines(referenceDate: referenceDate, calendar: calendar)
    }

    /// The user confirmed the shown registration date (for example a vehicle registered today, the default the
    /// date picker cannot "set" again): it now places a road tax receipt. No effect while the date is off.
    mutating func confirmRegistrationDate() {
        guard hasRegistrationDate else { return }
        isRegistrationDateSet = true
    }

    /// Insurance and road tax document files read in the wizard that the saved vehicle will not reference: the
    /// card is off or the vehicle is not road legal. Deleted after a successful save (G7).
    func unusedDocumentPaths(isRoadLegal: Bool) -> [String] {
        var paths: [String] = []
        if let insuranceDocumentPath, !(isRoadLegal && enableInsurance) {
            paths.append(insuranceDocumentPath)
        }
        if let roadTaxDocumentPath, !(isRoadLegal && enableRoadTax) {
            paths.append(roadTaxDocumentPath)
        }
        return paths
    }

    /// Returns the total number of deadlines that will be persisted for `trackUsageMode`.
    func enabledDeadlineCount(for trackUsageMode: TrackUsageMode) -> Int {
        var count = 0
        if BureaucracyEngine.shouldGenerateRoadDeadlines(for: trackUsageMode) {
            if enableInspection { count += 1 }
            if enableInsurance { count += 1 }
            if enableRoadTax { count += 1 }
        }
        if enableManufacturerWarranty { count += 1 }
        if enableExtendedWarranty { count += 1 }
        return count
    }
}

/// Pure `Sendable` onboarding draft representing Road Baseline tire pressures and setup notes.
struct WizardRoadBaselineDraft: Sendable, Hashable {
    var targetColdFrontBar: Double?
    var targetColdRearBar: Double?
    var notes: String

    /// Provides sensible canonical bar starting pressures per `VehicleType`.
    static func makeDefault(for vehicleType: VehicleType) -> WizardRoadBaselineDraft {
        switch vehicleType {
        case .car:
            WizardRoadBaselineDraft(targetColdFrontBar: 2.3, targetColdRearBar: 2.2, notes: "")
        case .motorcycle:
            WizardRoadBaselineDraft(targetColdFrontBar: 2.5, targetColdRearBar: 2.9, notes: "")
        case .scooter:
            WizardRoadBaselineDraft(targetColdFrontBar: 2.0, targetColdRearBar: 2.2, notes: "")
        case .other:
            WizardRoadBaselineDraft(targetColdFrontBar: nil, targetColdRearBar: nil, notes: "")
        }
    }
}

// MARK: - Step 2: Maintenance Plan

/// Wizard Step 2 view configuring preset maintenance components, dual-set pauses,
/// track multipliers/heat cycles, custom component additions, and optional on-device AI setup advice.
struct WizardMaintenanceStepView: View {
    @Binding var drafts: [WizardComponentDraft]
    let vehicleType: VehicleType
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let brand: String
    let model: String
    let year: Int
    let currentCounter: Double
    let aiService: any LocalAIServiceProviding
    let onChanged: @MainActor () -> Void
    let onResetToPresets: @MainActor () -> Void

    @Environment(\.locale) private var locale
    @State private var isShowingAddCustomSheet = false
    @State private var isGeneratingAI = false
    @State private var aiKeyChecks: [String] = []
    @State private var aiRationale: String? = nil
    @State private var aiErrorMessage: String? = nil
    @State private var didApplyAIPlan = false
    @State private var aiSuggestionTask: Task<Void, Never>? = nil
    @State private var activeAIToken: UUID? = nil

    /// Creates Step 2 maintenance configuration view with optional vehicle identity and AI service injection.
    init(
        drafts: Binding<[WizardComponentDraft]>,
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        brand: String = "",
        model: String = "",
        year: Int = Calendar.current.component(.year, from: .now),
        currentCounter: Double = 0,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        onChanged: @escaping @MainActor () -> Void,
        onResetToPresets: @escaping @MainActor () -> Void
    ) {
        self._drafts = drafts
        self.vehicleType = vehicleType
        self.trackUsageMode = trackUsageMode
        self.usageUnit = usageUnit
        self.brand = brand
        self.model = model
        self.year = year
        self.currentCounter = currentCounter
        self.aiService = aiService
        self.onChanged = onChanged
        self.onResetToPresets = onResetToPresets
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var aiVehicleContextSubtitle: String {
        let makeModel = [brand, model]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let typeLabel = L10n.string(vehicleType.localizationKey, language: activeLanguage)
        let base: String = if makeModel.isEmpty {
            typeLabel
        } else if year > 0 {
            "\(makeModel) \(year)"
        } else {
            makeModel
        }
        let unitLabel = L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage)
        return "\(base) · \(unitLabel)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
            headerCard
            aiAdvisorCard

            ForEach($drafts) { $draft in
                WizardComponentCardView(
                    draft: $draft,
                    trackUsageMode: trackUsageMode,
                    usageUnit: usageUnit,
                    onChanged: onChanged
                )
            }

            Button {
                isShowingAddCustomSheet = true
            } label: {
                Label(
                    L10n.string("wizard.maintenance.add_custom", language: activeLanguage),
                    systemImage: "plus.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, OverstintSpacing.md)
            }
            .buttonStyle(.bordered)
        }
        .onDisappear {
            cancelAISuggestions()
        }
        .sheet(isPresented: $isShowingAddCustomSheet) {
            AddCustomWizardComponentSheet(
                trackUsageMode: trackUsageMode,
                usageUnit: usageUnit
            ) { newDraft in
                drafts.append(newDraft)
                onChanged()
            }
        }
    }

    @ViewBuilder
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("wizard.maintenance.title", language: activeLanguage))
                        .font(.headline)

                    Text(
                        L10n.format(
                            "wizard.maintenance.preset_note",
                            language: activeLanguage,
                            L10n.string(vehicleType.localizationKey, language: activeLanguage),
                            L10n.string(trackUsageMode.localizationKey, language: activeLanguage),
                            L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage)
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            HStack {
                let includedCount = drafts.filter(\.isIncluded).count
                Text(
                    L10n.format(
                        "wizard.maintenance.included_count",
                        language: activeLanguage,
                        Int64(includedCount),
                        Int64(drafts.count)
                    )
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    resetAISuggestionState()
                    onResetToPresets()
                } label: {
                    Label(
                        L10n.string("wizard.maintenance.reset_presets", language: activeLanguage),
                        systemImage: "arrow.counterclockwise"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var aiAdvisorCard: some View {
        let availability = aiService.availability()

        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                Image(systemName: "sparkles")
                    .font(.title3)
                    .foregroundStyle(.purple)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("wizard.maintenance.ai.title", language: activeLanguage))
                        .font(.headline)

                    Text(aiVehicleContextSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            switch availability {
            case .available:
                Button {
                    startAISuggestions()
                } label: {
                    HStack(spacing: OverstintSpacing.xs) {
                        if isGeneratingAI {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(L10n.string("wizard.maintenance.ai.suggest_button", language: activeLanguage))
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OverstintSpacing.sm)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .disabled(isGeneratingAI)

                if let aiErrorMessage, !aiErrorMessage.isEmpty {
                    HStack(alignment: .top, spacing: OverstintSpacing.xs) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(aiErrorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

            case .unavailable(let reason):
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    HStack(spacing: OverstintSpacing.xs) {
                        Image(systemName: "sparkles")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)

                        Text(L10n.string(reason.localizationKey, language: activeLanguage))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, OverstintSpacing.sm)
                    .padding(.vertical, OverstintSpacing.xs)
                    .background(
                        RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                            .fill(Color.secondary.opacity(0.14))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.28), lineWidth: 1)
                    )

                    Text(L10n.string("wizard.maintenance.ai.unavailable_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if didApplyAIPlan || !aiKeyChecks.isEmpty {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    Divider()

                    OverstintPillBadge(
                        titleKey: "wizard.maintenance.ai.applied_badge",
                        systemImage: "checkmark.circle.fill",
                        tint: .purple
                    )

                    if let aiRationale, !aiRationale.isEmpty {
                        Text(aiRationale)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !aiKeyChecks.isEmpty {
                        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                            Text(L10n.string("wizard.maintenance.ai.key_checks_title", language: activeLanguage))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)

                            ForEach(Array(aiKeyChecks.enumerated()), id: \.offset) { _, check in
                                HStack(alignment: .firstTextBaseline, spacing: OverstintSpacing.sm) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.purple)
                                        .accessibilityHidden(true)

                                    Text(check)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(OverstintSpacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                        )
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @MainActor
    private func startAISuggestions() {
        guard !isGeneratingAI else { return }
        aiSuggestionTask?.cancel()
        aiSuggestionTask = Task { @MainActor in
            await generateAISuggestions()
        }
    }

    @MainActor
    private func cancelAISuggestions() {
        activeAIToken = nil
        aiSuggestionTask?.cancel()
        aiSuggestionTask = nil
        isGeneratingAI = false
    }

    @MainActor
    private func resetAISuggestionState() {
        cancelAISuggestions()
        aiKeyChecks = []
        aiRationale = nil
        aiErrorMessage = nil
        didApplyAIPlan = false
    }

    @MainActor
    private func generateAISuggestions() async {
        guard !isGeneratingAI else { return }
        let token = UUID()
        activeAIToken = token
        isGeneratingAI = true
        aiErrorMessage = nil

        defer {
            if activeAIToken == token {
                isGeneratingAI = false
                aiSuggestionTask = nil
                activeAIToken = nil
            }
        }

        let request = SetupAdvisorRequest(
            vehicleType: vehicleType,
            trackUsageMode: trackUsageMode,
            usageUnit: usageUnit,
            brand: brand.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            year: year,
            currentCounter: max(0, currentCounter),
            language: activeLanguage
        )

        do {
            let result = try await SetupAdvisorAI(aiService: aiService).advise(
                request: request,
                currentDrafts: drafts
            )
            guard !Task.isCancelled, activeAIToken == token else { return }
            drafts = result.updatedDrafts
            aiKeyChecks = result.keyChecks
            aiRationale = result.rationale
            didApplyAIPlan = true
            aiErrorMessage = nil
            onChanged()
        } catch is CancellationError {
            return
        } catch let serviceError as AIServiceError {
            guard !Task.isCancelled, activeAIToken == token else { return }
            aiErrorMessage = L10n.string(serviceError.localizationKey, language: activeLanguage)
        } catch {
            guard !Task.isCancelled, activeAIToken == token else { return }
            aiErrorMessage = L10n.string("ai.error.generic", language: activeLanguage)
        }
    }
}

private struct WizardComponentCardView: View {
    @Binding var draft: WizardComponentDraft
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let onChanged: @MainActor () -> Void

    @Environment(\.locale) private var locale
    @State private var showOptionalSpecs = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private func tracked<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        Binding(
            get: { binding.wrappedValue },
            set: { newValue in
                binding.wrappedValue = newValue
                onChanged()
            }
        )
    }

    private var timeIntervalBinding: Binding<Int> {
        Binding(
            get: { draft.timeIntervalMonths ?? 12 },
            set: { newMonths in
                draft.timeIntervalMonths = max(1, newMonths)
                onChanged()
            }
        )
    }

    private var heatCycleTrackingBinding: Binding<Bool> {
        Binding(
            get: { draft.maxHeatCycles != nil },
            set: { isEnabled in
                draft.maxHeatCycles = isEnabled ? (draft.maxHeatCycles ?? 16) : nil
                onChanged()
            }
        )
    }

    private var maxHeatCyclesBinding: Binding<Int> {
        Binding(
            get: { draft.maxHeatCycles ?? 16 },
            set: { newValue in
                draft.maxHeatCycles = max(1, newValue)
                onChanged()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(spacing: OverstintSpacing.sm) {
                Image(systemName: draft.category.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(draft.isIncluded ? Color.accentColor : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill((draft.isIncluded ? Color.accentColor : .secondary).opacity(0.14))
                    )
                    .accessibilityHidden(true)

                TextField(
                    L10n.string("wizard.maintenance.component_name_placeholder", language: activeLanguage),
                    text: tracked($draft.name)
                )
                .font(.headline)
                .disabled(!draft.isIncluded)

                Toggle("", isOn: tracked($draft.isIncluded))
                    .labelsHidden()
                    .accessibilityLabel(draft.name)
            }

            if draft.isIncluded {
                Divider()

                Picker(
                    L10n.string("wizard.maintenance.trigger_mode", language: activeLanguage),
                    selection: tracked($draft.triggerMode)
                ) {
                    ForEach(TriggerMode.allCases, id: \.self) { mode in
                        Text(L10n.string(mode.localizationKey, language: activeLanguage))
                            .tag(mode)
                    }
                }
                .pickerStyle(.menu)

                if draft.triggerMode != .timeOnly {
                    HStack {
                        Text(L10n.string("wizard.maintenance.usage_interval", language: activeLanguage))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Spacer()

                        TextField(
                            "0",
                            value: tracked($draft.usageInterval),
                            format: .number.precision(.fractionLength(0...1))
                        )
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)

                        Text(L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if draft.triggerMode != .usageOnly {
                    Stepper(value: timeIntervalBinding, in: 1...120) {
                        HStack {
                            Text(L10n.string("wizard.maintenance.time_interval", language: activeLanguage))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(
                                L10n.format(
                                    "wizard.maintenance.months_format",
                                    language: activeLanguage,
                                    Int64(draft.timeIntervalMonths ?? 12)
                                )
                            )
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                    }
                }

                Toggle(isOn: tracked($draft.isPaused)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("wizard.maintenance.pause_component", language: activeLanguage))
                            .font(.subheadline)
                        if TrackEngine.isTireComponentCategory(draft.category) {
                            Text(L10n.string("wizard.maintenance.pause_tire_hint", language: activeLanguage))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if trackUsageMode != .roadOnly {
                    Divider()

                    if trackUsageMode == .mixedRoadAndTrack {
                        Stepper(
                            value: tracked($draft.trackWearMultiplier),
                            in: 1.0...8.0,
                            step: 0.5
                        ) {
                            HStack {
                                Text(L10n.string("wizard.maintenance.track_multiplier", language: activeLanguage))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                let multText = draft.trackWearMultiplier.formatted(
                                    .number.precision(.fractionLength(0...1)).locale(locale)
                                )
                                Text(L10n.format("badge.track_multiplier_format", language: activeLanguage, multText))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.purple)
                            }
                        }
                    }

                    Toggle(
                        L10n.string("wizard.maintenance.track_heat_cycles_toggle", language: activeLanguage),
                        isOn: heatCycleTrackingBinding
                    )
                    .font(.subheadline)

                    if draft.maxHeatCycles != nil {
                        Stepper(value: maxHeatCyclesBinding, in: 1...100) {
                            HStack {
                                Text(L10n.string("wizard.maintenance.max_heat_cycles", language: activeLanguage))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(draft.maxHeatCycles ?? 16)")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                        }
                    }

                    if TrackEngine.isTireComponentCategory(draft.category) {
                        Toggle(
                            L10n.string("wizard.maintenance.uses_tire_warmers", language: activeLanguage),
                            isOn: tracked($draft.usesTireWarmers)
                        )
                        .font(.subheadline)
                    }
                }

                DisclosureGroup(
                    L10n.string("wizard.maintenance.optional_specs", language: activeLanguage),
                    isExpanded: $showOptionalSpecs
                ) {
                    VStack(spacing: OverstintSpacing.sm) {
                        TextField(
                            L10n.string("wizard.maintenance.part_number", language: activeLanguage),
                            text: tracked($draft.partNumber)
                        )
                        .textFieldStyle(.roundedBorder)

                        TextField(
                            L10n.string("wizard.maintenance.technical_spec", language: activeLanguage),
                            text: tracked($draft.technicalSpec)
                        )
                        .textFieldStyle(.roundedBorder)
                    }
                    .padding(.top, OverstintSpacing.xs)
                }
                .font(.caption.weight(.medium))
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
        .opacity(draft.isIncluded ? 1.0 : 0.72)
    }
}

private struct AddCustomWizardComponentSheet: View {
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let onAdd: @MainActor (WizardComponentDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var name = ""
    @State private var category: ComponentCategory = .custom
    @State private var triggerMode: TriggerMode = .bothFirstWins
    @State private var usageInterval: Double? = 10_000
    @State private var timeIntervalMonths: Int = 12
    @State private var isPaused = false
    @State private var trackWearMultiplier: Double = 1.0
    @State private var trackHeatCycles = false
    @State private var maxHeatCycles: Int = 16
    @State private var usesTireWarmers = false
    @State private var partNumber = ""
    @State private var technicalSpec = ""

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.string("wizard.maintenance.custom.details_section", language: activeLanguage)) {
                    Picker(
                        L10n.string("wizard.maintenance.custom.category", language: activeLanguage),
                        selection: $category
                    ) {
                        ForEach(ComponentCategory.allCases, id: \.self) { item in
                            Text(L10n.string(item.localizationKey, language: activeLanguage))
                                .tag(item)
                        }
                    }

                    TextField(
                        L10n.string("wizard.maintenance.component_name_placeholder", language: activeLanguage),
                        text: $name
                    )

                    TextField(
                        L10n.string("wizard.maintenance.part_number", language: activeLanguage),
                        text: $partNumber
                    )

                    TextField(
                        L10n.string("wizard.maintenance.technical_spec", language: activeLanguage),
                        text: $technicalSpec
                    )
                }

                Section(L10n.string("wizard.maintenance.custom.intervals_section", language: activeLanguage)) {
                    Picker(
                        L10n.string("wizard.maintenance.trigger_mode", language: activeLanguage),
                        selection: $triggerMode
                    ) {
                        ForEach(TriggerMode.allCases, id: \.self) { mode in
                            Text(L10n.string(mode.localizationKey, language: activeLanguage))
                                .tag(mode)
                        }
                    }

                    if triggerMode != .timeOnly {
                        HStack {
                            Text(L10n.string("wizard.maintenance.usage_interval", language: activeLanguage))
                            Spacer()
                            TextField(
                                "0",
                                value: $usageInterval,
                                format: .number.precision(.fractionLength(0...1))
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            Text(L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if triggerMode != .usageOnly {
                        Stepper(value: $timeIntervalMonths, in: 1...120) {
                            HStack {
                                Text(L10n.string("wizard.maintenance.time_interval", language: activeLanguage))
                                Spacer()
                                Text(
                                    L10n.format(
                                        "wizard.maintenance.months_format",
                                        language: activeLanguage,
                                        Int64(timeIntervalMonths)
                                    )
                                )
                                .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle(
                        L10n.string("wizard.maintenance.pause_component", language: activeLanguage),
                        isOn: $isPaused
                    )
                }

                if trackUsageMode != .roadOnly {
                    Section(L10n.string("wizard.maintenance.custom.track_section", language: activeLanguage)) {
                        if trackUsageMode == .mixedRoadAndTrack {
                            Stepper(value: $trackWearMultiplier, in: 1.0...8.0, step: 0.5) {
                                HStack {
                                    Text(L10n.string("wizard.maintenance.track_multiplier", language: activeLanguage))
                                    Spacer()
                                    let multText = trackWearMultiplier.formatted(
                                        .number.precision(.fractionLength(0...1)).locale(locale)
                                    )
                                    Text(L10n.format("badge.track_multiplier_format", language: activeLanguage, multText))
                                        .foregroundStyle(.purple)
                                }
                            }
                        }

                        Toggle(
                            L10n.string("wizard.maintenance.track_heat_cycles_toggle", language: activeLanguage),
                            isOn: $trackHeatCycles
                        )

                        if trackHeatCycles {
                            Stepper(value: $maxHeatCycles, in: 1...100) {
                                HStack {
                                    Text(L10n.string("wizard.maintenance.max_heat_cycles", language: activeLanguage))
                                    Spacer()
                                    Text("\(maxHeatCycles)")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if TrackEngine.isTireComponentCategory(category) {
                            Toggle(
                                L10n.string("wizard.maintenance.uses_tire_warmers", language: activeLanguage),
                                isOn: $usesTireWarmers
                            )
                        }
                    }
                }
            }
            .navigationTitle(L10n.string("wizard.maintenance.add_custom", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        let resolvedName = trimmedName.isEmpty
                            ? L10n.string(category.localizationKey, language: activeLanguage)
                            : trimmedName
                        let draft = WizardComponentDraft(
                            category: category,
                            name: resolvedName,
                            triggerMode: triggerMode,
                            usageInterval: triggerMode == .timeOnly ? nil : usageInterval,
                            timeIntervalMonths: triggerMode == .usageOnly ? nil : timeIntervalMonths,
                            isIncluded: true,
                            isPaused: isPaused,
                            trackWearMultiplier: trackUsageMode == .mixedRoadAndTrack ? trackWearMultiplier : 1.0,
                            maxHeatCycles: (trackUsageMode != .roadOnly && trackHeatCycles) ? maxHeatCycles : nil,
                            usesTireWarmers: (trackUsageMode != .roadOnly && TrackEngine.isTireComponentCategory(category))
                                ? usesTireWarmers
                                : false,
                            partNumber: partNumber,
                            technicalSpec: technicalSpec
                        )
                        onAdd(draft)
                        dismiss()
                    }
                }
            }
            .onChange(of: category) { _, newCategory in
                if trimmedName.isEmpty {
                    name = L10n.string(newCategory.localizationKey, language: activeLanguage)
                }
            }
        }
    }
}

// MARK: - Step 3: Bureaucracy & Warranty

/// Wizard Step 3 view configuring periodic inspection (4+2y end-of-month rule),
/// insurance, road tax, optional warranties, and 1-tap skip for `.trackOnly` vehicles.
struct WizardBureaucracyStepView: View {
    @Binding var draft: WizardBureaucracyDraft
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let onSkipToSummary: @MainActor () -> Void

    @Environment(\.locale) private var locale
    @State private var isParsingInsuranceDoc = false
    @State private var isParsingRoadTaxDoc = false
    /// Fields filled by the last document read (highlighted until edited).
    @State private var insuranceFilledFields: Set<DeadlineDocumentField> = []
    @State private var roadTaxFilledFields: Set<DeadlineDocumentField> = []
    @State private var insuranceReadFeedback: DocumentReadFeedback? = nil
    @State private var roadTaxReadFeedback: DocumentReadFeedback? = nil

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var hasRegistrationBinding: Binding<Bool> {
        Binding(
            get: { draft.hasRegistrationDate },
            set: { enabled in
                draft.hasRegistrationDate = enabled
                draft.recalculateRoadDeadlines()
                refreshRoadTaxFromLoadedReceipt()
            }
        )
    }

    private var registrationDateBinding: Binding<Date> {
        Binding(
            get: { draft.registrationDate },
            set: { newDate in
                draft.registrationDate = newDate
                draft.isRegistrationDateSet = true
                draft.recalculateRoadDeadlines()
                refreshRoadTaxFromLoadedReceipt()
            }
        )
    }

    private var manualInspectionDateBinding: Binding<Date> {
        Binding(
            get: { draft.resolvedInspectionDate() },
            set: { newDate in
                draft.inspectionDate = newDate
                draft.hasManualInspectionOverride = true
                draft.inspectionSchedule = nil
                draft.inspectionChoice = nil
            }
        )
    }

    private var manualRoadTaxDateBinding: Binding<Date> {
        Binding(
            get: { draft.resolvedRoadTaxDate() },
            set: { newDate in
                draft.roadTaxDate = newDate
                draft.hasManualRoadTaxOverride = true
                draft.roadTaxSchedule = nil
                draft.roadTaxChoice = nil
                draft.isRoadTaxDateFromReceipt = false
                draft.roadTaxEditedFields.insert(.expiryDate)
                roadTaxFilledFields.remove(.expiryDate)
            }
        )
    }

    /// Binding to a draft field that records a user edit (a later document read keeps it) and drops its highlight.
    /// Writes of the unchanged value (a text field gaining or losing focus) are not edits.
    private func tracked<Value: Equatable & Sendable>(
        _ keyPath: WritableKeyPath<WizardBureaucracyDraft, Value> & Sendable,
        _ field: DeadlineDocumentField,
        kind: DeadlineKind
    ) -> Binding<Value> {
        Binding(
            get: { draft[keyPath: keyPath] },
            set: { newValue in
                guard newValue != draft[keyPath: keyPath] else { return }
                draft[keyPath: keyPath] = newValue
                if kind == .assicurazione {
                    draft.insuranceEditedFields.insert(field)
                    insuranceFilledFields.remove(field)
                } else {
                    draft.roadTaxEditedFields.insert(field)
                    roadTaxFilledFields.remove(field)
                }
            }
        )
    }

    private var isAskingAboutInspection: Bool {
        draft.inspectionSchedule?.isPastDue == true && !draft.hasManualInspectionOverride
    }

    private var isAskingAboutRoadTax: Bool {
        draft.roadTaxSchedule?.isPastDue == true && !draft.hasManualRoadTaxOverride
    }

    /// Overdue with the same rule as status and reminders (road tax: after the payment deadline).
    private func isOverdue(kind: DeadlineKind, date: Date) -> Bool {
        BureaucracyEngine.scheduleForDueDate(kind: kind, dueDate: date).isPastDue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
            if !BureaucracyEngine.shouldGenerateRoadDeadlines(for: trackUsageMode) {
                trackOnlySuppressionBanner
            } else {
                registrationCard
                inspectionCard
                insuranceCard
                roadTaxCard
            }

            warrantyCard(
                titleKey: "enum.deadline_kind.warranty_manufacturer",
                systemImage: "checkmark.shield.fill",
                tint: .teal,
                isEnabled: $draft.enableManufacturerWarranty,
                expiryDate: $draft.manufacturerWarrantyDate,
                counterLimit: $draft.manufacturerWarrantyCounterLimit
            )

            warrantyCard(
                titleKey: "enum.deadline_kind.warranty_extended",
                systemImage: "shield.lefthalf.filled",
                tint: .indigo,
                isEnabled: $draft.enableExtendedWarranty,
                expiryDate: $draft.extendedWarrantyDate,
                counterLimit: $draft.extendedWarrantyCounterLimit
            )
        }
    }

    @ViewBuilder
    private var trackOnlySuppressionBanner: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                Image(systemName: "flag.checkered")
                    .font(.title2)
                    .foregroundStyle(.purple)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("wizard.bureaucracy.track_only_title", language: activeLanguage))
                        .font(.headline)

                    Text(L10n.string("wizard.bureaucracy.track_only_subtitle", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                onSkipToSummary()
            } label: {
                Label(
                    L10n.string("wizard.bureaucracy.skip_to_summary", language: activeLanguage),
                    systemImage: "arrow.right.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, OverstintSpacing.sm)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var registrationCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("wizard.bureaucracy.registration_section", language: activeLanguage),
                systemImage: "calendar"
            )
            .font(.headline)

            Toggle(
                L10n.string("wizard.bureaucracy.has_registration_date", language: activeLanguage),
                isOn: hasRegistrationBinding
            )
            .font(.subheadline)

            if draft.hasRegistrationDate {
                DatePicker(
                    L10n.string("wizard.bureaucracy.registration_date", language: activeLanguage),
                    selection: registrationDateBinding,
                    displayedComponents: .date
                )
                .font(.subheadline)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var inspectionCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Label(
                    L10n.string("enum.deadline_kind.revisione", language: activeLanguage),
                    systemImage: "doc.text.magnifyingglass"
                )
                .font(.headline)

                Spacer()

                Toggle("", isOn: $draft.enableInspection)
                    .labelsHidden()
                    .accessibilityLabel(L10n.string("enum.deadline_kind.revisione", language: activeLanguage))
            }

            if draft.enableInspection {
                Divider()

                DatePicker(
                    L10n.string("wizard.bureaucracy.next_inspection", language: activeLanguage),
                    selection: manualInspectionDateBinding,
                    displayedComponents: .date
                )
                .font(.subheadline)

                if let schedule = draft.inspectionSchedule, schedule.isPastDue, !draft.hasManualInspectionOverride {
                    PastDueQuestionView(
                        kind: .revisione,
                        pastDueDate: schedule.date,
                        choice: $draft.inspectionChoice,
                        completionDate: $draft.inspectionCompletionDate,
                        completionRange: draft.registrationDate...max(draft.registrationDate, Date.now),
                        resultingDate: draft.resolvedInspectionDate()
                    )
                }

                if !isAskingAboutInspection, isOverdue(kind: .revisione, date: draft.resolvedInspectionDate()) {
                    Text(L10n.string("deadline.past_due.overdue_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack(alignment: .center) {
                    Text(L10n.string("wizard.bureaucracy.inspection_rule_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if draft.hasRegistrationDate && draft.hasManualInspectionOverride {
                        Button(L10n.string("wizard.bureaucracy.recalculate_rule", language: activeLanguage)) {
                            draft.hasManualInspectionOverride = false
                            draft.recalculateRoadDeadlines()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var insuranceCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Label(
                    L10n.string("enum.deadline_kind.assicurazione", language: activeLanguage),
                    systemImage: "shield.checkered"
                )
                .font(.headline)

                Spacer()

                Toggle("", isOn: $draft.enableInsurance)
                    .labelsHidden()
                    .accessibilityLabel(L10n.string("enum.deadline_kind.assicurazione", language: activeLanguage))
            }

            if draft.enableInsurance {
                Divider()

                DatePicker(
                    L10n.string("wizard.bureaucracy.expiry_date", language: activeLanguage),
                    selection: tracked(\.insuranceDate, .expiryDate, kind: .assicurazione),
                    displayedComponents: .date
                )
                .font(.subheadline)
                .documentReadHighlight(insuranceFilledFields.contains(.expiryDate), language: activeLanguage)

                TextField(
                    L10n.string("wizard.bureaucracy.insurance_provider", language: activeLanguage),
                    text: tracked(\.insuranceProvider, .provider, kind: .assicurazione)
                )
                .textFieldStyle(.roundedBorder)
                .documentReadHighlight(insuranceFilledFields.contains(.provider), language: activeLanguage)

                TextField(
                    L10n.string("wizard.bureaucracy.insurance_policy_number", language: activeLanguage),
                    text: tracked(\.insurancePolicyNumber, .policyNumber, kind: .assicurazione)
                )
                .textFieldStyle(.roundedBorder)
                .documentReadHighlight(insuranceFilledFields.contains(.policyNumber), language: activeLanguage)

                HStack {
                    Text(L10n.string("vehicle.deadline_add.cost", language: activeLanguage))
                        .font(.subheadline)
                    Spacer()
                    TextField(
                        "0",
                        value: tracked(\.insuranceCost, .cost, kind: .assicurazione),
                        format: .number.precision(.fractionLength(0...2))
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 120)
                }
                .documentReadHighlight(insuranceFilledFields.contains(.cost), language: activeLanguage)

                TextField(
                    L10n.string("vehicle.deadline_add.notes", language: activeLanguage),
                    text: tracked(\.insuranceNotes, .notes, kind: .assicurazione),
                    axis: .vertical
                )
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .documentReadHighlight(insuranceFilledFields.contains(.notes), language: activeLanguage)

                HStack {
                    DocumentUploadMenu(
                        labelKey: draft.insuranceDocumentPath == nil
                            ? "documents.upload.add_certificate"
                            : "documents.upload.replace",
                        isProcessing: isParsingInsuranceDoc
                    ) { data, isPDF, ext in
                        handleWizardDeadlineDoc(data: data, isPDF: isPDF, ext: ext, kind: .assicurazione)
                    }
                    .font(.caption.weight(.semibold))
                    Spacer()
                    if draft.insuranceDocumentPath != nil {
                        Label(
                            L10n.string("documents.status.attached", language: activeLanguage),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.green)
                    }
                }

                if let insuranceReadFeedback {
                    DocumentReadFeedbackView(feedback: insuranceReadFeedback, locale: locale, language: activeLanguage)
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var roadTaxCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Label(
                    L10n.string("enum.deadline_kind.bollo", language: activeLanguage),
                    systemImage: "banknote.fill"
                )
                .font(.headline)

                Spacer()

                Toggle("", isOn: $draft.enableRoadTax)
                    .labelsHidden()
                    .accessibilityLabel(L10n.string("enum.deadline_kind.bollo", language: activeLanguage))
            }

            if draft.enableRoadTax {
                Divider()

                DatePicker(
                    L10n.string("wizard.bureaucracy.expiry_date", language: activeLanguage),
                    selection: manualRoadTaxDateBinding,
                    displayedComponents: .date
                )
                .font(.subheadline)
                .documentReadHighlight(roadTaxFilledFields.contains(.expiryDate), language: activeLanguage)

                if let schedule = draft.roadTaxSchedule, schedule.isPastDue, !draft.hasManualRoadTaxOverride {
                    PastDueQuestionView(
                        kind: .bollo,
                        pastDueDate: schedule.date,
                        choice: $draft.roadTaxChoice,
                        completionDate: .constant(schedule.date),
                        completionRange: schedule.date...schedule.date,
                        resultingDate: draft.resolvedRoadTaxDate()
                    )
                }

                if !isAskingAboutRoadTax {
                    Text(RoadTaxDueText.payableUntil(
                        BureaucracyEngine.roadTaxPaymentDeadline(dueDate: draft.resolvedRoadTaxDate()),
                        locale: locale,
                        language: activeLanguage
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if isOverdue(kind: .bollo, date: draft.resolvedRoadTaxDate()) {
                        Text(L10n.string("deadline.past_due.overdue_hint", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                HStack(alignment: .center) {
                    Text(L10n.string("wizard.bureaucracy.road_tax_rule_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if draft.hasRegistrationDate && draft.hasManualRoadTaxOverride {
                        Button(L10n.string("vehicle.deadlines.recalculate_from_registration", language: activeLanguage)) {
                            draft.hasManualRoadTaxOverride = false
                            draft.isRoadTaxDateFromReceipt = false
                            roadTaxFilledFields.remove(.expiryDate)
                            draft.recalculateRoadDeadlines()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }

                HStack {
                    Text(L10n.string("vehicle.deadline_add.cost", language: activeLanguage))
                        .font(.subheadline)
                    Spacer()
                    TextField(
                        "0",
                        value: tracked(\.roadTaxCost, .cost, kind: .bollo),
                        format: .number.precision(.fractionLength(0...2))
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 120)
                }
                .documentReadHighlight(roadTaxFilledFields.contains(.cost), language: activeLanguage)

                TextField(
                    L10n.string("vehicle.deadline_add.notes", language: activeLanguage),
                    text: tracked(\.roadTaxNotes, .notes, kind: .bollo),
                    axis: .vertical
                )
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .documentReadHighlight(roadTaxFilledFields.contains(.notes), language: activeLanguage)

                HStack {
                    DocumentUploadMenu(
                        labelKey: draft.roadTaxDocumentPath == nil
                            ? "documents.upload.add_certificate"
                            : "documents.upload.replace",
                        isProcessing: isParsingRoadTaxDoc
                    ) { data, isPDF, ext in
                        handleWizardDeadlineDoc(data: data, isPDF: isPDF, ext: ext, kind: .bollo)
                    }
                    .font(.caption.weight(.semibold))
                    Spacer()
                    if draft.roadTaxDocumentPath != nil {
                        Label(
                            L10n.string("documents.status.attached", language: activeLanguage),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.green)
                    }
                }

                if let roadTaxReadFeedback {
                    DocumentReadFeedbackView(feedback: roadTaxReadFeedback, locale: locale, language: activeLanguage)
                    if roadTaxReadFeedback.roadTaxDueMonthUnknown,
                       draft.hasRegistrationDate,
                       !draft.isRegistrationDateSet {
                        Button {
                            draft.confirmRegistrationDate()
                            draft.recalculateRoadDeadlines()
                            refreshRoadTaxFromLoadedReceipt()
                        } label: {
                            Label(
                                L10n.format(
                                    "wizard.bureaucracy.road_tax_confirm_registration_format",
                                    language: activeLanguage,
                                    draft.registrationDate.formatted(
                                        Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
                                    )
                                ),
                                systemImage: "checkmark.circle"
                            )
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    /// After a registration date change: the road tax receipt already read is placed in the registration month.
    private func refreshRoadTaxFromLoadedReceipt() {
        guard draft.roadTaxReceiptPaymentDate != nil else { return }
        draft.applyLoadedRoadTaxReceipt()
        if draft.isRoadTaxDateFromReceipt {
            roadTaxFilledFields.insert(.expiryDate)
        } else {
            roadTaxFilledFields.remove(.expiryDate)
        }
        if let outcome = draft.loadedRoadTaxReceiptOutcome() {
            roadTaxReadFeedback?.roadTaxOutcome = outcome
            roadTaxReadFeedback?.roadTaxDueMonthUnknown = false
        }
    }

    private func handleWizardDeadlineDoc(data: Data, isPDF: Bool, ext: String, kind: DeadlineKind) {
        if kind == .assicurazione { isParsingInsuranceDoc = true } else { isParsingRoadTaxDoc = true }
        Task { @MainActor in
            defer {
                if kind == .assicurazione { isParsingInsuranceDoc = false } else { isParsingRoadTaxDoc = false }
            }
            if let savedPath = try? await LocalMediaStore.shared.saveDocumentData(data, fileExtension: ext) {
                // The replaced file was saved by this wizard; nothing references it (the vehicle is not saved yet).
                let replacedPath = kind == .assicurazione ? draft.insuranceDocumentPath : draft.roadTaxDocumentPath
                if kind == .assicurazione {
                    draft.insuranceDocumentPath = savedPath
                } else {
                    draft.roadTaxDocumentPath = savedPath
                }
                if let replacedPath, replacedPath != savedPath {
                    try? await LocalMediaStore.shared.delete(relativePath: replacedPath)
                }
            }
            let parsed = await DocumentParserAI.parseDeadline(
                data: data,
                isPDF: isPDF,
                kind: kind,
                aiService: LocalAIService.shared,
                language: activeLanguage
            )
            // Form values and user edits are read AFTER parsing, so typing during parsing is never overwritten.
            if kind == .assicurazione {
                let fill = DeadlineDocumentApplier.fill(
                    parsed: parsed,
                    kind: .assicurazione,
                    form: DeadlineFormValues(
                        expiryDate: draft.insuranceDate,
                        cost: draft.insuranceCost,
                        providerName: draft.insuranceProvider,
                        policyNumber: draft.insurancePolicyNumber,
                        notes: draft.insuranceNotes
                    ),
                    userEdited: draft.insuranceEditedFields,
                    recordedExpiryDate: nil,
                    registrationDate: nil,
                    language: activeLanguage
                )
                draft.insuranceDate = fill.values.expiryDate
                draft.insuranceCost = fill.values.cost
                draft.insuranceProvider = fill.values.providerName
                draft.insurancePolicyNumber = fill.values.policyNumber
                draft.insuranceNotes = fill.values.notes
                insuranceFilledFields = fill.filledFields
                insuranceReadFeedback = DocumentReadFeedback(fill: fill)
            } else {
                let fill = DeadlineDocumentApplier.fill(
                    parsed: parsed,
                    kind: .bollo,
                    form: DeadlineFormValues(
                        expiryDate: draft.resolvedRoadTaxDate(),
                        cost: draft.roadTaxCost,
                        providerName: "",
                        policyNumber: "",
                        notes: draft.roadTaxNotes
                    ),
                    userEdited: draft.roadTaxEditedFields,
                    recordedExpiryDate: nil,
                    registrationDate: draft.registrationDateForReceipts,
                    language: activeLanguage
                )
                if let paymentDate = parsed?.paymentDate {
                    draft.roadTaxReceiptPaymentDate = paymentDate
                } else {
                    draft.forgetRoadTaxReceiptDate()
                }
                if fill.filledFields.contains(.expiryDate) {
                    // Next due date of the registration month: a receipt date (it follows registration changes; "Recalculate" restores the rule).
                    draft.roadTaxDate = fill.values.expiryDate
                    draft.hasManualRoadTaxOverride = true
                    draft.roadTaxSchedule = nil
                    draft.roadTaxChoice = nil
                    draft.isRoadTaxDateFromReceipt = true
                }
                draft.roadTaxCost = fill.values.cost
                draft.roadTaxNotes = fill.values.notes
                roadTaxFilledFields = fill.filledFields
                roadTaxReadFeedback = DocumentReadFeedback(fill: fill)
            }
        }
    }

    @ViewBuilder
    private func warrantyCard(
        titleKey: String,
        systemImage: String,
        tint: Color,
        isEnabled: Binding<Bool>,
        expiryDate: Binding<Date>,
        counterLimit: Binding<Double?>
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Label(
                    L10n.string(titleKey, language: activeLanguage),
                    systemImage: systemImage
                )
                .font(.headline)
                .foregroundStyle(isEnabled.wrappedValue ? tint : .primary)

                Spacer()

                Toggle("", isOn: isEnabled)
                    .labelsHidden()
                    .accessibilityLabel(L10n.string(titleKey, language: activeLanguage))
            }

            if isEnabled.wrappedValue {
                Divider()

                DatePicker(
                    L10n.string("wizard.bureaucracy.expiry_date", language: activeLanguage),
                    selection: expiryDate,
                    displayedComponents: .date
                )
                .font(.subheadline)

                HStack {
                    Text(L10n.string("wizard.bureaucracy.warranty_counter_limit", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    TextField(
                        L10n.string("wizard.bureaucracy.optional_placeholder", language: activeLanguage),
                        value: counterLimit,
                        format: .number.precision(.fractionLength(0...1))
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)

                    Text(L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }
}
