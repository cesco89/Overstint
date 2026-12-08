import PDFKit
import SwiftData
import SwiftUI
import UIKit

/// Comprehensive single-vehicle management screen with icon segments for Wear, Logbook,
/// Deadlines & Specs, and conditional Track & Setup tabs; the selected section name is shown below them.
struct VehicleDetailView: View {
    enum VehicleDetailTab: String, CaseIterable, Hashable, Identifiable {
        case wear
        case logbook
        case deadlinesAndSpecs
        case trackAndSetup

        var id: Self { self }

        var localizationKey: String {
            switch self {
            case .wear: "vehicle.tab.wear"
            case .logbook: "vehicle.tab.logbook"
            case .deadlinesAndSpecs: "vehicle.tab.deadlines_specs"
            case .trackAndSetup: "vehicle.tab.track_setup"
            }
        }

        /// Monochrome SF Symbol of the segment (Phase 4, Q1). The tab name stays the VoiceOver label.
        var systemImage: String {
            switch self {
            case .wear: "wrench.adjustable"
            case .logbook: "book.closed"
            case .deadlinesAndSpecs: "calendar.badge.clock"
            case .trackAndSetup: "flag.checkered"
            }
        }
    }

    private enum CopiedSpecField: Equatable {
        case licensePlate
        case vin
        case registrationDate
    }

    private struct EvaluatedComponentItem: Identifiable {
        let component: MaintenanceComponent
        let evaluation: WearEvaluation
        let projection: ProjectionResult

        var id: UUID { component.id }
    }

    private struct ExportedPDFSheetItem: Identifiable, Sendable {
        let id = UUID()
        let url: URL
        let vehicleName: String
    }

