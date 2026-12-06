import PhotosUI
import SwiftData
import SwiftUI

/// Global 3-in-1 service logging sheet supporting Ordinary Maintenance (with batch component wear resets),
/// Unexpected Repairs (with active warranty coverage warning), Warranty Claims, locale-aware cost breakdowns,
/// photo attachments via `LocalMediaStore`, and optional Phase 4 AI prefill hooks.
struct AddServiceLogView: View {
    private static let maxAttachmentCount = 5
    private static let maxDowntimeDays = 365

    private struct EvaluatedResetComponent: Identifiable {
        let component: MaintenanceComponent
        let evaluation: WearEvaluation

        var id: UUID { component.id }
    }

    let preselectedVehicleID: UUID?
    let initialCategory: ServiceCategory
    let preselectedComponentIDs: [UUID]
    let onRequestAddVehicle: (@MainActor () -> Void)?
    let onSaved: (@MainActor (Vehicle, ServiceLog) -> Void)?
    let onRequestScanInvoice: (@MainActor (Vehicle?, @escaping @MainActor (ServiceLogAIPrefill) -> Void) -> Void)?
    let onRequestFillFromText: (@MainActor (Vehicle?, @escaping @MainActor (ServiceLogAIPrefill) -> Void) -> Void)?
    let aiService: any LocalAIServiceProviding
    let ocrService: any InvoiceOCRProviding

    @Query(sort: \Vehicle.createdAt, order: .reverse) private var vehicles: [Vehicle]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var selectedVehicleID: UUID?
    @State private var category: ServiceCategory
    @State private var title: String = ""
    @State private var hasManuallyEditedTitle: Bool = false
    @State private var date: Date = .now
    @State private var counterAtServiceText: String = ""
    @State private var performedBy: PerformerType = .workshop
    @State private var workshopName: String = ""

    // Ordinary maintenance
    @State private var selectedComponentIDs: Set<UUID> = []
    @State private var isShowingInactiveComponents: Bool = false
    @State private var pendingNewComponents: [MaintenanceComponent] = []
    /// Selected components marked Replaced on repair and warranty entries; the others are Checked.
    @State private var replacedComponentIDs: Set<UUID> = []
    @State private var deselectedCheckedCount = 0
    @State private var isShowingNewComponentForm: Bool = false

    // Unexpected repair
    @State private var symptomDescription: String = ""
    @State private var trackDowntimeDays: Bool = false
    @State private var downtimeDays: Int = 1

    // Warranty claim
    @State private var warrantyType: WarrantyClaimType? = .legalManufacturer
    @State private var claimNumber: String = ""
    @State private var coveredValueEstimateText: String = ""

    // Costs
    @State private var partsCostText: String = ""
    @State private var laborCostText: String = ""
    @State private var useManualTotalOverride: Bool = false
    @State private var totalCostOverrideText: String = ""

    // Notes & attachments
    @State private var notes: String = ""
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var attachmentPaths: [String] = []
    @State private var sessionCreatedAttachmentPaths: Set<String> = []
    @State private var photoImportTask: Task<Void, Never>?
    @State private var isImportingPhotos: Bool = false
    @State private var isShowingPhotoError: Bool = false
    @State private var photoErrorMessage: String = ""

    // Lifecycle & persistence
    @State private var didInitialize: Bool = false
    @State private var isSaving: Bool = false
    @State private var isCanceling: Bool = false
    @State private var didSaveTrigger: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""
    @State private var isShowingInvoiceScannerSheet: Bool = false
    @State private var isShowingQuickEntrySheet: Bool = false

