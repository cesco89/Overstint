import SwiftUI

/// Modal natural-language paddock note parser supporting dictation-ready multiline IT/EN input,
/// clickable bilingual example chips, Apple Intelligence availability status, unit-aware pressure
/// and lap-time preview, and a graceful "Use Text as Feedback" fallback when AI is unavailable.
struct PaddockNoteAISheet: View {
    private enum ExampleKind: Sendable {
        case pressures
        case setup

        var systemImage: String {
            switch self {
            case .pressures: "gauge.with.dots.needle.67percent"
            case .setup: "slider.horizontal.3"
            }
        }

        var tint: Color {
            switch self {
            case .pressures: .orange
            case .setup: .blue
            }
        }
    }

    private struct ExampleTemplate: Sendable {
        let key: String
        let kind: ExampleKind
    }

    private static let exampleTemplates: [ExampleTemplate] = [
        ExampleTemplate(key: "track.ai_note.example_pressures", kind: .pressures),
        ExampleTemplate(key: "track.ai_note.example_setup", kind: .setup)
    ]

    let pressureUnit: TrackEngine.PressureUnitPreference
    let aiService: any LocalAIServiceProviding
    let onApply: @MainActor (PaddockSessionAIPrefill) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var inputText: String = ""
    @State private var isAnalyzing = false
    @State private var activeAnalysisID: UUID?
    @State private var analysisTask: Task<Void, Never>?
    @State private var prefillPreview: PaddockSessionAIPrefill?
    @State private var errorMessage: String?

    /// Creates a paddock AI note parsing sheet formatting extracted pressures in `pressureUnit`.
    init(
        pressureUnit: TrackEngine.PressureUnitPreference,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        onApply: @escaping @MainActor (PaddockSessionAIPrefill) -> Void
    ) {
        self.pressureUnit = pressureUnit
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
            .navigationTitle(L10n.string("track.ai_note.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        cancelAnalysis()
                        dismiss()
                    }
                }
            }
            .onChange(of: inputText) { _, _ in
                cancelAnalysis()
                if errorMessage != nil {
                    errorMessage = nil
                }
                if prefillPreview != nil {
                    prefillPreview = nil
                }
            }
            .onDisappear {
                cancelAnalysis()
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

                    Text(L10n.string("track.ai_note.unavailable_hint", language: activeLanguage))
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
                L10n.string("track.ai_note.placeholder", language: activeLanguage),
                text: $inputText,
                axis: .vertical
            )
            .lineLimit(4...8)

            if !inputText.isEmpty {
                HStack {
                    Spacer()
                    Button(L10n.string("track.ai_note.clear", language: activeLanguage)) {
                        inputText = ""
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.string("track.ai_note.section.input", language: activeLanguage))
        } footer: {
            Text(L10n.string("track.ai_note.input_footer", language: activeLanguage))
        }
    }

    private var examplesSection: some View {
        Section(L10n.string("track.ai_note.examples_title", language: activeLanguage)) {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                ForEach(Self.exampleTemplates, id: \.key) { template in
                    let exampleText = L10n.string(template.key, language: activeLanguage)
                    Button {
                        inputText = exampleText
                    } label: {
                        HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                            Image(systemName: template.kind.systemImage)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(template.kind.tint)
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
                                .fill(template.kind.tint.opacity(0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                .strokeBorder(template.kind.tint.opacity(0.25), lineWidth: 1)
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
                            isAnalyzing ? "track.ai_note.analyzing" : "track.ai_note.analyze_button",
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
                    cancelAnalysis()
                    onApply(PaddockSessionAIPrefill(riderFeedback: trimmedInput))
                    dismiss()
                } label: {
                    Label(
                        L10n.string("track.ai_note.use_as_feedback", language: activeLanguage),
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

    private func previewSection(preview: PaddockSessionAIPrefill) -> some View {
        Section(L10n.string("track.ai_note.section.preview", language: activeLanguage)) {
            if let hotFrontBar = preview.frontPressureHotBar {
                LabeledContent(
                    L10n.string("track.ai_note.preview.hot_front", language: activeLanguage),
                    value: OverstintFormatters.pressure(
                        fromBar: hotFrontBar,
                        pressureUnit: pressureUnit,
                        locale: locale
                    )
                )
            }

            if let hotRearBar = preview.rearPressureHotBar {
                LabeledContent(
                    L10n.string("track.ai_note.preview.hot_rear", language: activeLanguage),
                    value: OverstintFormatters.pressure(
                        fromBar: hotRearBar,
                        pressureUnit: pressureUnit,
                        locale: locale
                    )
                )
            }

            if let returnFrontBar = preview.frontPressureReturnBar {
                LabeledContent(
                    L10n.string("track.ai_note.preview.return_front", language: activeLanguage),
                    value: OverstintFormatters.pressure(
                        fromBar: returnFrontBar,
                        pressureUnit: pressureUnit,
                        locale: locale
                    )
                )
            }

            if let returnRearBar = preview.rearPressureReturnBar {
                LabeledContent(
                    L10n.string("track.ai_note.preview.return_rear", language: activeLanguage),
                    value: OverstintFormatters.pressure(
                        fromBar: returnRearBar,
                        pressureUnit: pressureUnit,
                        locale: locale
                    )
                )
            }

            if let bestLapSeconds = preview.manualBestLapSeconds {
                LabeledContent(L10n.string("track.ai_note.preview.best_lap", language: activeLanguage)) {
                    Text(TrackEngine.formatLapTime(bestLapSeconds))
                        .font(.body.weight(.semibold).monospacedDigit())
                }
            }

            if let riderFeedback = preview.riderFeedback {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("track.ai_note.preview.rider_feedback", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(riderFeedback)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(5)
                }
            }

            if let setupDeltaNotes = preview.setupDeltaNotes {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("track.ai_note.preview.setup_deltas", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(setupDeltaNotes)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(5)
                }
            }

            Button {
                onApply(preview)
                dismiss()
            } label: {
                Label(
                    L10n.string("track.ai_note.apply_button", language: activeLanguage),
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

        let unitSnapshot = pressureUnit
        let languageSnapshot = activeLanguage

        analysisTask = Task {
            defer {
                if activeAnalysisID == runID {
                    isAnalyzing = false
                    analysisTask = nil
                }
            }

            do {
                let result = try await PaddockAssistantAI(aiService: aiService).parseSessionNote(
                    text: textSnapshot,
                    pressureUnit: unitSnapshot,
                    language: languageSnapshot
                )
                guard !Task.isCancelled, activeAnalysisID == runID else { return }
                prefillPreview = result
            } catch is CancellationError {
                return
            } catch let aiError as AIServiceError {
                guard !Task.isCancelled, activeAnalysisID == runID else { return }
                errorMessage = L10n.string(aiError.localizationKey, language: languageSnapshot)
            } catch {
                guard !Task.isCancelled, activeAnalysisID == runID else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func cancelAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        activeAnalysisID = nil
        isAnalyzing = false
    }
}
