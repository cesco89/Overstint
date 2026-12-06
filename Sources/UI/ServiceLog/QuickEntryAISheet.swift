import SwiftUI

/// Modal natural-language quick-entry sheet supporting dictation-ready multiline IT/EN input,
/// clickable bilingual example chips, Apple Intelligence availability banner, structured field preview,
/// and a graceful "Use Text as Notes" fallback when on-device AI is unavailable or fails.
struct QuickEntryAISheet: View {
    private struct ExampleTemplate: Sendable {
        let key: String
        let category: ServiceCategory
    }

    private static let exampleTemplates: [ExampleTemplate] = [
        ExampleTemplate(key: "service.ai.quick_entry.example_ordinary", category: .ordinary),
        ExampleTemplate(key: "service.ai.quick_entry.example_repair", category: .unexpectedRepair),
        ExampleTemplate(key: "service.ai.quick_entry.example_warranty", category: .warranty)
    ]

    let vehicleContext: AIVehicleContext
    let aiService: any LocalAIServiceProviding
    let onApply: @MainActor (ServiceLogAIPrefill) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    @State private var inputText: String = ""
    @State private var isAnalyzing = false
    @State private var activeAnalysisID: UUID?
    @State private var analysisTask: Task<Void, Never>?
    @State private var prefillPreview: ServiceLogAIPrefill?
    @State private var errorMessage: String?

