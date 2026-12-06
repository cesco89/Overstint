import SwiftData
import SwiftUI

/// Comprehensive 3-in-1 service logbook detail view showing header metadata, cost breakdown,
/// category-specific details (clickable reset component links, repair symptoms/downtime, or warranty claim),
/// notes, full-screen attachment gallery, and media-safe deletion.
struct ServiceLogDetailView: View {
    private struct PhotoPreviewItem: Identifiable, Sendable, Hashable {
        let id: UUID
        let relativePath: String
        let caption: String?
    }

    let vehicle: Vehicle
    let serviceLog: ServiceLog

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var previewItem: PhotoPreviewItem?
    @State private var isShowingDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false
    @State private var isShowingDeleteError: Bool = false
    @State private var deleteErrorMessage: String = ""
    @State private var deleteHapticToken: Int = 0

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var effectiveCurrencyCode: String {
        (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
    }

    private var isModelUnavailable: Bool {
        serviceLog.isDeleted
            || serviceLog.modelContext == nil
            || vehicle.isDeleted
            || vehicle.modelContext == nil
    }

    private var safeNavigationTitle: String {
        guard !isModelUnavailable else { return "" }
        let trimmed = serviceLog.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return L10n.string(serviceLog.category.localizationKey, language: activeLanguage)
    }

    var body: some View {
        Group {
            if isModelUnavailable {
                Color.clear
            } else {
                detailScrollView
            }
        }
        .navigationTitle(safeNavigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isModelUnavailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        isShowingDeleteConfirm = true
                    } label: {
                        Label(
                            L10n.string("common.delete", language: activeLanguage),
                            systemImage: "trash"
                        )
                    }
                    .tint(.red)
                    .disabled(isDeleting)
                }
            }
        }
        .sheet(item: $previewItem) { item in
            AttachmentPreviewSheet(
                relativePath: item.relativePath,
                caption: item.caption,
                language: activeLanguage
            )
        }
        .confirmationDialog(
            L10n.string("service.detail.delete.confirm_title", language: activeLanguage),
            isPresented: $isShowingDeleteConfirm,
            titleVisibility: .visible
        ) {
            if !isModelUnavailable, !wearOutcome.restores.isEmpty {
                Button(
                    L10n.string("service.detail.delete.restore_wear", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteCurrentLog(restoringWear: true)
                }
                Button(
                    L10n.string("service.detail.delete.keep_wear", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteCurrentLog(restoringWear: false)
                }
            } else {
                Button(
                    L10n.string("service.detail.delete.confirm_button", language: activeLanguage),
                    role: .destructive
                ) {
                    deleteCurrentLog()
                }
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {}
        } message: {
            if !isModelUnavailable {
                Text(deleteDialogMessage)
            }
        }
        .alert(
            L10n.string("service.detail.delete_error.title", language: activeLanguage),
            isPresented: $isShowingDeleteError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
        .sensoryFeedback(.warning, trigger: deleteHapticToken)
    }

    // MARK: - Main Content

    private var detailScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                headerCard
                costBreakdownCard
                categorySpecificCard

                if let notesText = normalizedNonEmpty(serviceLog.notes) {
                    notesCard(notesText)
                }

                if !sortedAttachments.isEmpty {
                    photoGalleryCard
                }

                deleteActionCard
            }
            .padding(.horizontal, OverstintSpacing.lg)
            .padding(.top, OverstintSpacing.sm)
            .padding(.bottom, OverstintSpacing.xxl)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - Header Card

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                OverstintPillBadge(
                    titleKey: serviceLog.category.localizationKey,
                    systemImage: serviceLog.category.systemImage,
                    tint: serviceLog.category.color
                )

                Spacer(minLength: OverstintSpacing.xs)

                Text(
                    OverstintFormatters.currency(
                        serviceLog.totalCost,
                        currencyCode: effectiveCurrencyCode,
                        locale: locale
                    )
                )
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(safeNavigationTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)

                if let vehicleName = normalizedNonEmpty(vehicle.name) {
                    Text(vehicleName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(spacing: OverstintSpacing.sm) {
                detailMetadataRow(
                    labelKey: "service.detail.field.date",
                    systemImage: "calendar",
                    value: formattedDate(serviceLog.date)
                )

                detailMetadataRow(
                    labelKey: "service.detail.field.counter",
                    systemImage: "gauge.with.dots.needle.33percent",
                    value: OverstintFormatters.counter(
                        serviceLog.counterAtService,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    )
                )

                detailMetadataRow(
                    labelKey: "service.detail.field.performed_by",
                    systemImage: "person.badge.shield.checkmark",
                    value: L10n.string(serviceLog.performedBy.localizationKey, language: activeLanguage)
                )

                if let workshop = normalizedNonEmpty(serviceLog.workshopName) {
                    detailMetadataRow(
                        labelKey: "service.detail.field.workshop",
                        systemImage: "building.2",
                        value: workshop
                    )
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    // MARK: - Cost Breakdown Card

    private var costBreakdownCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Text(L10n.string("service.detail.section.cost_breakdown", language: activeLanguage))
                .font(.headline)

            VStack(spacing: OverstintSpacing.sm) {
                costRow(
                    labelKey: "component.cost_history.parts_label",
                    amount: serviceLog.partsCost,
                    isEmphasized: false
                )

                costRow(
                    labelKey: "component.cost_history.labor_label",
                    amount: serviceLog.laborCost,
                    isEmphasized: false
                )

                Divider()

                costRow(
                    labelKey: "service.detail.field.total_cost",
                    amount: serviceLog.totalCost,
                    isEmphasized: true
                )

                if serviceLog.category == .warranty,
                   let coveredValue = serviceLog.coveredValueEstimate {
                    costRow(
                        labelKey: "service.detail.field.covered_value",
                        amount: coveredValue,
                        isEmphasized: false,
                        valueTint: .teal
                    )
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private func costRow(
        labelKey: String,
        amount: Double,
        isEmphasized: Bool,
        valueTint: Color? = nil
    ) -> some View {
        HStack {
            Text(L10n.string(labelKey, language: activeLanguage))
                .font(isEmphasized ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(isEmphasized ? .primary : .secondary)

            Spacer()

            Text(
                OverstintFormatters.currency(
                    amount,
                    currencyCode: effectiveCurrencyCode,
                    locale: locale
                )
            )
                .font((isEmphasized ? Font.headline : Font.subheadline).monospacedDigit())
                .foregroundStyle(valueTint ?? .primary)
        }
    }

    // MARK: - Category-Specific Card

    @ViewBuilder
    private var categorySpecificCard: some View {
        switch serviceLog.category {
        case .ordinary, .generalMaintenance:
            componentsResetCard
        case .unexpectedRepair:
            unexpectedRepairCard
            if !deduplicatedLinkedIDs.isEmpty {
                componentsResetCard
            }
        case .warranty:
            warrantyDetailsCard
            if !deduplicatedLinkedIDs.isEmpty {
                componentsResetCard
            }
        }
    }

    private var componentsResetCard: some View {
        let orderedIDs = deduplicatedLinkedIDs
        let replacedCount = deduplicatedResetIDs.count
        let replacedSet = Set(serviceLog.resetComponentIDs)
        let checkedSet = Set(serviceLog.checkedComponentIDs)
        let componentsByID = Dictionary(
            vehicle.components.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Text(L10n.string("service.detail.section.components_reset", language: activeLanguage))
                    .font(.headline)

                Spacer()

                if replacedCount > 0 {
                    OverstintPillBadge(
                        verbatim: "\(replacedCount)",
                        systemImage: "arrow.counterclockwise",
                        tint: .blue
                    )
                }
            }

            if orderedIDs.isEmpty {
                Text(L10n.string("service.detail.no_components_reset", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(orderedIDs.enumerated()), id: \.element) { index, componentID in
                    if let component = componentsByID[componentID] {
                        let evaluation = WearEngine.evaluate(
                            component: component,
                            currentCounter: vehicle.currentCounter,
                            usageUnit: vehicle.usageUnit,
                            calendar: calendar
                        )
                        NavigationLink {
                            ComponentDetailView(vehicle: vehicle, component: component)
                        } label: {
                            HStack(spacing: OverstintSpacing.sm) {
                                Image(systemName: component.category.systemImage)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(evaluation.status.color)
                                    .frame(width: 24)
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(component.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)

                                    if let summary = evaluation.dominantTriggerSummary(language: activeLanguage) {
                                        Text(summary)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer(minLength: OverstintSpacing.xs)

                                if checkedSet.contains(componentID) && !replacedSet.contains(componentID) {
                                    OverstintPillBadge(
                                        titleKey: "service.add.components.checked",
                                        systemImage: "checkmark.circle",
                                        tint: .secondary
                                    )
                                }

                                StatusBadge(status: evaluation.status, prefixLabel: component.name)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, OverstintSpacing.xs)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        HStack(spacing: OverstintSpacing.sm) {
                            Image(systemName: "wrench.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 24)
                                .accessibilityHidden(true)

                            Text(L10n.string("service.detail.deleted_component", language: activeLanguage))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            Spacer()
                        }
                        .padding(.vertical, OverstintSpacing.xs)
                    }

                    if index < orderedIDs.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private var unexpectedRepairCard: some View {
        let symptom = normalizedNonEmpty(serviceLog.symptomDescription)
        let downtime = serviceLog.downtimeDays

        if symptom != nil || downtime != nil {
            VStack(alignment: .leading, spacing: OverstintSpacing.md) {
                Text(L10n.string("service.detail.section.repair_details", language: activeLanguage))
                    .font(.headline)

                if let symptom {
                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        Text(L10n.string("service.detail.field.symptom", language: activeLanguage))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Text(symptom)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let downtime {
                    if symptom != nil {
                        Divider()
                    }
                    detailMetadataRow(
                        labelKey: "service.detail.field.downtime",
                        systemImage: "clock.badge.exclamationmark",
                        value: L10n.format(
                            "service.downtime_days_format",
                            language: activeLanguage,
                            Int64(max(0, downtime))
                        )
                    )
                }
            }
            .padding(OverstintSpacing.lg)
            .overstintSurfaceCard()
        }
    }

    @ViewBuilder
    private var warrantyDetailsCard: some View {
        let warrantyType = serviceLog.warrantyType
        let claimNumber = normalizedNonEmpty(serviceLog.claimNumber)
        let coveredValue = serviceLog.coveredValueEstimate

        if warrantyType != nil || claimNumber != nil || coveredValue != nil {
            VStack(alignment: .leading, spacing: OverstintSpacing.md) {
                Text(L10n.string("service.detail.section.warranty_details", language: activeLanguage))
                    .font(.headline)

                VStack(spacing: OverstintSpacing.sm) {
                    if let warrantyType {
                        detailMetadataRow(
                            labelKey: "service.detail.field.warranty_type",
                            systemImage: "checkmark.shield.fill",
                            value: L10n.string(warrantyType.localizationKey, language: activeLanguage)
                        )
                    }

                    if let claimNumber {
                        detailMetadataRow(
                            labelKey: "service.detail.field.claim_number",
                            systemImage: "number",
                            value: claimNumber
                        )
                    }

                    if let coveredValue {
                        detailMetadataRow(
                            labelKey: "service.detail.field.covered_value",
                            systemImage: "banknote.fill",
                            value: OverstintFormatters.currency(
                                coveredValue,
                                currencyCode: effectiveCurrencyCode,
                                locale: locale
                            ),
                            valueTint: .teal
                        )
                    }
                }
            }
            .padding(OverstintSpacing.lg)
            .overstintSurfaceCard()
        }
    }

    // MARK: - Notes Card

    private func notesCard(_ notesText: String) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Text(L10n.string("service.detail.section.notes", language: activeLanguage))
                .font(.headline)

            Text(notesText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    // MARK: - Photo Gallery Card

    private var photoGalleryCard: some View {
        let attachments = sortedAttachments
        let columns = [
            GridItem(.flexible(), spacing: OverstintSpacing.sm),
            GridItem(.flexible(), spacing: OverstintSpacing.sm)
        ]

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack {
                Text(L10n.string("service.detail.section.attachments", language: activeLanguage))
                    .font(.headline)

                Spacer()

                OverstintPillBadge(
                    verbatim: "\(attachments.count)",
                    systemImage: "photo.stack",
                    tint: .secondary
                )
            }

            LazyVGrid(columns: columns, spacing: OverstintSpacing.sm) {
                ForEach(attachments) { attachment in
                    Button {
                        previewItem = PhotoPreviewItem(
                            id: attachment.id,
                            relativePath: attachment.relativePath,
                            caption: normalizedNonEmpty(attachment.caption)
                        )
                    } label: {
                        AsyncLocalImageView(
                            relativePath: attachment.relativePath,
                            maxPixelSize: 512,
                            contentMode: .fill
                        ) {
                            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                                .overlay {
                                    Image(systemName: "photo")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                }
                        }
                        .frame(height: 132)
                        .frame(maxWidth: .infinity)
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: OverstintSpacing.controlCornerRadius,
                                style: .continuous
                            )
                        )
                        .overlay(
                            RoundedRectangle(
                                cornerRadius: OverstintSpacing.controlCornerRadius,
                                style: .continuous
                            )
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        L10n.string("service.detail.attachment_preview_accessibility", language: activeLanguage)
                    )
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    // MARK: - Delete Action Card

    private var deleteActionCard: some View {
        Button(role: .destructive) {
            isShowingDeleteConfirm = true
        } label: {
            Label(
                L10n.string("service.detail.delete.action", language: activeLanguage),
                systemImage: "trash"
            )
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, OverstintSpacing.md)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .disabled(isDeleting)
    }

    // MARK: - Helpers & Actions

    private var deduplicatedResetIDs: [UUID] {
        var seen = Set<UUID>()
        return serviceLog.resetComponentIDs.filter { seen.insert($0).inserted }
    }

    private var deduplicatedLinkedIDs: [UUID] {
        var seen = Set<UUID>(deduplicatedResetIDs)
        let checked = serviceLog.checkedComponentIDs.filter { seen.insert($0).inserted }
        return deduplicatedResetIDs + checked
    }

    private var sortedAttachments: [MediaAttachment] {
        serviceLog.attachments.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            if lhs.relativePath != rhs.relativePath {
                return lhs.relativePath < rhs.relativePath
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private func detailMetadataRow(
        labelKey: String,
        systemImage: String,
        value: String,
        valueTint: Color? = nil
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OverstintSpacing.sm) {
            Label {
                Text(L10n.string(labelKey, language: activeLanguage))
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)

            Spacer(minLength: OverstintSpacing.sm)

            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(valueTint ?? .primary)
                .multilineTextAlignment(.trailing)
        }
    }

    private var wearOutcome: ServiceLogWearRestore.Outcome {
        ServiceLogWearRestore.outcome(for: serviceLog, vehicle: vehicle)
    }

    private var deleteDialogMessage: String {
        let outcome = wearOutcome
        var message = outcome.restores.isEmpty
            ? L10n.format(
                "service.detail.delete.confirm_message",
                language: activeLanguage,
                safeNavigationTitle
            )
            : L10n.string("service.detail.delete.wear_message", language: activeLanguage)
        if !outcome.keptComponentIDs.isEmpty {
            message += " " + L10n.string("service.detail.delete.kept_note", language: activeLanguage)
        }
        return message
    }

    private func deleteCurrentLog(restoringWear: Bool = false) {
        guard !isDeleting, !isModelUnavailable else { return }
        isDeleting = true

        do {
            let attachmentPaths = try ServiceLogEngine.deleteServiceLog(
                serviceLog,
                from: vehicle,
                restoringWear: restoringWear,
                in: modelContext
            )
            deleteHapticToken += 1
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            if !attachmentPaths.isEmpty {
                Task.detached(priority: .utility) {
                    for path in attachmentPaths {
                        try? await LocalMediaStore.shared.delete(relativePath: path)
                    }
                }
            }
            dismiss()
        } catch {
            isDeleting = false
            deleteErrorMessage = L10n.string("service.detail.delete_error.message", language: activeLanguage)
            isShowingDeleteError = true
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted)
                .locale(locale)
        )
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// Full-screen modal photo preview displaying a high-resolution `ServiceLog` attachment.
private struct AttachmentPreviewSheet: View {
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