    @Bindable var vehicle: Vehicle

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppPreferences.self) private var preferences: AppPreferences?
    @Environment(AppRouter.self) private var router

    @State private var selectedTab: VehicleDetailTab
    @State private var logbookFilter: ServiceLogFilter = .all
    @State private var isShowingAddComponent = false
    @State private var isShowingAddDeadline = false
    @State private var deadlineBeingEdited: DocumentDeadline? = nil
    @State private var isShowingDocumentsWallet = false
    @State private var componentPendingDeletion: MaintenanceComponent? = nil
    @State private var componentForWearEdit: MaintenanceComponent? = nil
    @State private var isShowingVisualEditor = false
    @State private var policyForSuspensionSheet: DocumentDeadline?
    @State private var deadlineBeingCompleted: DocumentDeadline?
    @State private var registrationReviewPending = false
    @State private var isShowingRegistrationReview = false
    @State private var isShowingPausedComponents = false
    @State private var isShowingInactiveComponents = false
    @State private var isShowingDeleteVehicleConfirm = false
    @State private var copiedSpecField: CopiedSpecField?
    @State private var copyToken: Int = 0
    @State private var storageHapticToken: Int = 0
    @State private var tireSetHapticToken: Int = 0
    @State private var deleteHapticToken: Int = 0
    @State private var copyHapticToken: Int = 0
    @State private var isShowingSaveError = false
    @State private var saveErrorMessage = ""
    @State private var isExportingPDF = false
    @State private var exportedPDFItem: ExportedPDFSheetItem?
    @State private var lastExportedPDFURL: URL?
    @State private var pdfExportTask: Task<Void, Never>?
    @State private var pdfCleanupTask: Task<Void, Never>?
    @State private var isShowingPDFExportError = false
    @State private var pdfExportErrorMessage = ""

    /// Creates the vehicle detail view, optionally preselecting an initial segmented tab.
    init(vehicle: Vehicle, initialTab: VehicleDetailTab = .wear) {
        self._vehicle = Bindable(wrappedValue: vehicle)
        self._selectedTab = State(
            initialValue: (vehicle.trackUsageMode == .roadOnly && initialTab == .trackAndSetup)
                ? .wear
                : initialTab
        )
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var effectiveCurrencyCode: String {
        (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
    }

    private var availableTabs: [VehicleDetailTab] {
        vehicle.trackUsageMode == .roadOnly
            ? [.wear, .logbook, .deadlinesAndSpecs]
            : VehicleDetailTab.allCases
    }

    private var wearSummary: VehicleWearSummary {
        VehicleWearSummary.evaluate(for: vehicle, calendar: calendar)
    }

    private var resolvedNavigationTitle: String {
        let trimmed = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return L10n.string(vehicle.type.localizationKey, language: activeLanguage)
    }

    private var availableYears: [Int] {
        let maxYear = calendar.component(.year, from: .now) + 1
        return Array((1950...maxYear).reversed())
    }

    private var seasonalTireSets: [MaintenanceComponent] {
        vehicle.components.filter {
            $0.isActive && ($0.category == .tireSetSummer || $0.category == .tireSetWinter)
        }
    }

    private var usageModeBinding: Binding<TrackUsageMode> {
        Binding(
            get: { vehicle.trackUsageMode },
            set: { newMode in
                guard vehicle.trackUsageMode != newMode else { return }
                VehicleUsageModeHelper.updateUsageMode(
                    vehicle: vehicle,
                    to: newMode,
                    language: activeLanguage
                )
                saveChanges()
            }
        )
    }

    private var hasRegistrationDateBinding: Binding<Bool> {
        Binding(
            get: { vehicle.registrationDate != nil },
            set: { enabled in
                if enabled {
                    if vehicle.registrationDate == nil {
                        vehicle.registrationDate = .now
                    }
                } else {
                    vehicle.registrationDate = nil
                }
            }
        )
    }

    private var registrationDateBinding: Binding<Date> {
        Binding(
            get: { vehicle.registrationDate ?? .now },
            set: { vehicle.registrationDate = $0 }
        )
    }

    private var hasPurchaseDateBinding: Binding<Bool> {
        Binding(
            get: { vehicle.purchaseDate != nil },
            set: { enabled in
                if enabled {
                    VehiclePurchaseDateRule.set(vehicle.purchaseDate ?? .now, on: vehicle)
                } else {
                    VehiclePurchaseDateRule.set(nil, on: vehicle)
                }
            }
        )
    }

    private var purchaseDateBinding: Binding<Date> {
        Binding(
            get: { vehicle.purchaseDate ?? .now },
            set: { VehiclePurchaseDateRule.set($0, on: vehicle) }
        )
    }

    private func optionalTextBinding(_ source: Binding<String?>, uppercase: Bool = false) -> Binding<String> {
        Binding(
            get: { source.wrappedValue ?? "" },
            set: { newValue in
                let normalized = uppercase ? newValue.uppercased() : newValue
                source.wrappedValue = normalized.isEmpty ? nil : normalized
            }
        )
    }

    var body: some View {
        let summary = wearSummary

        ScrollView {
            VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                VehicleHeroCard(
                    vehicle: vehicle,
                    worstStatus: summary.worstStatus,
                    isCompact: true
                )

                Picker(
                    L10n.string("vehicle.tabs.picker_label", language: activeLanguage),
                    selection: $selectedTab
                ) {
                    ForEach(availableTabs) { tab in
                        Image(systemName: tab.systemImage)
                            .accessibilityLabel(Text(L10n.string(tab.localizationKey, language: activeLanguage)))
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                Text(L10n.string(selectedTab.localizationKey, language: activeLanguage))
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                switch selectedTab {
                case .wear:
                    wearTabContent
                case .logbook:
                    logbookTabContent
                case .deadlinesAndSpecs:
                    deadlinesAndSpecsTabContent
                case .trackAndSetup:
                    if vehicle.trackUsageMode != .roadOnly {
                        trackAndSetupTabContent
                    }
                }
            }
            .padding(.horizontal, OverstintSpacing.lg)
            .padding(.top, OverstintSpacing.sm)
            .padding(.bottom, OverstintSpacing.xxl)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(resolvedNavigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: vehicle.trackUsageMode) { _, newMode in
            if newMode == .roadOnly && selectedTab == .trackAndSetup {
                selectedTab = .wear
            }
        }
        .onChange(of: vehicle.registrationDate) { oldValue, newValue in
            guard BureaucracyEngine.shouldGenerateRoadDeadlines(for: vehicle.trackUsageMode),
                  let newValue else {
                registrationReviewPending = false
                return
            }
            if let oldValue, calendar.isDate(oldValue, inSameDayAs: newValue) {
                return
            }
            registrationReviewPending = true
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: storageHapticToken)
        .sensoryFeedback(.success, trigger: tireSetHapticToken)
        .sensoryFeedback(.warning, trigger: deleteHapticToken)
        .sensoryFeedback(.selection, trigger: copyHapticToken)
        .task(id: copyToken) {
            guard copyToken > 0 else { return }
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            copiedSpecField = nil
        }
        .onDisappear {
            pdfExportTask?.cancel()
            pdfExportTask = nil
            if modelContext.hasChanges {
                try? modelContext.save()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingDocumentsWallet = true
                } label: {
                    Image(systemName: "doc.text.fill")
                }
                .accessibilityLabel(L10n.string("documents.wallet.nav_title", language: activeLanguage))
            }
        }
        .sheet(isPresented: $isShowingDocumentsWallet) {
            QuickDocumentsWalletSheet(vehicle: vehicle)
        }
        .sheet(isPresented: $isShowingAddComponent) {
            AddComponentSheet(vehicle: vehicle)
        }
        .sheet(isPresented: $isShowingAddDeadline) {
            AddDeadlineSheet(vehicle: vehicle)
        }
        .sheet(item: $deadlineBeingEdited) { deadline in
            AddDeadlineSheet(vehicle: vehicle, editingDeadline: deadline)
        }
        .sheet(item: $componentForWearEdit) { component in
            ComponentWearEditSheet(vehicle: vehicle, component: component)
        }
        .sheet(isPresented: $isShowingVisualEditor) {
            VehicleVisualSheet(vehicle: vehicle, worstStatus: summary.worstStatus)
        }
        .sheet(item: $policyForSuspensionSheet) { deadline in
            PolicySuspensionSheet(deadline: deadline)
        }
        .sheet(item: $deadlineBeingCompleted) { deadline in
            MarkDeadlineDoneSheet(deadline: deadline)
        }
        .sheet(isPresented: $isShowingRegistrationReview) {
            RegistrationDeadlinesReviewSheet(vehicle: vehicle)
        }
        .sheet(item: $exportedPDFItem, onDismiss: cleanupTempPDF) { item in
            PDFLogbookPreviewSheet(
                url: item.url,
                vehicleName: item.vehicleName
            )
        }
        .alert(
            L10n.string("garage.delete.confirm_title", language: activeLanguage),
            isPresented: $isShowingDeleteVehicleConfirm
        ) {
            Button(
                L10n.string("garage.delete.confirm_button", language: activeLanguage),
                role: .destructive
            ) {
                deleteCurrentVehicle()
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(
                L10n.format(
                    "garage.delete.confirm_message",
                    language: activeLanguage,
                    resolvedNavigationTitle
                )
            )
        }
        .alert(
            L10n.string("vehicle.save_error.title", language: activeLanguage),
            isPresented: $isShowingSaveError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
        .alert(
            L10n.string("vehicle.logbook.export_error_title", language: activeLanguage),
            isPresented: $isShowingPDFExportError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(pdfExportErrorMessage)
        }
        .alert(
            L10n.string("vehicle.component.delete_confirm_title", language: activeLanguage),
            isPresented: Binding(
                get: { componentPendingDeletion != nil },
                set: { if !$0 { componentPendingDeletion = nil } }
            ),
            presenting: componentPendingDeletion
        ) { component in
            Button(
                L10n.string("common.delete", language: activeLanguage),
                role: .destructive
            ) {
                deleteComponent(component)
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {
                componentPendingDeletion = nil
            }
        } message: { component in
            Text(
                L10n.format(
                    "vehicle.component.delete_confirm_message",
                    language: activeLanguage,
                    component.name
                )
            )
        }
    }

    // MARK: - Tab 1: Wear

    @ViewBuilder
    private var wearTabContent: some View {
        if vehicle.isInSeasonalStorage {
            seasonalStorageBanner
        }

        if seasonalTireSets.contains(where: { $0.category == .tireSetSummer })
            && seasonalTireSets.contains(where: { $0.category == .tireSetWinter }) {
            seasonalTireSetCard(sets: seasonalTireSets)
        }

        componentsListCard

        if !vehicle.isInSeasonalStorage {
            seasonalStorageRow
        }
    }

    /// Top of the Wear tab while the vehicle is in storage: since when, how long, what is paused, how to resume.
    private var seasonalStorageBanner: some View {
        let startDate = vehicle.seasonalStorageStartedAt
            ?? vehicle.seasonalStorageIntervals.last(where: { $0.endDate == nil })?.startDate
        let durationDays = SeasonalStorageHelper.activeStorageDurationDays(for: vehicle, calendar: calendar)

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("vehicle.storage.banner_title", language: activeLanguage),
                systemImage: "snowflake"
            )
            .font(.headline)
            .foregroundStyle(.cyan)

            if let startDate {
                Text(
                    L10n.format(
                        "vehicle.storage.since_format",
                        language: activeLanguage,
                        OverstintFormatters.date(startDate, locale: locale)
                    )
                )
                .font(.subheadline.weight(.semibold))
            }

            if let durationDays {
                Text(
                    L10n.format(
                        "vehicle.storage.duration_format",
                        language: activeLanguage,
                        Int64(durationDays)
                    )
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Text(L10n.string("vehicle.storage.paused_description", language: activeLanguage))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                toggleSeasonalStorage()
            } label: {
                Label(
                    L10n.string("vehicle.storage.exit_action", language: activeLanguage),
                    systemImage: "play.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .accessibilityHint(
                L10n.string("accessibility.hint.toggle_seasonal_storage", language: activeLanguage)
            )
        }
        .padding(OverstintSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overstintSurfaceCard()
    }

    /// Bottom of the Wear tab when the vehicle is in use: one line of explanation and a secondary button. No status badge.
    private var seasonalStorageRow: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Label(
                L10n.string("vehicle.storage.title", language: activeLanguage),
                systemImage: "snowflake"
            )
            .font(.subheadline.weight(.semibold))

            Text(L10n.string("vehicle.storage.active_description", language: activeLanguage))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                toggleSeasonalStorage()
            } label: {
                Label(
                    L10n.string("vehicle.storage.enter_action", language: activeLanguage),
                    systemImage: "snowflake"
                )
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(.cyan)
            .accessibilityHint(
                L10n.string("accessibility.hint.toggle_seasonal_storage", language: activeLanguage)
            )
        }
        .padding(OverstintSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overstintSurfaceCard()
    }

    private func toggleSeasonalStorage() {
        SeasonalStorageHelper.toggleStorage(vehicle: vehicle)
        if saveChanges() {
            storageHapticToken += 1
        }
    }

    private func seasonalTireSetCard(sets: [MaintenanceComponent]) -> some View {
        let summerSet = sets.first { $0.category == .tireSetSummer }
        let winterSet = sets.first { $0.category == .tireSetWinter }

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("vehicle.tire_swap.title", language: activeLanguage),
                systemImage: "arrow.triangle.2.circlepath.circle.fill"
            )
            .font(.headline)

            if let summerSet, let winterSet {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    if !summerSet.isPaused && winterSet.isPaused {
                        tireStatusRow(set: summerSet, isMounted: true)
                        tireStatusRow(set: winterSet, isMounted: false)
                    } else if !winterSet.isPaused && summerSet.isPaused {
                        tireStatusRow(set: winterSet, isMounted: true)
                        tireStatusRow(set: summerSet, isMounted: false)
                    } else if !summerSet.isPaused && !winterSet.isPaused {
                        Text(L10n.string("vehicle.tire_swap.both_active", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.string("vehicle.tire_swap.all_paused", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    swapDualTireSets(summer: summerSet, winter: winterSet)
                } label: {
                    Label(
                        L10n.string("vehicle.tire_swap.swap_action", language: activeLanguage),
                        systemImage: "arrow.left.arrow.right"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: vehicle.accentHexColor))
                .accessibilityHint(
                    L10n.string("accessibility.hint.toggle_tire_set", language: activeLanguage)
                )
            } else if let singleSet = sets.first {
                tireStatusRow(set: singleSet, isMounted: !singleSet.isPaused)

                Button {
                    toggleSingleTireSet(singleSet)
                } label: {
                    Label(
                        L10n.string(
                            singleSet.isPaused
                                ? "vehicle.tire_swap.resume_single_action"
                                : "vehicle.tire_swap.pause_single_action",
                            language: activeLanguage
                        ),
                        systemImage: singleSet.isPaused ? "play.circle.fill" : "pause.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(singleSet.isPaused ? .green : .orange)
                .accessibilityHint(
                    L10n.string("accessibility.hint.toggle_tire_set", language: activeLanguage)
                )
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func tireStatusRow(set: MaintenanceComponent, isMounted: Bool) -> some View {
        HStack(spacing: OverstintSpacing.sm) {
            Image(systemName: set.category.systemImage)
                .foregroundStyle(isMounted ? .green : .secondary)
                .accessibilityHidden(true)

            Text(
                L10n.format(
                    isMounted ? "vehicle.tire_swap.active_label" : "vehicle.tire_swap.paused_label",
                    language: activeLanguage,
                    set.name
                )
            )
            .font(.subheadline.weight(isMounted ? .semibold : .regular))
            .foregroundStyle(isMounted ? .primary : .secondary)

            Spacer(minLength: 0)
        }
    }

    private var componentsListCard: some View {
        let evaluated = evaluatedComponents()
        let activeRunning = evaluated.running
        let pausedActive = evaluated.paused
        let inactive = evaluated.inactive

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Text(L10n.string("vehicle.wear.components_section", language: activeLanguage))
                    .font(.headline)

                Spacer()

                Button {
                    isShowingAddComponent = true
                } label: {
                    Label(
                        L10n.string("vehicle.wear.add_component", language: activeLanguage),
                        systemImage: "plus.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                }
            }

            if activeRunning.isEmpty && pausedActive.isEmpty {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("vehicle.wear.empty_title", language: activeLanguage))
                        .font(.subheadline.weight(.semibold))
                    Text(L10n.string("vehicle.wear.empty_message", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
            } else {
                ForEach(Array(activeRunning.enumerated()), id: \.element.id) { index, item in
                    componentNavigationRow(item)
                    if index < activeRunning.count - 1 {
                        Divider()
                    }
                }

                if !pausedActive.isEmpty {
                    DisclosureGroup(
                        isExpanded: $isShowingPausedComponents
                    ) {
                        VStack(spacing: OverstintSpacing.sm) {
                            ForEach(Array(pausedActive.enumerated()), id: \.element.id) { index, item in
                                componentNavigationRow(item)
                                if index < pausedActive.count - 1 {
                                    Divider()
                                }
                            }
                        }
                        .padding(.top, OverstintSpacing.sm)
                    } label: {
                        Text(
                            L10n.format(
                                "vehicle.wear.paused_section",
                                language: activeLanguage,
                                Int64(pausedActive.count)
                            )
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, OverstintSpacing.xs)
                }
            }

            if !inactive.isEmpty {
                DisclosureGroup(
                    isExpanded: $isShowingInactiveComponents
                ) {
                    VStack(spacing: OverstintSpacing.sm) {
                        ForEach(Array(inactive.enumerated()), id: \.element.id) { index, item in
                            componentNavigationRow(item)
                            if index < inactive.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .padding(.top, OverstintSpacing.sm)
                } label: {
                    Text(
                        L10n.format(
                            "vehicle.wear.inactive_section",
                            language: activeLanguage,
                            Int64(inactive.count)
                        )
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .padding(.top, OverstintSpacing.xs)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func componentNavigationRow(_ item: EvaluatedComponentItem) -> some View {
        HStack(spacing: OverstintSpacing.xs) {
            NavigationLink {
                ComponentDetailView(vehicle: vehicle, component: item.component)
            } label: {
                HStack(spacing: OverstintSpacing.sm) {
                    WearGaugeRow(
                        component: item.component,
                        evaluation: item.evaluation,
                        projection: item.projection
                    )
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    componentForWearEdit = item.component
                } label: {
                    Label(
                        L10n.string("component.wear.edit_button", language: activeLanguage),
                        systemImage: "slider.horizontal.3"
                    )
                }
            }

            Menu {
                Button {
                    componentForWearEdit = item.component
                } label: {
                    Label(
                        L10n.string("component.wear.edit_button", language: activeLanguage),
                        systemImage: "slider.horizontal.3"
                    )
                }

                Button {
                    if item.component.isPaused {
                        WearEngine.resume(component: item.component, currentCounter: vehicle.currentCounter)
                    } else {
                        WearEngine.pause(component: item.component, currentCounter: vehicle.currentCounter)
                    }
                    _ = saveChanges()
                } label: {
                    Label(
                        L10n.string(
                            item.component.isPaused ? "component.action.resume" : "component.action.pause",
                            language: activeLanguage
                        ),
                        systemImage: item.component.isPaused ? "play.circle" : "pause.circle"
                    )
                }

                Button(role: .destructive) {
                    componentPendingDeletion = item.component
                } label: {
                    Label(
                        L10n.string("common.delete", language: activeLanguage),
                        systemImage: "trash"
                    )
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(
                L10n.string("vehicle.component.actions_accessibility", language: activeLanguage)
            )
        }
        .contextMenu {
            Button(role: .destructive) {
                componentPendingDeletion = item.component
            } label: {
                Label(
                    L10n.string("common.delete", language: activeLanguage),
                    systemImage: "trash"
                )
            }
        }
    }

    private func deleteComponent(_ component: MaintenanceComponent) {
        vehicle.components.removeAll { $0.id == component.id }
        modelContext.delete(component)
        componentPendingDeletion = nil
        _ = saveChanges()
    }

    // MARK: - Tab 2: Logbook

    @ViewBuilder
    private var logbookTabContent: some View {
        if vehicle.serviceLogs.isEmpty {
            ContentUnavailableView {
                Label(
                    L10n.string("vehicle.logbook.empty_title", language: activeLanguage),
                    systemImage: "wrench.and.screwdriver"
                )
            } description: {
                Text(L10n.string("vehicle.logbook.empty_subtitle", language: activeLanguage))
            } actions: {
                VStack(spacing: OverstintSpacing.sm) {
                    Button {
                        router.presentAddServiceLog(vehicleID: vehicle.id)
                    } label: {
                        Label(
                            L10n.string("vehicle.logbook.add_service", language: activeLanguage),
                            systemImage: "plus.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)

                    exportPDFButton(compact: false)
                        .buttonStyle(.bordered)
                }
            }
            .padding(OverstintSpacing.lg)
            .frame(maxWidth: .infinity)
            .overstintSurfaceCard()
        } else {
            let filteredLogs = ServiceLogEngine.filteredAndSortedLogs(
                vehicle.serviceLogs,
                filter: logbookFilter
            )

            VStack(alignment: .leading, spacing: OverstintSpacing.md) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: OverstintSpacing.sm) {
                        Text(L10n.string("vehicle.logbook.section", language: activeLanguage))
                            .font(.headline)
                            .fixedSize(horizontal: true, vertical: false)

                        Spacer(minLength: OverstintSpacing.xs)

                        exportPDFButton(compact: true)
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                        addServiceLogButton
                    }

                    VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                        Text(L10n.string("vehicle.logbook.section", language: activeLanguage))
                            .font(.headline)

                        HStack(spacing: OverstintSpacing.sm) {
                            exportPDFButton(compact: true)
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                            Spacer(minLength: OverstintSpacing.xs)

                            addServiceLogButton
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.xs) {
                        ForEach(ServiceLogFilter.allCases) { filter in
                            let isSelected = logbookFilter == filter
                            Button {
                                logbookFilter = filter
                            } label: {
                                Text(L10n.string(filter.localizationKey, language: activeLanguage))
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, OverstintSpacing.sm)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                                    )
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if filteredLogs.isEmpty {
                    VStack(spacing: OverstintSpacing.sm) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)

                        Text(L10n.string("vehicle.logbook.filtered_empty", language: activeLanguage))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OverstintSpacing.lg)
                } else {
                    ForEach(Array(filteredLogs.enumerated()), id: \.element.id) { index, log in
                        NavigationLink {
                            ServiceLogDetailView(vehicle: vehicle, serviceLog: log)
                        } label: {
                            serviceLogRow(log)
                        }
                        .buttonStyle(.plain)

                        if index < filteredLogs.count - 1 {
                            Divider()
                        }
                    }
                }
            }
            .padding(OverstintSpacing.lg)
            .overstintSurfaceCard()
        }
    }

    private var addServiceLogButton: some View {
        Button {
            router.presentAddServiceLog(vehicleID: vehicle.id)
        } label: {
            Label(
                L10n.string("vehicle.logbook.add_service", language: activeLanguage),
                systemImage: "plus.circle.fill"
            )
            .font(.subheadline.weight(.semibold))
        }
    }

    private func exportPDFButton(compact: Bool) -> some View {
        Button {
            startPDFExport()
        } label: {
            if isExportingPDF {
                HStack(spacing: OverstintSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(
                        L10n.string(
                            compact
                                ? "vehicle.logbook.exporting_pdf_compact"
                                : "vehicle.logbook.exporting_pdf",
                            language: activeLanguage
                        )
                    )
                    .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                }
            } else {
                Label(
                    L10n.string(
                        compact
                            ? "vehicle.logbook.export_pdf_compact"
                            : "vehicle.logbook.export_pdf",
                        language: activeLanguage
                    ),
                    systemImage: "doc.richtext"
                )
                .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
            }
        }
        .disabled(isExportingPDF)
        .accessibilityLabel(L10n.string("vehicle.logbook.export_pdf", language: activeLanguage))
    }

    private func serviceLogRow(_ log: ServiceLog) -> some View {
        // Replaced components only: checks (`checkedComponentIDs`) are not resets.
        let resetIDs = Set(log.resetComponentIDs)
        let resetCount = resetIDs.count
        let checkedCount = Set(log.checkedComponentIDs).subtracting(resetIDs).count
        let attachmentCount = log.attachments.count

        return HStack(alignment: .center, spacing: OverstintSpacing.sm) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                    OverstintPillBadge(
                        titleKey: log.category.localizationKey,
                        systemImage: log.category.systemImage,
                        tint: log.category.color
                    )

                    Spacer()

                    Text(
                        OverstintFormatters.currency(
                            log.totalCost,
                            currencyCode: effectiveCurrencyCode,
                            locale: locale
                        )
                    )
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.primary)
                }

                Text(log.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                let dateText = OverstintFormatters.date(log.date, locale: locale)
                let counterText = OverstintFormatters.counter(
                    log.counterAtService,
                    unit: vehicle.usageUnit,
                    language: activeLanguage
                )
                Text("\(dateText) · \(counterText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let performerLabel = L10n.string(log.performedBy.localizationKey, language: activeLanguage)
                if let workshop = log.workshopName?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !workshop.isEmpty {
                    Text("\(performerLabel) · \(workshop)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(performerLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if resetCount > 0 || checkedCount > 0 || attachmentCount > 0 {
                    HStack(spacing: OverstintSpacing.xs) {
                        if resetCount > 0 {
                            OverstintPillBadge(
                                verbatim: "\(resetCount)",
                                systemImage: "arrow.counterclockwise",
                                tint: .blue,
                                accessibilityLabel: resetCount == 1
                                    ? L10n.string("vehicle.logbook.reset_components_count_one", language: activeLanguage)
                                    : L10n.format(
                                        "vehicle.logbook.reset_components_count",
                                        language: activeLanguage,
                                        Int64(resetCount)
                                    )
                            )
                        }

                        if checkedCount > 0 {
                            OverstintPillBadge(
                                verbatim: "\(checkedCount)",
                                systemImage: "checkmark.circle",
                                tint: .secondary,
                                accessibilityLabel: checkedCount == 1
                                    ? L10n.string("vehicle.logbook.checked_components_count_one", language: activeLanguage)
                                    : L10n.format(
                                        "vehicle.logbook.checked_components_count",
                                        language: activeLanguage,
                                        Int64(checkedCount)
                                    )
                            )
                        }

                        if attachmentCount > 0 {
                            OverstintPillBadge(
                                verbatim: "\(attachmentCount)",
                                systemImage: "photo.stack",
                                tint: .secondary,
                                accessibilityLabel: L10n.format(
                                    "vehicle.logbook.attachments_count",
                                    language: activeLanguage,
                                    Int64(attachmentCount)
                                )
                            )
                        }
                    }
                    .padding(.top, 2)
                }
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, OverstintSpacing.xs)
        .contentShape(Rectangle())
    }

    // MARK: - Tab 3: Deadlines & Specs

    @ViewBuilder
    private var deadlinesAndSpecsTabContent: some View {
        deadlinesCard
        specsAndIdentityCard
        deleteVehicleCard
    }

    private var deadlinesCard: some View {
        let sortedDeadlines = vehicle.deadlines.sorted { lhs, rhs in
            let lhsDay = statusDay(for: lhs)
            let rhsDay = statusDay(for: rhs)
            if lhsDay != rhsDay {
                return lhsDay < rhsDay
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Text(L10n.string("vehicle.deadlines.section", language: activeLanguage))
                    .font(.headline)

                Spacer()

                Button {
                    isShowingAddDeadline = true
                } label: {
                    Label(
                        L10n.string("vehicle.deadlines.add_action", language: activeLanguage),
                        systemImage: "plus.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                }
            }

            if sortedDeadlines.isEmpty {
                Text(
                    L10n.string(
                        vehicle.trackUsageMode == .trackOnly
                            ? "vehicle.deadlines.empty_track_only_message"
                            : "vehicle.deadlines.empty_message",
                        language: activeLanguage
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, OverstintSpacing.xs)
            } else {
                ForEach(Array(sortedDeadlines.enumerated()), id: \.element.id) { index, deadline in
                    deadlineRow(deadline)
                        .contextMenu {
                            if deadline.kind == .assicurazione {
                                Button {
                                    policyForSuspensionSheet = deadline
                                } label: {
                                    Label(
                                        L10n.string(
                                            deadline.isSuspended
                                                ? "vehicle.deadlines.resume_policy"
                                                : "vehicle.deadlines.pause_policy",
                                            language: activeLanguage
                                        ),
                                        systemImage: deadline.isSuspended ? "play.circle" : "pause.circle"
                                    )
                                }
                            }

                            if canMarkDeadlineDone(deadline) {
                                Button {
                                    deadlineBeingCompleted = deadline
                                } label: {
                                    Label(
                                        L10n.string(markDoneLabelKey(for: deadline.kind), language: activeLanguage),
                                        systemImage: "checkmark.circle"
                                    )
                                }
                            }

                            Button(role: .destructive) {
                                deleteDeadline(deadline)
                            } label: {
                                Label(
                                    L10n.string("common.delete", language: activeLanguage),
                                    systemImage: "trash"
                                )
                            }
                        }

                    if index < sortedDeadlines.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private func deadlineRow(_ deadline: DocumentDeadline) -> some View {
        let isWarranty = deadline.kind == .warrantyManufacturer || deadline.kind == .warrantyExtended
        let warrantyStatus = isWarranty
            ? BureaucracyEngine.evaluateWarranty(
                deadline: deadline,
                currentCounter: vehicle.currentCounter,
                calendar: calendar
            )
            : nil

        let kindLabel = Text(L10n.string(deadline.kind.localizationKey, language: activeLanguage))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                    kindLabel
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: OverstintSpacing.xs)

                    deadlineStatusBadge(deadline: deadline, warrantyStatus: warrantyStatus)

                    deadlineActionsMenu(for: deadline)
                }

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                        kindLabel
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: OverstintSpacing.xs)

                        deadlineActionsMenu(for: deadline)
                    }

                    deadlineStatusBadge(deadline: deadline, warrantyStatus: warrantyStatus)
                }
            }

            Text(deadline.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            if deadline.kind == .bollo {
                Text(RoadTaxDueText.dueMonth(deadline.expiryDate, locale: locale, language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(RoadTaxDueText.payableUntil(
                    BureaucracyEngine.roadTaxPaymentDeadline(dueDate: deadline.expiryDate, calendar: calendar),
                    locale: locale,
                    language: activeLanguage
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text(
                    L10n.format(
                        "vehicle.deadlines.expires_on",
                        language: activeLanguage,
                        OverstintFormatters.date(deadline.expiryDate, locale: locale)
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if let cost = deadline.estimatedCost, cost > 0 {
                Text(
                    OverstintFormatters.currency(cost, currencyCode: effectiveCurrencyCode, locale: locale)
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .monospacedDigit()
            }

            if let warrantyStatus {
                warrantyDetailLine(deadline: deadline, status: warrantyStatus)
            }

            if deadline.kind == .assicurazione {
                if deadline.isSuspended, let suspendedAt = deadline.suspendedAt {
                    Text(
                        L10n.format(
                            "vehicle.deadlines.policy_suspended_since",
                            language: activeLanguage,
                            OverstintFormatters.date(suspendedAt, locale: locale)
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                } else if deadline.totalSuspendedDays > 0 {
                    Text(
                        L10n.format(
                            "vehicle.deadlines.policy_suspended_days",
                            language: activeLanguage,
                            Int64(deadline.totalSuspendedDays)
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Button {
                    policyForSuspensionSheet = deadline
                } label: {
                    Label(
                        L10n.string(
                            deadline.isSuspended
                                ? "vehicle.deadlines.resume_policy"
                                : "vehicle.deadlines.pause_policy",
                            language: activeLanguage
                        ),
                        systemImage: deadline.isSuspended ? "play.circle.fill" : "pause.circle.fill"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(deadline.isSuspended ? .green : .orange)
                .padding(.top, 2)
            }

            if canMarkDeadlineDone(deadline) && isDueSoonOrOverdue(deadline) {
                Button {
                    deadlineBeingCompleted = deadline
                } label: {
                    Label(
                        L10n.string(markDoneLabelKey(for: deadline.kind), language: activeLanguage),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.green)
                .padding(.top, 2)
            }

            if let providerLine = formattedProviderLine(for: deadline) {
                Text(providerLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    private func canMarkDeadlineDone(_ deadline: DocumentDeadline) -> Bool {
        if deadline.kind == .assicurazione && deadline.isSuspended { return false }
        return BureaucracyEngine.nextDueDateAfterCompletion(
            kind: deadline.kind,
            currentExpiryDate: deadline.expiryDate,
            completedOn: .now,
            recurrenceMonths: deadline.recurrenceMonths,
            calendar: calendar
        ) != nil
    }

    private func markDoneLabelKey(for kind: DeadlineKind) -> String {
        switch kind {
        case .revisione: "vehicle.deadlines.mark_done"
        case .bollo: "vehicle.deadlines.mark_paid"
        case .assicurazione, .custom, .warrantyManufacturer, .warrantyExtended: "vehicle.deadlines.mark_renewed"
        }
    }

    /// Day that decides status and order: road tax uses its payment deadline.
    private func statusDay(for deadline: DocumentDeadline) -> Date {
        calendar.startOfDay(
            for: BureaucracyEngine.statusDate(kind: deadline.kind, expiryDate: deadline.expiryDate, calendar: calendar)
        )
    }

    private func isDueSoonOrOverdue(_ deadline: DocumentDeadline) -> Bool {
        let today = calendar.startOfDay(for: .now)
        let expiryDay = statusDay(for: deadline)
        let daysLeft = calendar.dateComponents([.day], from: today, to: expiryDay).day ?? 0
        return daysLeft <= 30
    }

    private func deadlineActionsMenu(for deadline: DocumentDeadline) -> some View {
        Menu {
            Button {
                deadlineBeingEdited = deadline
            } label: {
                Label(
                    L10n.string("common.edit", language: activeLanguage),
                    systemImage: "pencil"
                )
            }

            if canMarkDeadlineDone(deadline) {
                Button {
                    deadlineBeingCompleted = deadline
                } label: {
                    Label(
                        L10n.string(markDoneLabelKey(for: deadline.kind), language: activeLanguage),
                        systemImage: "checkmark.circle"
                    )
                }
            }

            if (deadline.kind == .revisione || deadline.kind == .bollo),
               vehicle.registrationDate != nil,
               BureaucracyEngine.shouldGenerateRoadDeadlines(for: vehicle.trackUsageMode) {
                Button {
                    isShowingRegistrationReview = true
                } label: {
                    Label(
                        L10n.string("vehicle.deadlines.recalculate_from_registration", language: activeLanguage),
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                }
            }

            if deadline.kind == .assicurazione {
                Button {
                    policyForSuspensionSheet = deadline
                } label: {
                    Label(
                        L10n.string(
                            deadline.isSuspended
                                ? "vehicle.deadlines.resume_policy"
                                : "vehicle.deadlines.pause_policy",
                            language: activeLanguage
                        ),
                        systemImage: deadline.isSuspended ? "play.circle" : "pause.circle"
                    )
                }
            }

            Button(role: .destructive) {
                deleteDeadline(deadline)
            } label: {
                Label(
                    L10n.string("common.delete", language: activeLanguage),
                    systemImage: "trash"
                )
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(
            L10n.string("vehicle.deadlines.actions_accessibility", language: activeLanguage)
        )
    }

    private func deadlineStatusBadge(
        deadline: DocumentDeadline,
        warrantyStatus: BureaucracyEngine.WarrantyStatus?
    ) -> some View {
        if deadline.kind == .assicurazione && deadline.isSuspended {
            return OverstintPillBadge(
                titleKey: "policy.status.suspended",
                systemImage: "pause.circle.fill",
                tint: .orange
            )
        }

        if let warrantyStatus {
            return OverstintPillBadge(
                titleKey: warrantyStatus.isCovered
                    ? "vehicle.deadlines.warranty.covered"
                    : "vehicle.deadlines.warranty.expired",
                systemImage: warrantyStatus.isCovered ? "checkmark.shield.fill" : "xmark.shield.fill",
                tint: warrantyStatus.isCovered ? .green : .red
            )
        }

        let today = calendar.startOfDay(for: .now)
        let expiryDay = statusDay(for: deadline)
        let daysLeft = calendar.dateComponents([.day], from: today, to: expiryDay).day ?? 0

        if daysLeft < 0 {
            return OverstintPillBadge(
                titleKey: "common.expired",
                systemImage: "exclamationmark.octagon.fill",
                tint: .red
            )
        } else if daysLeft <= 30 {
            return OverstintPillBadge(
                titleKey: "vehicle.deadlines.status.due_soon",
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange
            )
        } else {
            return OverstintPillBadge(
                titleKey: "common.active",
                systemImage: "checkmark.circle.fill",
                tint: .green
            )
        }
    }

    @ViewBuilder
    private func warrantyDetailLine(
        deadline: DocumentDeadline,
        status: BureaucracyEngine.WarrantyStatus
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                warrantyDetailItems(deadline: deadline, status: status)
            }
        } else {
            HStack(spacing: OverstintSpacing.sm) {
                warrantyDetailItems(deadline: deadline, status: status)
            }
        }
    }

    @ViewBuilder
    private func warrantyDetailItems(
        deadline: DocumentDeadline,
        status: BureaucracyEngine.WarrantyStatus
    ) -> some View {
        if let limit = deadline.counterLimit {
            let limitText = OverstintFormatters.counter(
                limit,
                unit: vehicle.usageUnit,
                language: activeLanguage
            )
            Text(
                L10n.format(
                    "vehicle.deadlines.warranty.limit_format",
                    language: activeLanguage,
                    limitText
                )
            )
            .font(.caption)
            .foregroundStyle(status.expiredByUsage ? .red : .secondary)
        }

        if status.isCovered, let usageRemaining = status.usageRemaining {
            let remainingText = OverstintFormatters.counter(
                usageRemaining,
                unit: vehicle.usageUnit,
                language: activeLanguage
            )
            Text(
                L10n.format(
                    "vehicle.deadlines.warranty.remaining_usage",
                    language: activeLanguage,
                    remainingText
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if status.isCovered, let daysRemaining = status.daysRemaining {
            Text(
                L10n.format(
                    "vehicle.deadlines.warranty.remaining_days",
                    language: activeLanguage,
                    Int64(daysRemaining)
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var specsAndIdentityCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Text(L10n.string("vehicle.specs.section", language: activeLanguage))
                .font(.headline)

            labeledTextFieldRow(
                labelKey: "vehicle.specs.name",
                placeholderKey: "wizard.identity.name_placeholder",
                text: $vehicle.name
            )

            Divider()

            labeledTextFieldRow(
                labelKey: "vehicle.specs.brand",
                placeholderKey: "wizard.identity.brand_placeholder",
                text: $vehicle.brand
            )

            Divider()

            labeledTextFieldRow(
                labelKey: "vehicle.specs.model",
                placeholderKey: "wizard.identity.model_placeholder",
                text: $vehicle.model
            )

            Divider()

            adaptiveSpecRow(labelKey: "vehicle.specs.year") {
                Picker(
                    L10n.string("vehicle.specs.year", language: activeLanguage),
                    selection: $vehicle.year
                ) {
                    ForEach(availableYears, id: \.self) { yearOption in
                        Text(String(yearOption)).tag(yearOption)
                    }
                }
                .pickerStyle(.menu)
            }

            Divider()

            adaptiveSpecRow(labelKey: "vehicle.specs.usage_unit") {
                Picker(
                    L10n.string("vehicle.specs.usage_unit", language: activeLanguage),
                    selection: $vehicle.usageUnit
                ) {
                    ForEach(UsageUnit.allCases, id: \.self) { unit in
                        Text(L10n.string(unit.localizationKey, language: activeLanguage))
                            .tag(unit)
                    }
                }
                .pickerStyle(.menu)
            }

            Divider()

            let counterTitle = Text(L10n.string("vehicle.specs.counter", language: activeLanguage))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            let counterValue = Text(
                OverstintFormatters.counter(
                    vehicle.currentCounter,
                    unit: vehicle.usageUnit,
                    language: activeLanguage
                )
            )
            .font(.subheadline.weight(.semibold).monospacedDigit())

            ViewThatFits(in: .horizontal) {
                HStack {
                    counterTitle
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: OverstintSpacing.sm)
                    counterValue
                        .fixedSize(horizontal: true, vertical: false)
                }

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    counterTitle
                    counterValue
                }
            }

            Divider()

            copyableTextFieldRow(
                field: .licensePlate,
                labelKey: "vehicle.specs.license_plate",
                placeholderKey: "vehicle.specs.license_plate_placeholder",
                text: optionalTextBinding($vehicle.licensePlate, uppercase: true),
                copyValue: normalizedNonEmpty(vehicle.licensePlate)?.uppercased(),
                autocapitalization: .characters
            )

            Divider()

            copyableTextFieldRow(
                field: .vin,
                labelKey: "vehicle.specs.vin",
                placeholderKey: "vehicle.specs.vin_placeholder",
                text: optionalTextBinding($vehicle.vin, uppercase: true),
                copyValue: normalizedNonEmpty(vehicle.vin)?.uppercased(),
                autocapitalization: .characters
            )

            Divider()

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Toggle(
                    L10n.string("vehicle.specs.registration_toggle", language: activeLanguage),
                    isOn: hasRegistrationDateBinding
                )
                .font(.subheadline)

                if let regDate = vehicle.registrationDate {
                    adaptiveCopyableControl(field: .registrationDate, copyValue: OverstintFormatters.date(regDate, locale: locale)) {
                        DatePicker(
                            L10n.string("vehicle.specs.registration_date", language: activeLanguage),
                            selection: registrationDateBinding,
                            displayedComponents: .date
                        )
                        .font(.subheadline)
                    }
                }

                if registrationReviewPending && vehicle.registrationDate != nil {
                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        Label(
                            L10n.string("vehicle.registration_review.prompt", language: activeLanguage),
                            systemImage: "calendar.badge.exclamationmark"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)

                        Button {
                            registrationReviewPending = false
                            isShowingRegistrationReview = true
                        } label: {
                            Text(L10n.string("vehicle.registration_review.action", language: activeLanguage))
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(.top, OverstintSpacing.xs)
                }
            }

            Divider()

            if VehiclePurchaseDateRule.isShown(for: vehicle.trackUsageMode) {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Toggle(
                        L10n.string("vehicle.specs.purchase_toggle", language: activeLanguage),
                        isOn: hasPurchaseDateBinding
                    )
                    .font(.subheadline)

                    if vehicle.purchaseDate != nil {
                        DatePicker(
                            L10n.string("vehicle.specs.purchase_date", language: activeLanguage),
                            selection: purchaseDateBinding,
                            in: ...Date.now,
                            displayedComponents: .date
                        )
                        .font(.subheadline)
                    }

                    Text(L10n.string("vehicle.specs.purchase_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("vehicle.specs.notes", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField(
                    L10n.string("vehicle.specs.notes_placeholder", language: activeLanguage),
                    text: $vehicle.technicalNotes,
                    axis: .vertical
                )
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
            }

            Divider()

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("vehicle.specs.usage_mode", language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    L10n.string("vehicle.specs.usage_mode", language: activeLanguage),
                    selection: usageModeBinding
                ) {
                    ForEach(TrackUsageMode.allCases, id: \.self) { mode in
                        Text(L10n.string(mode.localizationKey, language: activeLanguage))
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Button {
                isShowingVisualEditor = true
            } label: {
                Label(
                    L10n.string("vehicle.specs.edit_visual", language: activeLanguage),
                    systemImage: "photo.artframe"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Color(hex: vehicle.accentHexColor))
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private var deleteVehicleCard: some View {
        Button(role: .destructive) {
            isShowingDeleteVehicleConfirm = true
        } label: {
            Label(
                L10n.string("vehicle.specs.delete_action", language: activeLanguage),
                systemImage: "trash"
            )
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, OverstintSpacing.sm)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .accessibilityHint(
            L10n.string("accessibility.hint.delete_vehicle", language: activeLanguage)
        )
    }

    @ViewBuilder
    private func labeledTextFieldRow(
        labelKey: String,
        placeholderKey: String,
        text: Binding<String>
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string(labelKey, language: activeLanguage))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField(L10n.string(placeholderKey, language: activeLanguage), text: text)
                    .textFieldStyle(.roundedBorder)
            }
        } else {
            HStack(spacing: OverstintSpacing.sm) {
                Text(L10n.string(labelKey, language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer(minLength: OverstintSpacing.sm)

                TextField(L10n.string(placeholderKey, language: activeLanguage), text: text)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    @ViewBuilder
    private func adaptiveSpecRow<Trailing: View>(
        labelKey: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let labelView = Text(L10n.string(labelKey, language: activeLanguage))
            .font(.subheadline)
            .foregroundStyle(.secondary)

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                labelView
                trailing()
            }
        } else {
            HStack(spacing: OverstintSpacing.sm) {
                labelView
                Spacer(minLength: OverstintSpacing.sm)
                trailing()
            }
        }
    }

    @ViewBuilder
    private func adaptiveCopyableControl<Content: View>(
        field: CopiedSpecField,
        copyValue: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                content()
                specCopyButton(field: field, value: copyValue)
            }
        } else {
            HStack(spacing: OverstintSpacing.sm) {
                content()
                specCopyButton(field: field, value: copyValue)
            }
        }
    }

    private func copyableTextFieldRow(
        field: CopiedSpecField,
        labelKey: String,
        placeholderKey: String,
        text: Binding<String>,
        copyValue: String?,
        autocapitalization: TextInputAutocapitalization = .never
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            Text(L10n.string(labelKey, language: activeLanguage))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            adaptiveCopyableControl(field: field, copyValue: copyValue) {
                TextField(L10n.string(placeholderKey, language: activeLanguage), text: text)
                    .textInputAutocapitalization(autocapitalization)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func specCopyButton(field: CopiedSpecField, value: String?) -> some View {
        let isCopied = copiedSpecField == field
        return Button {
            guard let value else { return }
            UIPasteboard.general.string = value
            copiedSpecField = field
            copyToken += 1
            copyHapticToken += 1
        } label: {
            Label(
                L10n.string(
                    isCopied ? "component.specs.copied" : "component.specs.copy",
                    language: activeLanguage
                ),
                systemImage: isCopied ? "checkmark" : "doc.on.doc"
            )
            .font(.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(isCopied ? .green : .accentColor)
        .disabled(value == nil)
    }

    // MARK: - Tab 4: Track & Setup (Conditional)

    private var trackAndSetupTabContent: some View {
        TrackHubView(vehicle: vehicle)
    }

    // MARK: - Domain & Persistence Helpers

    private func evaluatedComponents() -> (
        running: [EvaluatedComponentItem],
        paused: [EvaluatedComponentItem],
        inactive: [EvaluatedComponentItem]
    ) {
        var running: [EvaluatedComponentItem] = []
        var paused: [EvaluatedComponentItem] = []
        var inactive: [EvaluatedComponentItem] = []

        for component in vehicle.components {
            let evaluation = WearEngine.evaluate(
                component: component,
                currentCounter: vehicle.currentCounter,
                usageUnit: vehicle.usageUnit,
                calendar: calendar
            )
            let projection = ProjectionEngine.project(
                vehicle: vehicle,
                component: component,
                evaluation: evaluation,
                calendar: calendar
            )
            let item = EvaluatedComponentItem(
                component: component,
                evaluation: evaluation,
                projection: projection
            )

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

    private func swapDualTireSets(summer: MaintenanceComponent, winter: MaintenanceComponent) {
        let counter = vehicle.currentCounter
        if !summer.isPaused && winter.isPaused {
            WearEngine.pause(component: summer, currentCounter: counter)
            WearEngine.resume(component: winter, currentCounter: counter)
        } else if !winter.isPaused && summer.isPaused {
            WearEngine.pause(component: winter, currentCounter: counter)
            WearEngine.resume(component: summer, currentCounter: counter)
        } else if !summer.isPaused && !winter.isPaused {
            WearEngine.pause(component: winter, currentCounter: counter)
        } else {
            WearEngine.resume(component: summer, currentCounter: counter)
        }
        if saveChanges() {
            tireSetHapticToken += 1
        }
    }

    private func toggleSingleTireSet(_ tireSet: MaintenanceComponent) {
        if tireSet.isPaused {
            WearEngine.resume(component: tireSet, currentCounter: vehicle.currentCounter)
        } else {
            WearEngine.pause(component: tireSet, currentCounter: vehicle.currentCounter)
        }
        if saveChanges() {
            tireSetHapticToken += 1
        }
    }

    private func deleteDeadline(_ deadline: DocumentDeadline) {
        vehicle.deadlines.removeAll { $0.id == deadline.id }
        modelContext.delete(deadline)
        if saveChanges() {
            deleteHapticToken += 1
        }
    }

    private func deleteCurrentVehicle() {
        let mediaPaths = VehicleMediaCleanup.collectPaths(for: vehicle)
        let deletedVehicleID = vehicle.id

        modelContext.delete(vehicle)
        do {
            try modelContext.save()
        } catch {
            saveErrorMessage = L10n.string("garage.delete_error.message", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        deleteHapticToken += 1

        if router.selectedVehicleID == deletedVehicleID {
            router.selectedVehicleID = nil
        }

        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: preferences,
            language: activeLanguage
        )

        if !mediaPaths.isEmpty {
            Task.detached(priority: .utility) {
                await VehicleMediaCleanup.deleteFiles(at: mediaPaths)
            }
        }

        dismiss()
    }

    @discardableResult
    private func saveChanges() -> Bool {
        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            return true
        } catch {
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
            return false
        }
    }

    // MARK: - PDF Export Lifecycle

    private func startPDFExport() {
        guard !isExportingPDF else { return }
        pdfExportTask?.cancel()
        pdfExportTask = Task { @MainActor in
            await exportPDFLogbook()
            pdfExportTask = nil
        }
    }

    @MainActor
    private func exportPDFLogbook() async {
        guard !isExportingPDF else { return }
        isExportingPDF = true
        defer { isExportingPDF = false }

        if let pendingCleanup = pdfCleanupTask {
            await pendingCleanup.value
            pdfCleanupTask = nil
        }

        if let staleURL = lastExportedPDFURL {
            lastExportedPDFURL = nil
            try? FileManager.default.removeItem(at: staleURL)
        }

        let currencyCode = effectiveCurrencyCode
        let snapshot = await VehicleLogbookSnapshot.buildSnapshot(
            for: vehicle,
            language: activeLanguage,
            currencyCode: currencyCode,
            calendar: calendar
        )

        guard !Task.isCancelled else { return }

        do {
            let exportedURL = try await Task.detached(priority: .userInitiated) {
                try PDFLogbookExporter.exportTemporaryFile(snapshot: snapshot)
            }.value

            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: exportedURL)
                return
            }

            lastExportedPDFURL = exportedURL
            exportedPDFItem = ExportedPDFSheetItem(
                url: exportedURL,
                vehicleName: resolvedNavigationTitle
            )
        } catch is CancellationError {
            return
        } catch {
            pdfExportErrorMessage = L10n.string(
                "vehicle.logbook.export_error_message",
                language: activeLanguage
            )
            isShowingPDFExportError = true
        }
    }

    private func cleanupTempPDF() {
        guard let url = lastExportedPDFURL else { return }
        lastExportedPDFURL = nil
        pdfCleanupTask = Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func formattedProviderLine(for deadline: DocumentDeadline) -> String? {
        let parts = [
            normalizedNonEmpty(deadline.providerName),
            normalizedNonEmpty(deadline.policyOrContractNumber)
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}

/// Modal preview sheet displaying the generated Resale Dossier & Service Logbook PDF
/// with native `PDFView` scrolling and system `ShareLink`.
private struct PDFLogbookPreviewSheet: View {
    let url: URL
    let vehicleName: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    var body: some View {
        NavigationStack {
            PDFKitRepresentedView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(L10n.string("vehicle.logbook.pdf_preview.title", language: activeLanguage))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.string("common.done", language: activeLanguage)) {
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }

                    ToolbarItem(placement: .primaryAction) {
                        sharePDFLink(fullWidth: false)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 0) {
                        Divider()
                        sharePDFLink(fullWidth: true)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .padding(.horizontal, OverstintSpacing.lg)
                            .padding(.vertical, OverstintSpacing.md)
                    }
                    .background(.bar)
                }
        }
    }

    private func sharePDFLink(fullWidth: Bool) -> some View {
        ShareLink(
            item: url,
            subject: Text(vehicleName)
        ) {
            Label(
                L10n.string("vehicle.logbook.share_pdf", language: activeLanguage),
                systemImage: "square.and.arrow.up"
            )
            .font(fullWidth ? .subheadline.weight(.semibold) : .body)
            .frame(maxWidth: fullWidth ? .infinity : nil)
        }
    }
}

/// `UIViewRepresentable` wrapper embedding Apple's native `PDFKit.PDFView` for instant multi-page preview.
@MainActor
private struct PDFKitRepresentedView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .systemGroupedBackground
        pdfView.document = PDFDocument(url: url)
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}