    /// Creates a quick-entry AI sheet bound to a `Sendable` vehicle context snapshot.
    init(
        vehicleContext: AIVehicleContext,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        onApply: @escaping @MainActor (ServiceLogAIPrefill) -> Void
    ) {
        self.vehicleContext = vehicleContext
        self.aiService = aiService
        self.onApply = onApply
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var availabilityStatus: AIAvailabilityStatus {
        aiService.availability()
    }

    var body: some View {
        NavigationStack {
            Form {
                availabilitySectionIfNeeded
                inputSection
                examplesSection
                actionsSection

                if let preview = prefillPreview {
                    previewSection(preview: preview)
                }
            }
            .navigationTitle(L10n.string("service.add.ai.fill_from_text", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        analysisTask?.cancel()
                        dismiss()
                    }
                }
            }
            .onChange(of: inputText) { _, _ in
                if errorMessage != nil {
                    errorMessage = nil
                }
                if prefillPreview != nil {
                    prefillPreview = nil
                }
            }
            .onDisappear {
                analysisTask?.cancel()
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var availabilitySectionIfNeeded: some View {
        if case .unavailable(let reason) = availabilityStatus {
            Section {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    OverstintPillBadge(
                        titleKey: reason.localizationKey,
                        systemImage: "sparkles.slash",
                        tint: .orange
                    )

                    Text(L10n.string("service.ai.quick_entry.unavailable_hint", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
                .listRowBackground(Color.orange.opacity(0.08))
            }
        }
    }

    private var inputSection: some View {
        Section {
            TextField(
                L10n.string("service.ai.quick_entry.placeholder", language: activeLanguage),
                text: $inputText,
                axis: .vertical
            )
            .lineLimit(4...8)

            if !inputText.isEmpty {
                HStack {
                    Spacer()
                    Button(L10n.string("service.add.components.clear", language: activeLanguage)) {
                        inputText = ""
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .disabled(isAnalyzing)
                }
            }
        } header: {
            Text(L10n.string("service.ai.quick_entry.section.input", language: activeLanguage))
        } footer: {
            Text(L10n.string("service.ai.quick_entry.input_footer", language: activeLanguage))
        }
    }

    private var examplesSection: some View {
        Section(L10n.string("service.ai.quick_entry.examples_title", language: activeLanguage)) {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                ForEach(Self.exampleTemplates, id: \.key) { template in
                    let exampleText = L10n.string(template.key, language: activeLanguage)
                    Button {
                        inputText = exampleText
                    } label: {
                        HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                            Image(systemName: template.category.systemImage)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(template.category.color)
                                .padding(.top, 2)
                                .accessibilityHidden(true)

                            Text(exampleText)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, OverstintSpacing.md)
                        .padding(.vertical, OverstintSpacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                .fill(template.category.color.opacity(0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                .strokeBorder(template.category.color.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isAnalyzing)
                }
            }
            .padding(.vertical, OverstintSpacing.xs)
        }
    }

    private var actionsSection: some View {
        Section {
            Button {
                startAnalysis()
            } label: {
                HStack(spacing: OverstintSpacing.sm) {
                    if isAnalyzing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(
                        L10n.string(
                            isAnalyzing ? "service.ai.quick_entry.analyzing" : "service.ai.quick_entry.analyze_button",
                            language: activeLanguage
                        )
                    )
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
            .disabled(!availabilityStatus.isAvailable || trimmedInput.isEmpty || isAnalyzing)

            if let errorMessage {
                Label {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            if !availabilityStatus.isAvailable || errorMessage != nil {
                Button {
                    onApply(ServiceLogAIPrefill(notes: trimmedInput))
                    dismiss()
                } label: {
                    Label(
                        L10n.string("service.ai.quick_entry.use_as_notes", language: activeLanguage),
                        systemImage: "note.text.badge.plus"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(trimmedInput.isEmpty || isAnalyzing)
            }
        }
    }

    private func previewSection(preview: ServiceLogAIPrefill) -> some View {
        Section(L10n.string("service.ai.quick_entry.section.preview", language: activeLanguage)) {
            ServiceLogAIPrefillPreviewRows(
                prefill: preview,
                vehicleContext: vehicleContext
            )

            Button {
                onApply(preview)
                dismiss()
            } label: {
                Label(
                    L10n.string("service.ai.quick_entry.apply_button", language: activeLanguage),
                    systemImage: "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, OverstintSpacing.xs)
        }
    }

    // MARK: - Actions & Helpers

    private func startAnalysis() {
        let textSnapshot = trimmedInput
        guard !textSnapshot.isEmpty else { return }

        analysisTask?.cancel()
        let runID = UUID()
        activeAnalysisID = runID
        isAnalyzing = true
        errorMessage = nil
        prefillPreview = nil

        analysisTask = Task {
            defer {
                if activeAnalysisID == runID {
                    isAnalyzing = false
                }
            }

            do {
                let result = try await QuickEntryAI(aiService: aiService).parse(
                    text: textSnapshot,
                    vehicleContext: vehicleContext,
                    language: activeLanguage,
                    referenceDate: .now,
                    calendar: calendar
                )
                guard !Task.isCancelled, activeAnalysisID == runID else { return }
                prefillPreview = result
            } catch is CancellationError {
                return
            } catch let aiError as AIServiceError {
                guard !Task.isCancelled, activeAnalysisID == runID else { return }
                errorMessage = L10n.string(aiError.localizationKey, language: activeLanguage)
            } catch {
                guard !Task.isCancelled, activeAnalysisID == runID else { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Shared structured preview rows displaying AI-extracted `ServiceLogAIPrefill` fields
/// across `InvoiceScannerSheet` and `QuickEntryAISheet`.
struct ServiceLogAIPrefillPreviewRows: View {
    let prefill: ServiceLogAIPrefill
    let vehicleContext: AIVehicleContext

    @Environment(\.locale) private var locale

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var matchedComponentNames: [String] {
        let idSet = Set(prefill.matchedComponentIDs)
        return vehicleContext.components
            .filter { idSet.contains($0.id) }
            .map(\.name)
    }

    var body: some View {
        let hasAnyCost = prefill.partsCost != nil || prefill.laborCost != nil || prefill.totalCostOverride != nil
        let resolvedTotal = ServiceLogEngine.resolveTotalCost(
            category: prefill.category ?? .ordinary,
            partsCost: prefill.partsCost ?? 0,
            laborCost: prefill.laborCost ?? 0,
            totalCostOverride: prefill.totalCostOverride
        )

        if let category = prefill.category {
            LabeledContent(L10n.string("service.add.field.category", language: activeLanguage)) {
                OverstintPillBadge(
                    titleKey: category.localizationKey,
                    systemImage: category.systemImage,
                    tint: category.color
                )
            }
        }

        if let title = prefill.title {
            LabeledContent(L10n.string("service.add.field.title", language: activeLanguage), value: title)
        }

        if let date = prefill.date {
            LabeledContent(
                L10n.string("service.add.field.date", language: activeLanguage),
                value: date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
            )
        }

        if let counter = prefill.counterAtService {
            LabeledContent(
                L10n.string("service.add.field.counter", language: activeLanguage),
                value: OverstintFormatters.counter(counter, unit: vehicleContext.usageUnit, language: activeLanguage)
            )
        }

        if let performer = prefill.performedBy {
            LabeledContent(
                L10n.string("service.add.field.performed_by", language: activeLanguage),
                value: L10n.string(performer.localizationKey, language: activeLanguage)
            )
        }

        if let workshop = prefill.workshopName {
            LabeledContent(L10n.string("service.add.field.workshop_name", language: activeLanguage), value: workshop)
        }

        if hasAnyCost {
            if let parts = prefill.partsCost {
                LabeledContent(
                    L10n.string("service.add.field.parts_cost", language: activeLanguage),
                    value: OverstintFormatters.currency(parts, locale: locale)
                )
            }
            if let labor = prefill.laborCost {
                LabeledContent(
                    L10n.string("service.add.field.labor_cost", language: activeLanguage),
                    value: OverstintFormatters.currency(labor, locale: locale)
                )
            }
            if let totalOverride = prefill.totalCostOverride {
                LabeledContent(
                    L10n.string("service.add.field.manual_total_cost", language: activeLanguage),
                    value: OverstintFormatters.currency(totalOverride, locale: locale)
                )
            } else {
                LabeledContent(
                    L10n.string("service.add.field.calculated_total", language: activeLanguage),
                    value: OverstintFormatters.currency(resolvedTotal, locale: locale)
                )
            }
        }

        if ServiceLogEngine.suggestsComponents(prefill.category ?? .ordinary) || !prefill.matchedComponentIDs.isEmpty {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                LabeledContent(
                    L10n.string("service.ai.invoice.matched_components", language: activeLanguage),
                    value: L10n.format(
                        "service.add.components.selected_count",
                        language: activeLanguage,
                        Int64(prefill.matchedComponentIDs.count)
                    )
                )
                if !matchedComponentNames.isEmpty {
                    Text(matchedComponentNames.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        if let symptom = prefill.symptomDescription {
            LabeledContent(L10n.string("service.add.field.symptom", language: activeLanguage), value: symptom)
        }

        if let downtime = prefill.downtimeDays {
            LabeledContent(
                L10n.string("service.add.field.downtime_days", language: activeLanguage),
                value: L10n.format("service.downtime_days_format", language: activeLanguage, Int64(downtime))
            )
        }

        if let warrantyType = prefill.warrantyType {
            LabeledContent(
                L10n.string("service.add.field.warranty_type", language: activeLanguage),
                value: L10n.string(warrantyType.localizationKey, language: activeLanguage)
            )
        }

        if let claimNumber = prefill.claimNumber {
            LabeledContent(L10n.string("service.add.field.claim_number", language: activeLanguage), value: claimNumber)
        }

        if let coveredValue = prefill.coveredValueEstimate {
            LabeledContent(
                L10n.string("service.add.field.covered_value", language: activeLanguage),
                value: OverstintFormatters.currency(coveredValue, locale: locale)
            )
        }

        if let notes = prefill.notes {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("service.add.field.notes", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(notes)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
    }
}
