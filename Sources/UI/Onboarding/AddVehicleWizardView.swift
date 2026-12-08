import SwiftData
import SwiftUI

/// Guided 4-step vehicle onboarding wizard covering Identity & Studio Visuals,
/// Maintenance Plan presets, Bureaucracy & Warranty (4+2y rule + 1-tap Track Only skip),
/// and Summary / Road Baseline / Paddock Checklists + atomic SwiftData persistence.
struct AddVehicleWizardView: View {
    enum WizardStep: Int, CaseIterable, Sendable {
        case identityVisuals = 1
        case maintenancePlan = 2
        case bureaucracyWarranty = 3
        case summary = 4

        var titleKey: String {
            switch self {
            case .identityVisuals: "wizard.step.identity"
            case .maintenancePlan: "wizard.step.maintenance"
            case .bureaucracyWarranty: "wizard.step.bureaucracy"
            case .summary: "wizard.step.summary"
            }
        }
    }

    private let cutoutService: any VehicleCutoutProviding
    private let aiService: any LocalAIServiceProviding
    private let onVehicleCreated: (@MainActor (Vehicle) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var currentStep: WizardStep = .identityVisuals

    // Step 1: Identity & Visuals
    @State private var name: String = ""
    @State private var vehicleType: VehicleType = .motorcycle
    @State private var trackUsageMode: TrackUsageMode = .roadOnly
    @State private var brand: String = ""
    @State private var model: String = ""
    @State private var year: Int = Calendar.current.component(.year, from: .now)
    @State private var licensePlate: String = ""
    @State private var vin: String = ""
    @State private var usageUnit: UsageUnit = .kilometers
    @State private var currentCounter: Double = 0
    @State private var currentCounterText: String = ""
    @FocusState private var isCounterFieldFocused: Bool
    @State private var visualStyle: VehicleVisualStyle = .silhouette
    @State private var silhouetteCategory: SilhouetteCategory = .nakedMoto
    @State private var hasCustomSilhouette: Bool = false
    @State private var hasCustomUsageUnit: Bool = false
    @State private var accentHexColor: String = VehicleAccentPalette.defaultHex
    @State private var heroImagePath: String? = nil
    @State private var registrationDocumentPath: String? = nil
    @State private var isParsingRegistrationDocument: Bool = false

    // Temp media tracking for orphan cleanup on save/cancel
    @State private var createdTempMediaPaths: [String] = []

    // Step 2: Maintenance Plan
    @State private var componentDrafts: [WizardComponentDraft] = []
    @State private var hasCustomizedComponents: Bool = false
    @State private var purchaseDate: Date? = nil

    // Step 3: Bureaucracy & Warranty
    @State private var bureaucracyDraft: WizardBureaucracyDraft = .makeDefault(for: .roadOnly)

    // Step 4: Road Baseline & Reminder Readiness
    @State private var roadBaselineDraft: WizardRoadBaselineDraft = .makeDefault(for: .motorcycle)
    @State private var hasCustomizedRoadBaseline: Bool = false
    @State private var enableReminderPreview: Bool = true

    // Persistence & Feedback State
    @State private var didInitializePresets: Bool = false
    @State private var isSaving: Bool = false
    @State private var didSaveTrigger: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    /// Creates the 4-step vehicle onboarding wizard with injectable cutout and AI services for previews/tests.
    init(
        cutoutService: any VehicleCutoutProviding = VehicleCutoutService.shared,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        onVehicleCreated: (@MainActor (Vehicle) -> Void)? = nil
    ) {
        self.cutoutService = cutoutService
        self.aiService = aiService
        self.onVehicleCreated = onVehicleCreated
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestedBrandModelName: String? {
        let combined = [brand, model]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return combined.isEmpty ? nil : combined
    }

    private var previewDisplayName: String {
        if !trimmedName.isEmpty {
            return trimmedName
        }
        if let suggestedBrandModelName {
            return suggestedBrandModelName
        }
        let typeLabel = L10n.string(vehicleType.localizationKey, language: activeLanguage)
        return L10n.format("wizard.identity.preview_default_name", language: activeLanguage, typeLabel)
    }

    private var vehicleTypeBinding: Binding<VehicleType> {
        Binding(
            get: { vehicleType },
            set: { newType in
                guard vehicleType != newType else { return }
                vehicleType = newType
                if !hasCustomSilhouette {
                    silhouetteCategory = SilhouetteCategory.defaultCategory(for: newType)
                }
                if !hasCustomizedRoadBaseline {
                    roadBaselineDraft = WizardRoadBaselineDraft.makeDefault(for: newType)
                }
                refreshComponentDraftsIfNotCustomized()
            }
        )
    }

    private var trackUsageModeBinding: Binding<TrackUsageMode> {
        Binding(
            get: { trackUsageMode },
            set: { newMode in
                let previousMode = trackUsageMode
                guard previousMode != newMode else { return }
                trackUsageMode = newMode

                if newMode == .trackOnly {
                    if !hasCustomUsageUnit {
                        usageUnit = .hours
                    }
                    bureaucracyDraft.hasRegistrationDate = false
                    bureaucracyDraft.enableInspection = false
                    bureaucracyDraft.enableInsurance = false
                    bureaucracyDraft.enableRoadTax = false
                    bureaucracyDraft.recalculateRoadDeadlines()
                } else if previousMode == .trackOnly {
                    if !hasCustomUsageUnit && usageUnit == .hours {
                        usageUnit = .kilometers
                    }
                    bureaucracyDraft.hasRegistrationDate = true
                    bureaucracyDraft.enableInspection = true
                    bureaucracyDraft.recalculateRoadDeadlines()
                }

                refreshComponentDraftsIfNotCustomized()
            }
        )
    }

    private var usageUnitBinding: Binding<UsageUnit> {
        Binding(
            get: { usageUnit },
            set: { newUnit in
                guard usageUnit != newUnit else { return }
                usageUnit = newUnit
                hasCustomUsageUnit = true
                refreshComponentDraftsIfNotCustomized()
            }
        )
    }

    private var silhouetteBinding: Binding<SilhouetteCategory> {
        Binding(
            get: { silhouetteCategory },
            set: { newCategory in
                silhouetteCategory = newCategory
                hasCustomSilhouette = true
            }
        )
    }

    private var availableYears: [Int] {
        let maxYear = Calendar.current.component(.year, from: .now) + 1
        return Array((1950...maxYear).reversed())
    }

    private var currentCounterTextBinding: Binding<String> {
        Binding(
            get: { currentCounterText },
            set: { newText in
                currentCounterText = newText
                currentCounter = NumberFieldText.parse(newText, language: activeLanguage) ?? 0
            }
        )
    }

    /// A document read (registration, insurance, road tax) still running: Save waits for it (Phase 5.1).
    private var isReadingDocument: Bool {
        isParsingRegistrationDocument || bureaucracyDraft.isReadingDocument
    }

    private var canAdvanceFromCurrentStep: Bool {
        switch currentStep {
        case .identityVisuals:
            !trimmedName.isEmpty
        case .maintenancePlan, .bureaucracyWarranty:
            true
        case .summary:
            !trimmedName.isEmpty && !isSaving && !isReadingDocument
        }
    }

    var body: some View {
        NavigationStack {
            stepContent
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(L10n.string("wizard.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        Task {
                            await cancelWizard()
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomNavigationBar
            }
            .interactiveDismissDisabled(
                !createdTempMediaPaths.isEmpty
                    || !trimmedName.isEmpty
                    || bureaucracyDraft.insuranceDocumentPath != nil
                    || bureaucracyDraft.roadTaxDocumentPath != nil
            )
            .sensoryFeedback(.success, trigger: didSaveTrigger)
            .alert(
                L10n.string("wizard.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
            .onChange(of: currentStep) { _, _ in
                isCounterFieldFocused = false
            }
            .onAppear {
                if !didInitializePresets {
                    loadComponentPresets()
                    didInitializePresets = true
                }
            }
        }
    }

    // P3-L1 by design: the untouched default registration date (today) gives the same wear as nil (age starts today); nil keeps the age note visible.
    private var componentAgeStart: Date? {
        ComponentWearBaseline.ageStart(
            trackUsageMode: trackUsageMode,
            registrationDate: BureaucracyEngine.shouldGenerateRoadDeadlines(for: trackUsageMode)
                ? bureaucracyDraft.registrationDateForReceipts
                : nil,
            purchaseDate: purchaseDate
        )
    }

    private var showsComponentAgeNote: Bool {
        BureaucracyEngine.shouldGenerateRoadDeadlines(for: trackUsageMode) && componentAgeStart == nil
    }

    @ViewBuilder
    private var stepContent: some View {
        if currentStep == .maintenancePlan {
            WizardMaintenanceStepView(
                drafts: $componentDrafts,
                vehicleType: vehicleType,
                trackUsageMode: trackUsageMode,
                usageUnit: usageUnit,
                brand: brand,
                model: model,
                year: year,
                currentCounter: max(0, currentCounter),
                ageStart: componentAgeStart,
                showsAgeNote: showsComponentAgeNote,
                purchaseDate: $purchaseDate,
                aiService: aiService,
                onChanged: {
                    hasCustomizedComponents = true
                },
                onResetToPresets: {
                    hasCustomizedComponents = false
                    loadComponentPresets()
                }
            ) {
                stepProgressHeader
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                    stepProgressHeader

                    switch currentStep {
                    case .identityVisuals:
                        identityVisualsStepView
                    case .maintenancePlan:
                        EmptyView()
                    case .bureaucracyWarranty:
                        WizardBureaucracyStepView(
                            draft: $bureaucracyDraft,
                            trackUsageMode: trackUsageMode,
                            usageUnit: usageUnit,
                            onSkipToSummary: {
                                withAnimation(.snappy) {
                                    currentStep = .summary
                                }
                            }
                        )
                    case .summary:
                        WizardSummaryStepView(
                            previewName: previewDisplayName,
                            brand: brand,
                            model: model,
                            year: year,
                            licensePlate: sanitizedOptional(licensePlate),
                            vehicleType: vehicleType,
                            usageUnit: usageUnit,
                            currentCounter: max(0, currentCounter),
                            accentHexColor: accentHexColor,
                            visualStyle: visualStyle,
                            silhouetteCategory: silhouetteCategory,
                            heroImagePath: heroImagePath,
                            trackUsageMode: trackUsageMode,
                            componentDrafts: componentDrafts,
                            bureaucracyDraft: bureaucracyDraft,
                            roadBaselineDraft: $roadBaselineDraft,
                            enableReminderPreview: $enableReminderPreview,
                            onEditedRoadBaseline: {
                                hasCustomizedRoadBaseline = true
                            }
                        )
                    }
                }
                .padding(.horizontal, OverstintSpacing.lg)
                .padding(.top, OverstintSpacing.sm)
                .padding(.bottom, OverstintSpacing.xxl)
            }
        }
    }

    // MARK: - Step Indicator & Bottom Bar

    @ViewBuilder
    private var stepProgressHeader: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Text(
                L10n.format(
                    "wizard.step_indicator",
                    language: activeLanguage,
                    Int64(currentStep.rawValue),
                    Int64(WizardStep.allCases.count),
                    L10n.string(currentStep.titleKey, language: activeLanguage)
                )
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)

            HStack(spacing: OverstintSpacing.xs) {
                ForEach(WizardStep.allCases, id: \.self) { step in
                    let isReached = step.rawValue <= currentStep.rawValue
                    Capsule()
                        .fill(isReached ? Color(hex: accentHexColor) : Color.primary.opacity(0.14))
                        .frame(height: 5)
                }
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    @ViewBuilder
    private var bottomNavigationBar: some View {
        HStack(spacing: OverstintSpacing.md) {
            if let previousStep = WizardStep(rawValue: currentStep.rawValue - 1) {
                Button {
                    isCounterFieldFocused = false
                    withAnimation(.snappy) {
                        currentStep = previousStep
                    }
                } label: {
                    Label(
                        L10n.string("wizard.action.back", language: activeLanguage),
                        systemImage: "chevron.left"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OverstintSpacing.sm)
                }
                .buttonStyle(.bordered)
                .disabled(isSaving)
            }

            if let nextStep = WizardStep(rawValue: currentStep.rawValue + 1) {
                Button {
                    isCounterFieldFocused = false
                    withAnimation(.snappy) {
                        currentStep = nextStep
                    }
                } label: {
                    HStack(spacing: OverstintSpacing.xs) {
                        Text(L10n.string("wizard.action.next", language: activeLanguage))
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OverstintSpacing.sm)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: accentHexColor))
                .disabled(!canAdvanceFromCurrentStep)
            } else {
                Button {
                    isCounterFieldFocused = false
                    Task {
                        await saveVehicle()
                    }
                } label: {
                    HStack(spacing: OverstintSpacing.xs) {
                        if isSaving || isReadingDocument {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        Text(L10n.string("wizard.action.save_vehicle", language: activeLanguage))
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OverstintSpacing.sm)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: accentHexColor))
                .disabled(!canAdvanceFromCurrentStep)
            }
        }
        .padding(.horizontal, OverstintSpacing.lg)
        .padding(.vertical, OverstintSpacing.md)
        .background(.bar)
    }

    // MARK: - Step 1: Identity & Visuals

    @ViewBuilder
    private var identityVisualsStepView: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                HStack {
                    Label(
                        L10n.string("documents.registration.title", language: activeLanguage),
                        systemImage: "doc.text.viewfinder"
                    )
                    .font(.subheadline.weight(.semibold))

                    Spacer()

                    DocumentUploadMenu(
                        labelKey: registrationDocumentPath == nil
                            ? "documents.upload.add_registration"
                            : "documents.upload.replace",
                        isProcessing: isParsingRegistrationDocument
                    ) { data, isPDF, ext in
                        handleRegistrationDocumentPicked(data: data, isPDF: isPDF, fileExtension: ext)
                    }
                    .font(.caption.weight(.semibold))
                }

                if registrationDocumentPath != nil {
                    Text(L10n.string("documents.status.attached", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Text(L10n.string("documents.registration.hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(OverstintSpacing.md)
            .overstintSurfaceCard()

            VehicleHeroCard(
                name: previewDisplayName,
                brand: brand,
                model: model,
                year: year,
                licensePlate: sanitizedOptional(licensePlate),
                usageUnit: usageUnit,
                currentCounter: max(0, currentCounter),
                accentHexColor: accentHexColor,
                visualStyle: visualStyle,
                silhouetteCategory: silhouetteCategory,
                heroImagePath: heroImagePath,
                trackUsageMode: trackUsageMode,
                isInSeasonalStorage: false,
                worstStatus: .ok
            )

            VehicleVisualEditorSection(
                visualStyle: $visualStyle,
                silhouetteCategory: silhouetteBinding,
                accentHexColor: $accentHexColor,
                heroImagePath: $heroImagePath,
                vehicleType: vehicleType,
                brand: brand,
                model: model,
                cutoutService: cutoutService,
                onCreatedTempImagePath: { tempPath in
                    if !createdTempMediaPaths.contains(tempPath) {
                        createdTempMediaPaths.append(tempPath)
                    }
                }
            )

            identityCard
            specsAndCounterCard
        }
    }

    @ViewBuilder
    private var identityCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Text(L10n.string("wizard.identity.vehicle_section", language: activeLanguage))
                .font(.headline)

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("wizard.identity.name_label", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField(
                    L10n.string("wizard.identity.name_placeholder", language: activeLanguage),
                    text: $name
                )
                .textFieldStyle(.roundedBorder)

                if trimmedName.isEmpty {
                    HStack(spacing: OverstintSpacing.sm) {
                        Text(L10n.string("wizard.identity.name_required_hint", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.orange)

                        if let suggested = suggestedBrandModelName {
                            Spacer()
                            Button(
                                L10n.format("wizard.identity.use_brand_model", language: activeLanguage, suggested)
                            ) {
                                name = suggested
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("wizard.identity.type_label", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    L10n.string("wizard.identity.type_label", language: activeLanguage),
                    selection: vehicleTypeBinding
                ) {
                    ForEach(VehicleType.allCases, id: \.self) { type in
                        Text(L10n.string(type.localizationKey, language: activeLanguage))
                            .tag(type)
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("wizard.identity.usage_mode_label", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    L10n.string("wizard.identity.usage_mode_label", language: activeLanguage),
                    selection: trackUsageModeBinding
                ) {
                    ForEach(TrackUsageMode.allCases, id: \.self) { mode in
                        Text(L10n.string(mode.localizationKey, language: activeLanguage))
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(usageModeDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var specsAndCounterCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Text(L10n.string("wizard.identity.specs_section", language: activeLanguage))
                .font(.headline)

            HStack(spacing: OverstintSpacing.md) {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("wizard.identity.brand_label", language: activeLanguage))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        L10n.string("wizard.identity.brand_placeholder", language: activeLanguage),
                        text: $brand
                    )
                    .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("wizard.identity.model_label", language: activeLanguage))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        L10n.string("wizard.identity.model_placeholder", language: activeLanguage),
                        text: $model
                    )
                    .textFieldStyle(.roundedBorder)
                }
            }

            HStack {
                Text(L10n.string("wizard.identity.year_label", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(
                    L10n.string("wizard.identity.year_label", language: activeLanguage),
                    selection: $year
                ) {
                    ForEach(availableYears, id: \.self) { yearOption in
                        Text(String(yearOption)).tag(yearOption)
                    }
                }
                .pickerStyle(.menu)
            }

            if trackUsageMode != .trackOnly {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("wizard.identity.plate_label", language: activeLanguage))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        L10n.string("wizard.identity.plate_placeholder", language: activeLanguage),
                        text: $licensePlate
                    )
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                }
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("wizard.identity.vin_label", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField(
                    L10n.string("wizard.identity.vin_placeholder", language: activeLanguage),
                    text: $vin
                )
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            }

            Divider()

            HStack {
                Text(L10n.string("wizard.identity.usage_unit_label", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(
                    L10n.string("wizard.identity.usage_unit_label", language: activeLanguage),
                    selection: usageUnitBinding
                ) {
                    ForEach(UsageUnit.allCases, id: \.self) { unit in
                        Text(L10n.string(unit.localizationKey, language: activeLanguage))
                            .tag(unit)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Text(L10n.string("wizard.identity.current_counter_label", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                TextField(
                    L10n.string("wizard.identity.current_counter_label", language: activeLanguage),
                    text: currentCounterTextBinding,
                    prompt: Text("0")
                )
                .focused($isCounterFieldFocused)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)

                Text(L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private var usageModeDescription: String {
        switch trackUsageMode {
        case .roadOnly:
            L10n.string("wizard.identity.usage_mode_road_hint", language: activeLanguage)
        case .mixedRoadAndTrack:
            L10n.string("wizard.identity.usage_mode_mixed_hint", language: activeLanguage)
        case .trackOnly:
            L10n.string("wizard.identity.usage_mode_track_hint", language: activeLanguage)
        }
    }

    // MARK: - Preset Helpers & Persistence

    private func loadComponentPresets() {
        let bundle = PresetFactory.makePresets(
            vehicleType: vehicleType,
            trackUsageMode: trackUsageMode,
            usageUnit: usageUnit,
            language: activeLanguage
        )
        componentDrafts = bundle.components.map(WizardComponentDraft.init(preset:))
    }

    private func refreshComponentDraftsIfNotCustomized() {
        guard !hasCustomizedComponents else { return }
        loadComponentPresets()
    }

    private func sanitizedOptional(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func handleRegistrationDocumentPicked(data: Data, isPDF: Bool, fileExtension: String) {
        isParsingRegistrationDocument = true
        Task { @MainActor in
            defer { isParsingRegistrationDocument = false }
            if let savedPath = try? await LocalMediaStore.shared.saveDocumentData(
                data,
                fileExtension: fileExtension
            ) {
                registrationDocumentPath = savedPath
                createdTempMediaPaths.append(savedPath)
            }

            if let parsed = await DocumentParserAI.parseRegistration(
                data: data,
                isPDF: isPDF,
                aiService: aiService,
                language: activeLanguage
            ) {
                if let parsedBrand = parsed.brand, !parsedBrand.isEmpty { brand = parsedBrand }
                if let parsedModel = parsed.model, !parsedModel.isEmpty { model = parsedModel }
                if let parsedYear = parsed.year, parsedYear > 1900 { year = parsedYear }
                if let parsedPlate = parsed.licensePlate, !parsedPlate.isEmpty { licensePlate = parsedPlate }
                if let parsedVin = parsed.vin, !parsedVin.isEmpty { vin = parsedVin }
                if let parsedDate = parsed.registrationDate {
                    bureaucracyDraft.hasRegistrationDate = true
                    bureaucracyDraft.registrationDate = parsedDate
                    bureaucracyDraft.isRegistrationDateSet = true
                    bureaucracyDraft.recalculateRoadDeadlines()
                    bureaucracyDraft.applyLoadedRoadTaxReceipt()
                }
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let combined = [brand, model].filter { !$0.isEmpty }.joined(separator: " ")
                    if !combined.isEmpty { name = combined }
                }
            }
        }
    }

    private func saveVehicle() async {
        guard !isSaving, !trimmedName.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }

        let now = Date.now
        let safeCounter = max(0, NumberFieldText.parse(currentCounterText, language: activeLanguage) ?? currentCounter)
        let isRoadLegal = BureaucracyEngine.shouldGenerateRoadDeadlines(for: trackUsageMode)
        let effectiveRegistrationDate: Date? = (isRoadLegal && bureaucracyDraft.hasRegistrationDate)
            ? bureaucracyDraft.registrationDate
            : nil
        let sanitizedPlate = isRoadLegal ? sanitizedOptional(licensePlate)?.uppercased() : nil

        let vehicle = Vehicle(
            name: trimmedName,
            type: vehicleType,
            trackUsageMode: trackUsageMode,
            brand: brand.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            year: year,
            licensePlate: sanitizedPlate,
            vin: sanitizedOptional(vin)?.uppercased(),
            registrationDate: effectiveRegistrationDate,
            purchaseDate: trackUsageMode == .trackOnly ? purchaseDate : nil,
            usageUnit: usageUnit,
            currentCounter: safeCounter,
            accentHexColor: accentHexColor,
            visualStyle: visualStyle,
            silhouetteCategory: silhouetteCategory,
            heroImagePath: heroImagePath,
            registrationDocumentPath: registrationDocumentPath,
            createdAt: now
        )
        modelContext.insert(vehicle)

        // Initial OdometerLog baseline required by ProjectionEngine
        let initialOdometerLog = OdometerLog(
            vehicle: vehicle,
            value: safeCounter,
            recordedAt: now,
            source: .manual,
            note: L10n.string("wizard.initial_odometer_note", language: activeLanguage)
        )
        vehicle.odometerLogs.append(initialOdometerLog)

        // Included MaintenanceComponents
        vehicle.components.append(contentsOf: WizardComponentDraft.makeComponents(
            from: componentDrafts,
            vehicle: vehicle,
            vehicleCounter: safeCounter,
            ageStart: componentAgeStart,
            trackUsageMode: trackUsageMode,
            language: activeLanguage,
            referenceDate: now
        ))

        // Bureaucracy & Warranties via BureaucracyEngine
        if isRoadLegal {
            if bureaucracyDraft.enableInspection {
                var inspectionDraft = BureaucracyEngine.inspectionDraft(
                    registrationDate: bureaucracyDraft.registrationDate,
                    referenceDate: now,
                    language: activeLanguage
                )
                inspectionDraft.expiryDate = bureaucracyDraft.resolvedInspectionDate()
                let inspectionDeadline = BureaucracyEngine.makeDeadline(
                    from: inspectionDraft,
                    vehicle: vehicle
                )
                vehicle.deadlines.append(inspectionDeadline)
            }

            if bureaucracyDraft.enableInsurance {
                let insuranceDraft = BureaucracyEngine.insuranceDraft(
                    expiryDate: bureaucracyDraft.insuranceDate,
                    language: activeLanguage
                )
                let insuranceDeadline = BureaucracyEngine.makeDeadline(
                    from: insuranceDraft,
                    vehicle: vehicle
                )
                insuranceDeadline.providerName = sanitizedOptional(bureaucracyDraft.insuranceProvider)
                insuranceDeadline.policyOrContractNumber = sanitizedOptional(bureaucracyDraft.insurancePolicyNumber)
                insuranceDeadline.notes = sanitizedOptional(bureaucracyDraft.insuranceNotes)
                insuranceDeadline.documentAttachmentPath = bureaucracyDraft.insuranceDocumentPath
                if let cost = bureaucracyDraft.insuranceCost, cost.isFinite, cost > 0 {
                    insuranceDeadline.estimatedCost = cost
                }
                vehicle.deadlines.append(insuranceDeadline)
            }

            if bureaucracyDraft.enableRoadTax {
                let roadTaxDraft = BureaucracyEngine.roadTaxDraft(
                    expiryDate: bureaucracyDraft.resolvedRoadTaxDate(),
                    language: activeLanguage
                )
                let roadTaxDeadline = BureaucracyEngine.makeDeadline(
                    from: roadTaxDraft,
                    vehicle: vehicle
                )
                roadTaxDeadline.documentAttachmentPath = bureaucracyDraft.roadTaxDocumentPath
                roadTaxDeadline.notes = sanitizedOptional(bureaucracyDraft.roadTaxNotes)
                if let cost = bureaucracyDraft.roadTaxCost, cost.isFinite, cost > 0 {
                    roadTaxDeadline.estimatedCost = cost
                }
                vehicle.deadlines.append(roadTaxDeadline)
            }
        }

        if bureaucracyDraft.enableManufacturerWarranty {
            let warrantyDraft = BureaucracyEngine.warrantyDraft(
                kind: .warrantyManufacturer,
                expiryDate: bureaucracyDraft.manufacturerWarrantyDate,
                language: activeLanguage
            )
            let warrantyDeadline = BureaucracyEngine.makeDeadline(
                from: warrantyDraft,
                vehicle: vehicle,
                counterLimit: bureaucracyDraft.manufacturerWarrantyCounterLimit.flatMap { $0 > 0 ? $0 : nil }
            )
            vehicle.deadlines.append(warrantyDeadline)
        }

        if bureaucracyDraft.enableExtendedWarranty {
            let extendedDraft = BureaucracyEngine.warrantyDraft(
                kind: .warrantyExtended,
                expiryDate: bureaucracyDraft.extendedWarrantyDate,
                language: activeLanguage
            )
            let extendedDeadline = BureaucracyEngine.makeDeadline(
                from: extendedDraft,
                vehicle: vehicle,
                counterLimit: bureaucracyDraft.extendedWarrantyCounterLimit.flatMap { $0 > 0 ? $0 : nil }
            )
            vehicle.deadlines.append(extendedDeadline)
        }

        // Track Mode: Road Baseline Setup + Pre/Post-Track Checklists
        if trackUsageMode != .roadOnly {
            let presetBundle = PresetFactory.makePresets(
                vehicleType: vehicleType,
                trackUsageMode: trackUsageMode,
                usageUnit: usageUnit,
                language: activeLanguage
            )

            let baselineName = presetBundle.roadBaselineSetup?.localizedName
                ?? L10n.string("preset.setup.road_baseline", language: activeLanguage)
            let baseline = VehicleSetup(
                vehicle: vehicle,
                name: baselineName,
                isRoadBaseline: true,
                targetColdFrontBar: roadBaselineDraft.targetColdFrontBar,
                targetColdRearBar: roadBaselineDraft.targetColdRearBar,
                notes: sanitizedOptional(roadBaselineDraft.notes),
                updatedAt: now
            )
            vehicle.setups.append(baseline)
            vehicle.activeSetupID = baseline.id

            for checklistPreset in presetBundle.checklists {
                let checklist = TrackChecklist(
                    vehicle: vehicle,
                    title: checklistPreset.localizedTitle,
                    phase: checklistPreset.phase
                )
                for itemPreset in checklistPreset.items {
                    let item = ChecklistItem(
                        checklist: checklist,
                        title: itemPreset.localizedTitle,
                        torqueSpecNm: itemPreset.torqueSpecNm,
                        isChecked: false,
                        sortOrder: itemPreset.sortOrder
                    )
                    checklist.items.append(item)
                }
                vehicle.checklists.append(checklist)
            }
        }

        do {
            try modelContext.save()
        } catch {
            modelContext.delete(vehicle)
            saveErrorMessage = L10n.string("wizard.save_error.message", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        let resolvedPreferences = preferences ?? AppPreferences()
        let shouldRequestAuthorization = enableReminderPreview && resolvedPreferences.notificationsEnabled
        let context = modelContext
        let language = activeLanguage
        Task { @MainActor in
            _ = await NotificationScheduler.rescheduleAll(
                in: context,
                preferences: resolvedPreferences,
                language: language,
                requestAuthorizationIfNeeded: shouldRequestAuthorization
            )
        }

        // Delete superseded temp files. The hero image and the registration document are referenced by the
        // saved vehicle: never delete them. Insurance / road tax documents of a card that is off are not
        // referenced either (G7).
        let supersededPaths = createdTempMediaPaths.filter { $0 != heroImagePath && $0 != registrationDocumentPath }
            + bureaucracyDraft.unusedDocumentPaths(isRoadLegal: isRoadLegal)
        await cleanupMediaPaths(supersededPaths)

        didSaveTrigger.toggle()
        onVehicleCreated?(vehicle)
        dismiss()
    }

    private func cancelWizard() async {
        // Nothing was saved: the wizard's own files are referenced by nothing.
        let draftDocumentPaths = [bureaucracyDraft.insuranceDocumentPath, bureaucracyDraft.roadTaxDocumentPath]
            .compactMap { $0 }
        await cleanupMediaPaths(createdTempMediaPaths + draftDocumentPaths)
        createdTempMediaPaths.removeAll()
        dismiss()
    }

    private func cleanupMediaPaths(_ paths: [String]) async {
        for path in Set(paths) {
            try? await LocalMediaStore.shared.delete(relativePath: path)
        }
    }
}

// MARK: - Step 4: Summary, Road Baseline & Track Checklists

/// Wizard Step 4 view summarizing the vehicle, active components/deadlines,
/// editable Road Baseline pressures, Pre/Post-Track checklist preview, and local reminder readiness.
struct WizardSummaryStepView: View {
    let previewName: String
    let brand: String
    let model: String
    let year: Int
    let licensePlate: String?
    let vehicleType: VehicleType
    let usageUnit: UsageUnit
    let currentCounter: Double
    let accentHexColor: String
    let visualStyle: VehicleVisualStyle
    let silhouetteCategory: SilhouetteCategory
    let heroImagePath: String?
    let trackUsageMode: TrackUsageMode
    let componentDrafts: [WizardComponentDraft]
    let bureaucracyDraft: WizardBureaucracyDraft
    @Binding var roadBaselineDraft: WizardRoadBaselineDraft
    @Binding var enableReminderPreview: Bool
    let onEditedRoadBaseline: @MainActor () -> Void

    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var pressureUnit: TrackEngine.PressureUnitPreference {
        (preferences ?? AppPreferences()).effectivePressureUnit(locale: locale)
    }

    private var activeComponentCount: Int {
        componentDrafts.filter(\.isIncluded).count
    }

    private var activeDeadlineCount: Int {
        bureaucracyDraft.enabledDeadlineCount(for: trackUsageMode)
    }

    private var checklistPreviews: [PresetFactory.ChecklistPreset] {
        guard trackUsageMode != .roadOnly else { return [] }
        return PresetFactory.makePresets(
            vehicleType: vehicleType,
            trackUsageMode: trackUsageMode,
            usageUnit: usageUnit,
            language: activeLanguage
        ).checklists
    }

    private func pressureBinding(for canonicalBar: Binding<Double?>) -> Binding<Double?> {
        Binding<Double?>(
            get: {
                canonicalBar.wrappedValue.map { bar in
                    let converted = TrackEngine.convertPressureFromBar(bar, to: pressureUnit)
                    let scale = pressureUnit == .bar ? 100.0 : 10.0
                    return (converted * scale).rounded() / scale
                }
            },
            set: { newValue in
                onEditedRoadBaseline()
                guard let newValue, newValue > 0 else {
                    canonicalBar.wrappedValue = nil
                    return
                }
                switch pressureUnit {
                case .bar:
                    canonicalBar.wrappedValue = newValue
                case .psi:
                    canonicalBar.wrappedValue = newValue / TrackEngine.barToPsiFactor
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
            VehicleHeroCard(
                name: previewName,
                brand: brand,
                model: model,
                year: year,
                licensePlate: licensePlate,
                usageUnit: usageUnit,
                currentCounter: currentCounter,
                accentHexColor: accentHexColor,
                visualStyle: visualStyle,
                silhouetteCategory: silhouetteCategory,
                heroImagePath: heroImagePath,
                trackUsageMode: trackUsageMode,
                isInSeasonalStorage: false,
                worstStatus: .ok
            )

            overviewMetricsCard

            if trackUsageMode != .roadOnly {
                roadBaselineCard
                checklistsPreviewCard
            }

            reminderReadinessCard
        }
    }

    @ViewBuilder
    private var overviewMetricsCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Text(L10n.string("wizard.summary.metrics_title", language: activeLanguage))
                .font(.headline)

            HStack(spacing: OverstintSpacing.md) {
                summaryMetricTile(
                    title: L10n.string("wizard.summary.active_components", language: activeLanguage),
                    value: "\(activeComponentCount)",
                    systemImage: "wrench.and.screwdriver.fill",
                    tint: .blue
                )

                summaryMetricTile(
                    title: L10n.string("wizard.summary.active_deadlines", language: activeLanguage),
                    value: "\(activeDeadlineCount)",
                    systemImage: "calendar.badge.clock",
                    tint: .orange
                )

                summaryMetricTile(
                    title: L10n.string("wizard.summary.initial_counter", language: activeLanguage),
                    value: OverstintFormatters.counter(
                        currentCounter,
                        unit: usageUnit,
                        language: activeLanguage
                    ),
                    systemImage: "gauge.with.dots.needle.33percent",
                    tint: .green
                )
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private func summaryMetricTile(
        title: String,
        value: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OverstintSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
        )
    }

    @ViewBuilder
    private var roadBaselineCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Label(
                    L10n.string("wizard.summary.road_baseline_title", language: activeLanguage),
                    systemImage: "slider.horizontal.3"
                )
                .font(.headline)

                Text(L10n.string("wizard.summary.road_baseline_subtitle", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("wizard.summary.cold_front_pressure", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                TextField(
                    L10n.string("wizard.summary.cold_front_pressure", language: activeLanguage),
                    value: pressureBinding(for: $roadBaselineDraft.targetColdFrontBar),
                    format: .number.precision(.fractionLength(0...2)),
                    prompt: Text("—")
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)

                Text(L10n.string(pressureUnit.localizationKey, language: activeLanguage))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("wizard.summary.cold_rear_pressure", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                TextField(
                    L10n.string("wizard.summary.cold_rear_pressure", language: activeLanguage),
                    value: pressureBinding(for: $roadBaselineDraft.targetColdRearBar),
                    format: .number.precision(.fractionLength(0...2)),
                    prompt: Text("—")
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)

                Text(L10n.string(pressureUnit.localizationKey, language: activeLanguage))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("wizard.summary.baseline_notes_label", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(
                    L10n.string("wizard.summary.baseline_notes", language: activeLanguage),
                    text: Binding(
                        get: { roadBaselineDraft.notes },
                        set: { newNotes in
                            onEditedRoadBaseline()
                            roadBaselineDraft.notes = newNotes
                        }
                    ),
                    axis: .vertical
                )
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L10n.string("wizard.summary.baseline_notes_label", language: activeLanguage))
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var checklistsPreviewCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("wizard.summary.checklists_title", language: activeLanguage),
                systemImage: "checklist"
            )
            .font(.headline)

            ForEach(checklistPreviews, id: \.phase) { checklist in
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    HStack {
                        Text(checklist.localizedTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.purple)

                        Spacer()

                        Text(
                            L10n.format(
                                "wizard.summary.checklists_items_count",
                                language: activeLanguage,
                                Int64(checklist.items.count)
                            )
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }

                    ForEach(checklist.items, id: \.sortOrder) { item in
                        HStack(alignment: .firstTextBaseline, spacing: OverstintSpacing.sm) {
                            Image(systemName: "circle")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)

                            Text(item.localizedTitle)
                                .font(.caption)
                                .foregroundStyle(.primary)

                            Spacer(minLength: OverstintSpacing.xs)

                            if let torque = item.torqueSpecNm {
                                OverstintPillBadge(
                                    verbatim: torque,
                                    tint: .orange
                                )
                            }
                        }
                    }
                }
                .padding(OverstintSpacing.md)
                .background(
                    RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                )
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var reminderReadinessCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Label(
                L10n.string("wizard.summary.reminders_title", language: activeLanguage),
                systemImage: "bell.badge.fill"
            )
            .font(.headline)

            Toggle(
                L10n.string("wizard.summary.reminders_toggle", language: activeLanguage),
                isOn: $enableReminderPreview
            )
            .font(.subheadline)

            Text(L10n.string("wizard.summary.reminders_note", language: activeLanguage))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }
}
