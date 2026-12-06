import SwiftData
import SwiftUI

/// Manual correction of the current wear of an existing component: used amount, last service date and heat
/// cycles. Saving never creates a service history entry.
struct ComponentWearEditSheet: View {
    let vehicle: Vehicle
    let component: MaintenanceComponent

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var usedText: String = ""
    @State private var lastServiceDate: Date = .now
    @State private var heatCycles: Int = 0
    @State private var didLoad: Bool = false
    @State private var initialUsedText: String = ""
    @State private var initialDate: Date = .now
    @State private var initialHeatCycles: Int = 0
    @State private var isShowingSaveError: Bool = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var showsUsage: Bool { component.triggerMode != .timeOnly }
    private var showsDate: Bool { component.triggerMode != .usageOnly }
    private var showsHeatCycles: Bool { component.maxHeatCycles != nil }

    private var currentEffectiveUsage: Double {
        WearEngine.evaluate(
            component: component,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit
        ).effectiveUsage
    }

    private var parsedUsed: Double? {
        let trimmed = usedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = NumberFieldText.parse(trimmed, language: activeLanguage),
              value.isFinite, value >= 0 else {
            return nil
        }
        return value
    }

    private var resolvedUsed: Double {
        showsUsage ? (parsedUsed ?? 0) : currentEffectiveUsage
    }

    private var resolvedLastServiceDate: Date {
        showsDate ? lastServiceDate : component.lastResetDate
    }

    private var previewEvaluation: WearEvaluation {
        let state = ComponentWearBaseline.state(
            used: resolvedUsed,
            lastServiceDate: resolvedLastServiceDate,
            currentCounter: vehicle.currentCounter,
            isPaused: component.isPaused,
            existingTrackBonus: component.trackWearBonusUsage
        )
        let input = ComponentWearBaseline.wearInput(
            state: state,
            currentCounter: vehicle.currentCounter,
            triggerMode: component.triggerMode,
            usageInterval: component.usageInterval,
            timeIntervalMonths: component.timeIntervalMonths,
            isPaused: component.isPaused,
            maxHeatCycles: component.maxHeatCycles,
            currentHeatCycles: heatCycles,
            warningThresholdPct: component.warningThresholdPct,
            usageUnit: vehicle.usageUnit
        )
        return WearEngine.evaluate(input)
    }

    private var hasChanges: Bool {
        usedText != initialUsedText || lastServiceDate != initialDate || heatCycles != initialHeatCycles
    }

    private var canSave: Bool {
        !showsUsage || parsedUsed != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if showsUsage {
                        HStack(spacing: OverstintSpacing.sm) {
                            Text(L10n.string("component.status.effective_usage", language: activeLanguage))
                            Spacer()
                            TextField("0", text: $usedText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                            Text(L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if showsDate {
                        DatePicker(
                            L10n.string("component.status.last_reset", language: activeLanguage),
                            selection: $lastServiceDate,
                            in: ...Date.now,
                            displayedComponents: .date
                        )
                    }

                    if showsHeatCycles {
                        Stepper(value: $heatCycles, in: 0...500) {
                            HStack {
                                Text(L10n.string("component.track.current_heat_cycles", language: activeLanguage))
                                Spacer()
                                Text(
                                    L10n.format(
                                        "component.track.heat_cycles_count_format",
                                        language: activeLanguage,
                                        Int64(heatCycles)
                                    )
                                )
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }
                        }
                    }

                    let evaluation = previewEvaluation
                    let percentText = max(0, evaluation.criticalIndex).formatted(
                        .percent.precision(.fractionLength(0)).locale(locale)
                    )
                    HStack {
                        Text(
                            L10n.format(
                                "component.wear.preview_format",
                                language: activeLanguage,
                                percentText
                            )
                        )
                        Spacer()
                        StatusBadge(status: evaluation.status, prefixLabel: component.name)
                    }
                } header: {
                    Text(L10n.string("component.wear.state_section", language: activeLanguage))
                } footer: {
                    Text(L10n.string("component.wear.correction_footer", language: activeLanguage))
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .navigationTitle(L10n.string("component.wear.sheet_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .onAppear(perform: loadIfNeeded)
            .alert(
                L10n.string("component.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(L10n.string("component.save_error.message", language: activeLanguage))
            }
        }
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        usedText = NumberFieldText.format(max(0, currentEffectiveUsage), language: activeLanguage)
        lastServiceDate = component.lastResetDate
        heatCycles = max(0, component.currentHeatCycles)
        initialUsedText = usedText
        initialDate = lastServiceDate
        initialHeatCycles = heatCycles
        didLoad = true
    }

    private func save() {
        ComponentWearBaseline.applyCorrection(
            used: resolvedUsed,
            lastServiceDate: resolvedLastServiceDate,
            currentHeatCycles: showsHeatCycles ? heatCycles : nil,
            to: component,
            currentCounter: vehicle.currentCounter
        )
        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            dismiss()
        } catch {
            isShowingSaveError = true
        }
    }
}