    /// Creates the global 3-in-1 service log form with optional preselection and Phase 4 AI hooks.
    init(
        preselectedVehicleID: UUID? = nil,
        initialCategory: ServiceCategory = .ordinary,
        preselectedComponentIDs: [UUID] = [],
        onRequestAddVehicle: (@MainActor () -> Void)? = nil,
        onSaved: (@MainActor (Vehicle, ServiceLog) -> Void)? = nil,
        onRequestScanInvoice: (@MainActor (Vehicle?, @escaping @MainActor (ServiceLogAIPrefill) -> Void) -> Void)? = nil,
        onRequestFillFromText: (@MainActor (Vehicle?, @escaping @MainActor (ServiceLogAIPrefill) -> Void) -> Void)? = nil,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        ocrService: any InvoiceOCRProviding = InvoiceOCRService.shared
    ) {
        self.preselectedVehicleID = preselectedVehicleID
        self.initialCategory = initialCategory
        self.preselectedComponentIDs = preselectedComponentIDs
        self.onRequestAddVehicle = onRequestAddVehicle
        self.onSaved = onSaved
        self.onRequestScanInvoice = onRequestScanInvoice
        self.onRequestFillFromText = onRequestFillFromText
        self.aiService = aiService
        self.ocrService = ocrService
        self._category = State(initialValue: initialCategory)
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var effectiveCurrencyCode: String {
        (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
    }

    private var selectedVehicle: Vehicle? {
        if let selectedVehicleID,
           let matched = vehicles.first(where: { $0.id == selectedVehicleID }) {
            return matched
        }
        return vehicles.first
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedCounterAtService: Double? {
        parseNonNegativeDecimal(counterAtServiceText)
    }

    private var isCounterValid: Bool {
        parsedCounterAtService != nil
    }

    private var parsedPartsCost: Double? {
        parseOptionalCost(partsCostText)
    }

    private var parsedLaborCost: Double? {
        parseOptionalCost(laborCostText)
    }

    private var parsedTotalCostOverride: Double? {
        parseOptionalCost(totalCostOverrideText)
    }

    private var parsedCoveredValueEstimate: Double? {
        parseOptionalCost(coveredValueEstimateText)
    }

    private var areCostInputsValid: Bool {
        guard parsedPartsCost != nil, parsedLaborCost != nil else {
            return false
        }
        if useManualTotalOverride && parsedTotalCostOverride == nil {
            return false
        }
        if category == .warranty && parsedCoveredValueEstimate == nil {
            return false
        }
        return true
    }

    private var resolvedCalculatedTotalCost: Double {
        let parts = parsedPartsCost ?? 0
        let labor = parsedLaborCost ?? 0
        let overrideValue = useManualTotalOverride ? (parsedTotalCostOverride ?? 0) : nil
        return ServiceLogEngine.resolveTotalCost(
            category: category,
            partsCost: parts,
            laborCost: labor,
            totalCostOverride: overrideValue
        )
    }

    private var activeWarrantyCoverages: [ActiveWarrantyCoverage] {
        guard category == .unexpectedRepair, let vehicle = selectedVehicle else {
            return []
        }
        let checkCounter = parsedCounterAtService ?? vehicle.currentCounter
        return ServiceLogEngine.activeWarrantyCoverages(
            for: vehicle,
            at: date,
            counter: checkCounter,
            calendar: calendar
        )
    }

    private var remainingAttachmentSlots: Int {
        max(0, Self.maxAttachmentCount - attachmentPaths.count)
    }

    private var hasSessionEdits: Bool {
        !sessionCreatedAttachmentPaths.isEmpty
            || !trimmedTitle.isEmpty
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSave: Bool {
        selectedVehicle != nil
            && !trimmedTitle.isEmpty
            && isCounterValid
            && areCostInputsValid
            && !isSaving
            && !isCanceling
            && !isImportingPhotos
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { title },
            set: { newValue in
                hasManuallyEditedTitle = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                title = newValue
            }
        )
    }

    private var vehicleSelectionBinding: Binding<UUID> {
        Binding(
            get: { selectedVehicle?.id ?? UUID() },
            set: { newID in
                guard selectedVehicleID != newID else { return }
                selectedVehicleID = newID
                if let newVehicle = vehicles.first(where: { $0.id == newID }) {
                    counterAtServiceText = formatPlainNumber(newVehicle.currentCounter, maxFractionDigits: 1)
                    pendingNewComponents.removeAll()
                    let validIDs = Set(newVehicle.components.map(\.id))
                    selectedComponentIDs = selectedComponentIDs.intersection(validIDs)
                    syncSuggestedTitleIfNeeded(for: newVehicle)
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if vehicles.isEmpty {
                    emptyStateView
                } else if let vehicle = selectedVehicle {
                    serviceForm(for: vehicle)
                }
            }
            .navigationTitle(L10n.string("service.add.nav_title", language: activeLanguage))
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

                if !vehicles.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.string("common.save", language: activeLanguage)) {
                            saveServiceLog()
                        }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                    }
                }
            }
            .interactiveDismissDisabled(hasSessionEdits || isImportingPhotos || isSaving)
            .sensoryFeedback(.success, trigger: didSaveTrigger)
            .onAppear(perform: initializeIfNeeded)
            .onChange(of: vehicles.map(\.id)) { _, _ in
                handleVehiclesChanged(vehicles)
            }
            .onChange(of: category) { oldCategory, newCategory in
                handleCategoryChange(from: oldCategory, to: newCategory)
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                let items = newItems
                selectedPhotoItems = []
                startPhotoImport(items)
            }
            .alert(
                L10n.string("service.add.error.photo_import_title", language: activeLanguage),
                isPresented: $isShowingPhotoError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(photoErrorMessage)
            }
            .alert(
                L10n.string("service.add.error.save_title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
            .sheet(isPresented: $isShowingInvoiceScannerSheet) {
                if let vehicle = selectedVehicle {
                    let context = AIVehicleContext(vehicle: vehicle)
                    InvoiceScannerSheet(
                        vehicleContext: context,
                        allowAttachment: remainingAttachmentSlots > 0,
                        aiService: aiService,
                        ocrService: ocrService
                    ) { prefill in
                        applyAIPrefill(prefill)
                    }
                }
            }
            .sheet(isPresented: $isShowingQuickEntrySheet) {
                if let vehicle = selectedVehicle {
                    let context = AIVehicleContext(vehicle: vehicle)
                    QuickEntryAISheet(
                        vehicleContext: context,
                        aiService: aiService
                    ) { prefill in
                        applyAIPrefill(prefill)
                    }
                }
            }
            .sheet(isPresented: $isShowingNewComponentForm) {
                if let vehicle = selectedVehicle {
                    AddComponentSheet(
                        vehicle: vehicle,
                        onCreateDraft: { component in
                            pendingNewComponents.append(component)
                            selectedComponentIDs.insert(component.id)
                            syncSuggestedTitleIfNeeded(for: vehicle)
                        }
                    )
                }
            }
        }
    }

    // MARK: - AI Prefill Hook (Phase 4)

    /// Applies an optional AI-extracted prefill payload (`InvoiceParserAI` / `QuickEntryAI` in Phase 4)
    /// into the active form fields without bypassing manual validation.
    func applyAIPrefill(_ prefill: ServiceLogAIPrefill) {
        if let newCategory = prefill.category {
            category = newCategory
        }
        if let newTitle = sanitizedOptional(prefill.title) {
            title = newTitle
            hasManuallyEditedTitle = true
        }
        if let newDate = prefill.date {
            date = newDate
        }
        if let newCounter = prefill.counterAtService, newCounter.isFinite, newCounter >= 0 {
            counterAtServiceText = formatPlainNumber(newCounter, maxFractionDigits: 1)
        }
        if let newPerformer = prefill.performedBy {
            performedBy = newPerformer
        }
        if let newWorkshop = sanitizedOptional(prefill.workshopName) {
            workshopName = newWorkshop
        }
        if let newParts = prefill.partsCost, newParts.isFinite, newParts >= 0 {
            partsCostText = formatPlainNumber(newParts, maxFractionDigits: 2)
        }
        if let newLabor = prefill.laborCost, newLabor.isFinite, newLabor >= 0 {
            laborCostText = formatPlainNumber(newLabor, maxFractionDigits: 2)
        }
        if let newOverride = prefill.totalCostOverride, newOverride.isFinite, newOverride >= 0 {
            useManualTotalOverride = true
            totalCostOverrideText = formatPlainNumber(newOverride, maxFractionDigits: 2)
        }
        if ServiceLogEngine.suggestsComponents(category), !prefill.matchedComponentIDs.isEmpty, let vehicle = selectedVehicle {
            let validIDs = Set(vehicle.components.map(\.id))
            let matched = Set(prefill.matchedComponentIDs).intersection(validIDs)
            if !matched.isEmpty {
                selectedComponentIDs = matched
                syncSuggestedTitleIfNeeded(for: vehicle)
            }
        }
        if let newSymptom = sanitizedOptional(prefill.symptomDescription) {
            symptomDescription = newSymptom
        }
        if let newDowntime = prefill.downtimeDays {
            trackDowntimeDays = true
            downtimeDays = max(0, min(Self.maxDowntimeDays, newDowntime))
        }
        if let newWarrantyType = prefill.warrantyType {
            warrantyType = newWarrantyType
        }
        if let newClaim = sanitizedOptional(prefill.claimNumber) {
            claimNumber = newClaim
        }
        if let newCovered = prefill.coveredValueEstimate, newCovered.isFinite, newCovered >= 0 {
            coveredValueEstimateText = formatPlainNumber(newCovered, maxFractionDigits: 2)
        }
        if let newNotes = sanitizedOptional(prefill.notes) {
            notes = newNotes
        }
        if !prefill.attachmentPaths.isEmpty {
            for rawPath in prefill.attachmentPaths {
                guard attachmentPaths.count < Self.maxAttachmentCount,
                      let path = sanitizedOptional(rawPath),
                      !attachmentPaths.contains(path) else {
                    continue
                }
                attachmentPaths.append(path)
                sessionCreatedAttachmentPaths.insert(path)
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                L10n.string("service.add.empty.title", language: activeLanguage),
                systemImage: "wrench.and.screwdriver"
            )
        } description: {
            Text(L10n.string("service.add.empty.subtitle", language: activeLanguage))
        } actions: {
            if let onRequestAddVehicle {
                Button {
                    onRequestAddVehicle()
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

    // MARK: - Main Form

    private func serviceForm(for vehicle: Vehicle) -> some View {
        Form {
            vehicleAndCategorySection(for: vehicle)

            if category == .unexpectedRepair && !activeWarrantyCoverages.isEmpty {
                activeWarrantyBannerSection(for: vehicle, coverages: activeWarrantyCoverages)
            }

            coreDetailsSection(for: vehicle)
            categorySpecificSection(for: vehicle)
            costBreakdownSection
            notesAndAttachmentsSection
        }
    }

    // MARK: - Section 1: Vehicle & Category

    @ViewBuilder
    private func vehicleAndCategorySection(for vehicle: Vehicle) -> some View {
        Section(L10n.string("service.add.section.vehicle_category", language: activeLanguage)) {
            if vehicles.count > 1 {
                Picker(
                    L10n.string("service.add.field.vehicle", language: activeLanguage),
                    selection: vehicleSelectionBinding
                ) {
                    ForEach(vehicles) { candidate in
                        Text(candidate.name)
                            .tag(candidate.id)
                    }
                }
            } else {
                LabeledContent(
                    L10n.string("service.add.field.vehicle", language: activeLanguage),
                    value: vehicle.name
                )
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                Text(L10n.string("service.add.field.category", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    L10n.string("service.add.field.category", language: activeLanguage),
                    selection: $category
                ) {
                    ForEach(ServiceCategory.allCases, id: \.self) { serviceCategory in
                        Text(L10n.string(serviceCategory.localizationKey, language: activeLanguage))
                            .tag(serviceCategory)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, OverstintSpacing.xs)

            HStack(spacing: OverstintSpacing.sm) {
                aiActionButton(
                    titleKey: "service.add.ai.scan_invoice",
                    systemImage: "doc.viewfinder",
                    tint: .accentColor
                ) {
                    if let onRequestScanInvoice {
                        onRequestScanInvoice(vehicle) { prefill in
                            applyAIPrefill(prefill)
                        }
                    } else {
                        isShowingInvoiceScannerSheet = true
                    }
                }

                aiActionButton(
                    titleKey: "service.add.ai.fill_from_text",
                    systemImage: "sparkles",
                    tint: .purple
                ) {
                    if let onRequestFillFromText {
                        onRequestFillFromText(vehicle) { prefill in
                            applyAIPrefill(prefill)
                        }
                    } else {
                        isShowingQuickEntrySheet = true
                    }
                }
            }
            .padding(.vertical, OverstintSpacing.xs)
        }
    }

    private func aiActionButton(
        titleKey: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(
                L10n.string(titleKey, language: activeLanguage),
                systemImage: systemImage
            )
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(tint)
        .disabled(isSaving || isCanceling || isImportingPhotos)
    }

    // MARK: - Active Warranty Warning Banner

    private func activeWarrantyBannerSection(
        for vehicle: Vehicle,
        coverages: [ActiveWarrantyCoverage]
    ) -> some View {
        Section {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                HStack(spacing: OverstintSpacing.sm) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.title3)
                        .foregroundStyle(.teal)
                        .accessibilityHidden(true)

                    Text(L10n.string("service.add.warranty_banner.title", language: activeLanguage))
                        .font(.headline)
                        .foregroundStyle(.primary)
                }

                Text(L10n.string("service.add.warranty_banner.message", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                ForEach(coverages) { coverage in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(coverage.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Text(warrantyCoverageSummary(coverage, unit: vehicle.usageUnit))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }

                Button {
                    withAnimation(.snappy) {
                        category = .warranty
                    }
                } label: {
                    Label(
                        L10n.string("service.add.warranty_banner.switch_action", language: activeLanguage),
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .padding(.top, OverstintSpacing.xs)
            }
            .padding(.vertical, OverstintSpacing.xs)
            .listRowBackground(Color.teal.opacity(0.10))
        }
    }

    // MARK: - Section 2: Core Details

    @ViewBuilder
    private func coreDetailsSection(for vehicle: Vehicle) -> some View {
        Section(L10n.string("service.add.section.core", language: activeLanguage)) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                LabeledContent(L10n.string("service.add.field.title", language: activeLanguage)) {
                    TextField(
                        L10n.string("service.add.field.title_placeholder", language: activeLanguage),
                        text: titleBinding
                    )
                    .multilineTextAlignment(.trailing)
                }

                if trimmedTitle.isEmpty {
                    Text(L10n.string("service.add.title_required_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            DatePicker(
                L10n.string("service.add.field.date", language: activeLanguage),
                selection: $date,
                displayedComponents: [.date]
            )

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                HStack(spacing: OverstintSpacing.sm) {
                    Text(L10n.string("service.add.field.counter", language: activeLanguage))
                    Spacer()
                    TextField(
                        L10n.string("service.add.field.counter_placeholder", language: activeLanguage),
                        text: $counterAtServiceText
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()

                    Text(L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                        .foregroundStyle(.secondary)
                }

                if !isCounterValid {
                    Text(L10n.string("service.add.counter_invalid_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let parsedCounter = parsedCounterAtService,
                          parsedCounter > vehicle.currentCounter {
                    let formattedNewCounter = OverstintFormatters.counter(
                        parsedCounter,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    )
                    Label(
                        L10n.format(
                            "service.add.counter_advance_hint",
                            language: activeLanguage,
                            formattedNewCounter
                        ),
                        systemImage: "arrow.up.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.blue)
                }
            }

            Picker(
                L10n.string("service.add.field.performed_by", language: activeLanguage),
                selection: $performedBy
            ) {
                ForEach(PerformerType.allCases, id: \.self) { performer in
                    Text(L10n.string(performer.localizationKey, language: activeLanguage))
                        .tag(performer)
                }
            }

            LabeledContent(L10n.string("service.add.field.workshop_name", language: activeLanguage)) {
                TextField(
                    L10n.string("service.add.field.workshop_placeholder", language: activeLanguage),
                    text: $workshopName
                )
                .multilineTextAlignment(.trailing)
            }
        }
    }

    // MARK: - Section 3: Category-Specific Section

    @ViewBuilder
    private func categorySpecificSection(for vehicle: Vehicle) -> some View {
        // Picker shown exactly for ServiceLogEngine.resetsComponents(category)
        switch category {
        case .ordinary, .generalMaintenance:
            ordinaryComponentsSection(for: vehicle)
        case .unexpectedRepair:
            unexpectedRepairSection
            ordinaryComponentsSection(for: vehicle)
        case .warranty:
            warrantyClaimSection
            ordinaryComponentsSection(for: vehicle)
        }
    }

    private func ordinaryComponentsSection(for vehicle: Vehicle) -> some View {
        let grouped = categorizedComponents(for: vehicle)
        let activeSelectableIDs = Set((grouped.running + grouped.paused).map(\.id))
        let allVisibleIDs = activeSelectableIDs.isEmpty
            ? Set(grouped.inactive.map(\.id))
            : activeSelectableIDs

        return Section {
            if vehicle.components.isEmpty {
                Text(L10n.string("service.add.components.empty", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, OverstintSpacing.xs)
            } else {
                HStack(spacing: OverstintSpacing.sm) {
                    if !selectedComponentIDs.isEmpty {
                        OverstintPillBadge(
                            verbatim: L10n.format(
                                "service.add.components.selected_count",
                                language: activeLanguage,
                                Int64(selectedComponentIDs.count)
                            ),
                            systemImage: "checkmark.circle.fill",
                            tint: .accentColor
                        )
                    }

                    Spacer()

                    Button(L10n.string("service.add.components.select_all", language: activeLanguage)) {
                        deselectedCheckedCount = 0
                        selectedComponentIDs.formUnion(allVisibleIDs)
                        syncSuggestedTitleIfNeeded(for: vehicle)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    .disabled(allVisibleIDs.isEmpty || allVisibleIDs.isSubset(of: selectedComponentIDs))

                    Button(L10n.string("service.add.components.clear", language: activeLanguage)) {
                        deselectedCheckedCount = 0
                        selectedComponentIDs.removeAll()
                        replacedComponentIDs.removeAll()
                        syncSuggestedTitleIfNeeded(for: vehicle)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .disabled(selectedComponentIDs.isEmpty)
                }

                ForEach(grouped.running) { item in
                    componentSelectionRow(item, vehicle: vehicle, isInactive: false)
                }

                ForEach(grouped.paused) { item in
                    componentSelectionRow(item, vehicle: vehicle, isInactive: false)
                }

                if !grouped.inactive.isEmpty {
                    DisclosureGroup(isExpanded: $isShowingInactiveComponents) {
                        ForEach(grouped.inactive) { item in
                            componentSelectionRow(item, vehicle: vehicle, isInactive: true)
                        }
                    } label: {
                        Text(
                            L10n.format(
                                "service.add.components.inactive_disclosure",
                                language: activeLanguage,
                                Int64(grouped.inactive.count)
                            )
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                }
            }

            ForEach(pendingNewComponents) { component in
                pendingComponentRow(component, vehicle: vehicle)
            }

            Button {
                isShowingNewComponentForm = true
            } label: {
                Label(
                    L10n.string("service.add.components.add_new", language: activeLanguage),
                    systemImage: "plus.circle.fill"
                )
            }
        } header: {
            Text(L10n.string(
                ServiceLogEngine.suggestsComponents(category)
                    ? "service.add.section.components_reset"
                    : "service.add.section.components_touched",
                language: activeLanguage
            ))
        } footer: {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                if deselectedCheckedCount > 0 {
                    Text(L10n.string("service.add.components.checked_deselected_note", language: activeLanguage))
                        .foregroundStyle(.orange)
                }
                Text(L10n.string(
                    ServiceLogEngine.suggestsComponents(category)
                        ? "service.add.components.reset_footer"
                        : "service.add.components.touched_footer",
                    language: activeLanguage
                ))
            }
        }
    }

    /// Replaced / Checked choice shown under a selected component on repair and warranty entries.
    @ViewBuilder
    private func replacedOrCheckedPicker(for componentID: UUID) -> some View {
        if ServiceLogEngine.offersCheckOnly(category), selectedComponentIDs.contains(componentID) {
            Picker(
                "",
                selection: Binding<Bool>(
                    get: { replacedComponentIDs.contains(componentID) },
                    set: { isReplaced in
                        deselectedCheckedCount = 0
                        if isReplaced {
                            replacedComponentIDs.insert(componentID)
                        } else {
                            replacedComponentIDs.remove(componentID)
                        }
                    }
                )
            ) {
                Text(L10n.string("service.add.components.checked", language: activeLanguage)).tag(false)
                Text(L10n.string("service.add.components.replaced", language: activeLanguage)).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func pendingComponentRow(_ component: MaintenanceComponent, vehicle: Vehicle) -> some View {
        let isSelected = selectedComponentIDs.contains(component.id)

        let rowContent = HStack(spacing: OverstintSpacing.sm) {
            Button {
                deselectedCheckedCount = 0
                if isSelected {
                    selectedComponentIDs.remove(component.id)
                    replacedComponentIDs.remove(component.id)
                } else {
                    selectedComponentIDs.insert(component.id)
                }
                syncSuggestedTitleIfNeeded(for: vehicle)
            } label: {
                HStack(spacing: OverstintSpacing.sm) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(component.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)

                        Text(L10n.string("service.add.components.new_pending", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: OverstintSpacing.xs)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                pendingNewComponents.removeAll { $0.id == component.id }
                selectedComponentIDs.remove(component.id)
                replacedComponentIDs.remove(component.id)
                syncSuggestedTitleIfNeeded(for: vehicle)
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L10n.string("service.add.components.remove_new", language: activeLanguage))
        }

        return VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            rowContent
            replacedOrCheckedPicker(for: component.id)
        }
    }

    private func componentSelectionRow(
        _ item: EvaluatedResetComponent,
        vehicle: Vehicle,
        isInactive: Bool
    ) -> some View {
        let isSelected = selectedComponentIDs.contains(item.id)
        let summaryText = item.evaluation.dominantTriggerSummary(language: activeLanguage)
            ?? (item.evaluation.status == .paused
                ? L10n.string("wear.row.tracking_paused", language: activeLanguage)
                : L10n.string("wear.row.no_interval", language: activeLanguage))

        let selectionButton = Button {
            deselectedCheckedCount = 0
            if isSelected {
                selectedComponentIDs.remove(item.id)
                replacedComponentIDs.remove(item.id)
            } else {
                selectedComponentIDs.insert(item.id)
            }
            syncSuggestedTitleIfNeeded(for: vehicle)
        } label: {
            HStack(spacing: OverstintSpacing.sm) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
                    .accessibilityHidden(true)

                Image(systemName: item.component.category.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(item.evaluation.status.color)
                    .frame(width: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.component.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isInactive ? .secondary : .primary)
                        .lineLimit(2)

                    Text(summaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: OverstintSpacing.xs)

                StatusBadge(status: item.evaluation.status, prefixLabel: item.component.name)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        return VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            selectionButton
            replacedOrCheckedPicker(for: item.id)
        }
    }

    private var unexpectedRepairSection: some View {
        Section(L10n.string("service.add.section.repair_details", language: activeLanguage)) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("service.add.field.symptom", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField(
                    L10n.string("service.add.field.symptom_placeholder", language: activeLanguage),
                    text: $symptomDescription,
                    axis: .vertical
                )
                .lineLimit(3...6)
            }
            .padding(.vertical, 2)

            Toggle(
                L10n.string("service.add.field.track_downtime", language: activeLanguage),
                isOn: $trackDowntimeDays
            )

            if trackDowntimeDays {
                Stepper(value: $downtimeDays, in: 0...Self.maxDowntimeDays) {
                    HStack {
                        Text(L10n.string("service.add.field.downtime_days", language: activeLanguage))
                        Spacer()
                        Text(
                            L10n.format(
                                "service.downtime_days_format",
                                language: activeLanguage,
                                Int64(downtimeDays)
                            )
                        )
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    }
                }
            }
        }
    }

    private var warrantyClaimSection: some View {
        Section(L10n.string("service.add.section.warranty_details", language: activeLanguage)) {
            Picker(
                L10n.string("service.add.field.warranty_type", language: activeLanguage),
                selection: $warrantyType
            ) {
                Text(L10n.string("common.none", language: activeLanguage))
                    .tag(WarrantyClaimType?.none)
                ForEach(WarrantyClaimType.allCases, id: \.self) { type in
                    Text(L10n.string(type.localizationKey, language: activeLanguage))
                        .tag(Optional(type))
                }
            }

            LabeledContent(L10n.string("service.add.field.claim_number", language: activeLanguage)) {
                TextField(
                    L10n.string("service.add.field.claim_number_placeholder", language: activeLanguage),
                    text: $claimNumber
                )
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.characters)
            }

            currencyDecimalRow(
                labelKey: "service.add.field.covered_value",
                text: $coveredValueEstimateText
            )
        }
    }

    // MARK: - Section 4: Cost Breakdown

    private var costBreakdownSection: some View {
        Section {
            currencyDecimalRow(
                labelKey: "service.add.field.parts_cost",
                text: $partsCostText
            )

            currencyDecimalRow(
                labelKey: "service.add.field.labor_cost",
                text: $laborCostText
            )

            Toggle(
                L10n.string("service.add.field.manual_total_toggle", language: activeLanguage),
                isOn: $useManualTotalOverride
            )

            if useManualTotalOverride {
                currencyDecimalRow(
                    labelKey: "service.add.field.manual_total_cost",
                    text: $totalCostOverrideText
                )
            } else {
                LabeledContent(L10n.string("service.add.field.calculated_total", language: activeLanguage)) {
                    Text(
                        OverstintFormatters.currency(
                            resolvedCalculatedTotalCost,
                            currencyCode: effectiveCurrencyCode,
                            locale: locale
                        )
                    )
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.primary)
                }
            }

            if !areCostInputsValid {
                Text(L10n.string("service.add.cost_invalid_hint", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        } header: {
            Text(L10n.string("service.add.section.costs", language: activeLanguage))
        } footer: {
            if category == .warranty {
                Text(L10n.string("service.add.costs.warranty_footer", language: activeLanguage))
            }
        }
    }

    private func currencyDecimalRow(
        labelKey: String,
        text: Binding<String>
    ) -> some View {
        HStack(spacing: OverstintSpacing.sm) {
            Text(L10n.string(labelKey, language: activeLanguage))
            Spacer()
            TextField(
                L10n.string("service.add.field.amount_placeholder", language: activeLanguage),
                text: text
            )
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()

            Text(effectiveCurrencyCode)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Section 5: Notes & Photo Attachments

    private var notesAndAttachmentsSection: some View {
        let pickPhotosTitle = L10n.string("service.add.attachments.pick_photos", language: activeLanguage)

        return Section {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("service.add.field.notes", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField(
                    L10n.string("service.add.field.notes_placeholder", language: activeLanguage),
                    text: $notes,
                    axis: .vertical
                )
                .lineLimit(3...6)
            }
            .padding(.vertical, 2)

            HStack {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: max(1, remainingAttachmentSlots),
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label(
                        pickPhotosTitle,
                        systemImage: "photo.on.rectangle.angled"
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .disabled(remainingAttachmentSlots == 0 || isSaving || isCanceling)

                Spacer()

                if isImportingPhotos {
                    ProgressView()
                        .controlSize(.small)
                }

                Text(
                    L10n.format(
                        "service.add.attachments.count_format",
                        language: activeLanguage,
                        Int64(attachmentPaths.count),
                        Int64(Self.maxAttachmentCount)
                    )
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            if !attachmentPaths.isEmpty {
                let columns = [
                    GridItem(.adaptive(minimum: 84, maximum: 112), spacing: OverstintSpacing.sm)
                ]
                LazyVGrid(columns: columns, spacing: OverstintSpacing.sm) {
                    ForEach(attachmentPaths, id: \.self) { path in
                        attachmentThumbnail(path: path)
                    }
                }
                .padding(.vertical, OverstintSpacing.xs)
            }
        } header: {
            Text(L10n.string("service.add.section.notes_attachments", language: activeLanguage))
        } footer: {
            Text(L10n.string("service.add.attachments.footer", language: activeLanguage))
        }
    }

    private func attachmentThumbnail(path: String) -> some View {
        ZStack(alignment: .topTrailing) {
            AsyncLocalImageView(
                relativePath: path,
                maxPixelSize: 512,
                contentMode: .fill
            ) {
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    .overlay {
                        ProgressView()
                            .controlSize(.small)
                    }
            }
            .frame(height: 88)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            Button {
                removeAttachment(path: path)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.black.opacity(0.75))
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel(
                L10n.string("service.add.attachments.remove_accessibility", language: activeLanguage)
            )
        }
    }

    // MARK: - Helpers & Lifecycle

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        guard let initialVehicle = resolveInitialVehicle() else {
            return
        }

        selectedVehicleID = initialVehicle.id
        counterAtServiceText = formatPlainNumber(initialVehicle.currentCounter, maxFractionDigits: 1)

        let validComponentIDs = Set(initialVehicle.components.map(\.id))
        selectedComponentIDs = Set(preselectedComponentIDs).intersection(validComponentIDs)
        syncSuggestedTitleIfNeeded(for: initialVehicle)
    }

    private func resolveInitialVehicle() -> Vehicle? {
        if let preselectedVehicleID,
           let matched = vehicles.first(where: { $0.id == preselectedVehicleID }) {
            return matched
        }
        return vehicles.first
    }

    private func handleVehiclesChanged(_ currentVehicles: [Vehicle]) {
        guard !currentVehicles.isEmpty else {
            selectedVehicleID = nil
            selectedComponentIDs.removeAll()
            return
        }

        if let currentID = selectedVehicleID,
           let matched = currentVehicles.first(where: { $0.id == currentID }) {
            let validIDs = Set(matched.components.map(\.id)).union(pendingNewComponents.map(\.id))
            selectedComponentIDs = selectedComponentIDs.intersection(validIDs)
        } else if let fallback = resolveInitialVehicle() {
            selectedVehicleID = fallback.id
            pendingNewComponents.removeAll()
            counterAtServiceText = formatPlainNumber(fallback.currentCounter, maxFractionDigits: 1)
            let validIDs = Set(fallback.components.map(\.id))
            selectedComponentIDs = selectedComponentIDs.intersection(validIDs)
            syncSuggestedTitleIfNeeded(for: fallback)
        }
    }

    private func handleCategoryChange(from oldCategory: ServiceCategory, to newCategory: ServiceCategory) {
        guard let vehicle = selectedVehicle else { return }
        let result = ServiceComponentSelection.afterCategoryChange(
            from: oldCategory,
            to: newCategory,
            selected: selectedComponentIDs,
            replaced: replacedComponentIDs,
            pendingIDs: Set(pendingNewComponents.map(\.id))
        )
        selectedComponentIDs = result.selected
        replacedComponentIDs = result.replaced
        deselectedCheckedCount = result.deselectedChecked.count
        if ServiceLogEngine.suggestsComponents(oldCategory) && !ServiceLogEngine.suggestsComponents(newCategory) {
            if !hasManuallyEditedTitle {
                title = ""
            }
        } else if ServiceLogEngine.suggestsComponents(newCategory) && !hasManuallyEditedTitle {
            syncSuggestedTitleIfNeeded(for: vehicle)
        }
    }

    private func categorizedComponents(for vehicle: Vehicle) -> (
        running: [EvaluatedResetComponent],
        paused: [EvaluatedResetComponent],
        inactive: [EvaluatedResetComponent]
    ) {
        var running: [EvaluatedResetComponent] = []
        var paused: [EvaluatedResetComponent] = []
        var inactive: [EvaluatedResetComponent] = []

        for component in vehicle.components {
            let evaluation = WearEngine.evaluate(
                component: component,
                currentCounter: vehicle.currentCounter,
                usageUnit: vehicle.usageUnit,
                calendar: calendar
            )
            let item = EvaluatedResetComponent(component: component, evaluation: evaluation)
            if !component.isActive {
                inactive.append(item)
            } else if component.isPaused {
                paused.append(item)
            } else {
                running.append(item)
            }
        }

        running.sort { lhs, rhs in
            if abs(lhs.evaluation.criticalIndex - rhs.evaluation.criticalIndex) > 1e-6 {
                return lhs.evaluation.criticalIndex > rhs.evaluation.criticalIndex
            }
            return lhs.component.name.localizedCaseInsensitiveCompare(rhs.component.name) == .orderedAscending
        }
        paused.sort {
            $0.component.name.localizedCaseInsensitiveCompare($1.component.name) == .orderedAscending
        }
        inactive.sort {
            $0.component.name.localizedCaseInsensitiveCompare($1.component.name) == .orderedAscending
        }

        return (running, paused, inactive)
    }

    private func syncSuggestedTitleIfNeeded(for vehicle: Vehicle) {
        guard ServiceLogEngine.suggestsComponents(category), !hasManuallyEditedTitle else { return }
        let grouped = categorizedComponents(for: vehicle)
        let ordered = grouped.running + grouped.paused + grouped.inactive
        let selectedNames = ordered
            .filter { selectedComponentIDs.contains($0.id) }
            .map { $0.component.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let pendingNames = pendingNewComponents
            .filter { selectedComponentIDs.contains($0.id) }
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        title = (selectedNames + pendingNames).joined(separator: ", ")
    }

    private func warrantyCoverageSummary(
        _ coverage: ActiveWarrantyCoverage,
        unit: UsageUnit
    ) -> String {
        let expiryText = coverage.expiryDate.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        )
        var parts = [
            L10n.format("service.add.warranty_banner.expires_format", language: activeLanguage, expiryText)
        ]
        if let daysRemaining = coverage.daysRemaining {
            parts.append(
                L10n.format(
                    "vehicle.deadlines.warranty.remaining_days",
                    language: activeLanguage,
                    Int64(daysRemaining)
                )
            )
        }
        if coverage.counterLimit != nil, let usageRemaining = coverage.usageRemaining {
            let formattedUsage = OverstintFormatters.counter(
                usageRemaining,
                unit: unit,
                language: activeLanguage
            )
            parts.append(
                L10n.format(
                    "vehicle.deadlines.warranty.remaining_usage",
                    language: activeLanguage,
                    formattedUsage
                )
            )
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Photo Import & Orphan Cleanup

    private func startPhotoImport(_ items: [PhotosPickerItem]) {
        let previousTask = photoImportTask
        photoImportTask = Task {
            if let previousTask {
                await previousTask.value
            }
            await importPhotos(items)
        }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !isCanceling else { return }
        isImportingPhotos = true
        defer { isImportingPhotos = false }

        var hadFailure = false

        for item in items {
            if Task.isCancelled || isCanceling || remainingAttachmentSlots == 0 {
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
                    subdirectory: "service-logs",
                    maxPixelSize: 1024
                )

                if Task.isCancelled || isCanceling || remainingAttachmentSlots == 0 {
                    try? await LocalMediaStore.shared.delete(relativePath: savedPath)
                    break
                }

                sessionCreatedAttachmentPaths.insert(savedPath)
                attachmentPaths.append(savedPath)
            } catch {
                hadFailure = true
            }
        }

        if hadFailure && !isCanceling {
            photoErrorMessage = L10n.string("service.add.error.photo_import_message", language: activeLanguage)
            isShowingPhotoError = true
        }
    }

    private func removeAttachment(path: String) {
        attachmentPaths.removeAll { $0 == path }
        if sessionCreatedAttachmentPaths.remove(path) != nil {
            Task.detached(priority: .utility) {
                try? await LocalMediaStore.shared.delete(relativePath: path)
            }
        }
    }

    private func cancelForm() async {
        isCanceling = true
        photoImportTask?.cancel()
        if let photoImportTask {
            await photoImportTask.value
        }

        let pathsToDelete = Array(sessionCreatedAttachmentPaths)
        sessionCreatedAttachmentPaths.removeAll()
        attachmentPaths.removeAll()

        for path in pathsToDelete {
            try? await LocalMediaStore.shared.delete(relativePath: path)
        }

        dismiss()
    }

    // MARK: - Save Execution

    private func saveServiceLog() {
        guard canSave,
              let vehicle = selectedVehicle,
              let counterValue = parsedCounterAtService,
              let partsValue = parsedPartsCost,
              let laborValue = parsedLaborCost else {
            return
        }

        let overrideValue: Double? = useManualTotalOverride ? parsedTotalCostOverride : nil
        let coveredEstimate: Double? = {
            guard category == .warranty else { return nil }
            let trimmed = coveredValueEstimateText.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : parsedCoveredValueEstimate
        }()

        if ServiceLogEngine.resetsComponents(category) {
            ServiceLogNewComponents.attachCopies(of: pendingNewComponents, to: vehicle, in: modelContext)
        }

        let orderedSelected: [UUID] = if ServiceLogEngine.resetsComponents(category) {
            vehicle.components
                .map(\.id)
                .filter { selectedComponentIDs.contains($0) }
        } else {
            []
        }
        let orderedResetIDs: [UUID]
        let orderedCheckedIDs: [UUID]
        if ServiceLogEngine.offersCheckOnly(category) {
            orderedResetIDs = orderedSelected.filter { replacedComponentIDs.contains($0) }
            orderedCheckedIDs = orderedSelected.filter { !replacedComponentIDs.contains($0) }
        } else {
            orderedResetIDs = orderedSelected
            orderedCheckedIDs = []
        }

        isSaving = true

        let draft = ServiceLogDraft(
            category: category,
            title: trimmedTitle,
            date: date,
            counterAtService: counterValue,
            performedBy: performedBy,
            workshopName: sanitizedOptional(workshopName),
            partsCost: partsValue,
            laborCost: laborValue,
            totalCostOverride: overrideValue,
            resetComponentIDs: orderedResetIDs,
            checkedComponentIDs: orderedCheckedIDs,
            symptomDescription: category == .unexpectedRepair ? sanitizedOptional(symptomDescription) : nil,
            downtimeDays: (category == .unexpectedRepair && trackDowntimeDays) ? downtimeDays : nil,
            warrantyType: category == .warranty ? warrantyType : nil,
            claimNumber: category == .warranty ? sanitizedOptional(claimNumber) : nil,
            coveredValueEstimate: coveredEstimate,
            notes: sanitizedOptional(notes),
            attachmentPaths: attachmentPaths
        )

        let result = ServiceLogEngine.createServiceLog(
            draft: draft,
            for: vehicle,
            in: modelContext,
            language: activeLanguage
        )

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            isSaving = false
            saveErrorMessage = L10n.string("service.add.error.save_message", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: preferences,
            language: activeLanguage
        )

        // Remove any session-created files no longer referenced (safety cleanup)
        let savedSet = Set(attachmentPaths)
        let orphanPaths = sessionCreatedAttachmentPaths.subtracting(savedSet)
        if !orphanPaths.isEmpty {
            let pathsToDelete = Array(orphanPaths)
            Task.detached(priority: .utility) {
                for path in pathsToDelete {
                    try? await LocalMediaStore.shared.delete(relativePath: path)
                }
            }
        }
        sessionCreatedAttachmentPaths.removeAll()

        didSaveTrigger.toggle()
        onSaved?(vehicle, result.serviceLog)
        dismiss()
    }

    // MARK: - Formatting & Parsing Helpers

    private func parseNonNegativeDecimal(_ raw: String) -> Double? {
        guard let parsed = DashboardEngine.parseCounterInput(raw, locale: locale),
              parsed.isFinite,
              parsed >= 0 else {
            return nil
        }
        return parsed
    }

    private func parseOptionalCost(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return 0.0
        }
        return parseNonNegativeDecimal(trimmed)
    }

    private func formatPlainNumber(_ value: Double, maxFractionDigits: Int) -> String {
        max(0, value).formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(0...maxFractionDigits))
                .locale(locale)
        )
    }

    private func sanitizedOptional(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
