import SwiftData
import SwiftUI

/// Interactive Pit Mode paddock checklist runner supporting `Track Ready` (`.preTrack`)
/// and `Back to Road` (`.postTrack`), lazy `PresetFactory` seeding, `>= 52pt` touch targets,
/// high-contrast Pit Mode styling, and prominent `Nm` torque spec badges.
/// Designed to be pushed inside `VehicleDetailView`'s `NavigationStack` (never creates an inner stack).
struct TrackChecklistView: View {
    @Bindable var vehicle: Vehicle
    let initialPhase: ChecklistPhase

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    @State private var selectedPhase: ChecklistPhase
    @State private var isPitMode: Bool = false
    @State private var checkHapticToken: Int = 0
    @State private var resetHapticToken: Int = 0
    @State private var isShowingAddItemSheet: Bool = false
    @State private var isShowingErrorAlert: Bool = false
    @State private var errorMessage: String = ""

    init(vehicle: Vehicle, initialPhase: ChecklistPhase = .preTrack) {
        self._vehicle = Bindable(wrappedValue: vehicle)
        self.initialPhase = initialPhase
        self._selectedPhase = State(initialValue: initialPhase)
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var activeChecklist: TrackChecklist? {
        vehicle.checklists.first { $0.phase == selectedPhase }
    }

    private var sortedItems: [ChecklistItem] {
        guard let activeChecklist else { return [] }
        return activeChecklist.items.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var checkedCount: Int {
        sortedItems.filter(\.isChecked).count
    }

    private var totalCount: Int {
        sortedItems.count
    }

    private var isAllReady: Bool {
        totalCount > 0 && checkedCount == totalCount
    }

    private var missingAnyPhase: Bool {
        let existing = Set(vehicle.checklists.map(\.phase))
        return !existing.contains(.preTrack) || !existing.contains(.postTrack)
    }

    var body: some View {
        List {
            headerSection
            checklistItemsSection
            actionsSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(isPitMode ? PitModeTokens.highContrastBackground : Color(uiColor: .systemGroupedBackground))
        .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : Color.primary)
        .preferredColorScheme(isPitMode ? .dark : nil)
        .toolbarColorScheme(isPitMode ? .dark : nil, for: .navigationBar)
        .navigationTitle(L10n.string("track.checklist.navigation_title", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isPitMode.toggle()
                    }
                } label: {
                    Label(
                        L10n.string(
                            isPitMode
                                ? "track.checklist.pit_mode.toggle_on"
                                : "track.checklist.pit_mode.toggle_off",
                            language: activeLanguage
                        ),
                        systemImage: isPitMode ? "bolt.circle.fill" : "bolt.circle"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isPitMode ? Color.yellow : Color.accentColor)
                }

                Button {
                    isShowingAddItemSheet = true
                } label: {
                    Label(
                        L10n.string("track.checklist.add_item", language: activeLanguage),
                        systemImage: "plus"
                    )
                }

                Menu {
                    Button {
                        seedMissingChecklistsIfNeeded(restoreEmptyActiveChecklist: true)
                    } label: {
                        Label(
                            L10n.string("track.checklist.restore_defaults", language: activeLanguage),
                            systemImage: "arrow.counterclockwise"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(L10n.string("track.checklist.more_actions", language: activeLanguage))
            }
        }
        .sheet(isPresented: $isShowingAddItemSheet) {
            NavigationStack {
                AddChecklistItemSheet(
                    vehicle: vehicle,
                    phase: selectedPhase
                ) {
                    resetHapticToken += 1
                }
            }
        }
        .onAppear {
            seedMissingChecklistsIfNeeded(restoreEmptyActiveChecklist: false)
        }
        .sensoryFeedback(.selection, trigger: checkHapticToken)
        .sensoryFeedback(.success, trigger: resetHapticToken)
        .alert(
            L10n.string("track.checklist.error_title", language: activeLanguage),
            isPresented: $isShowingErrorAlert
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: OverstintSpacing.md) {
                pitModeToggleCard
                phasePickerControl
                progressSummaryCard
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var pitModeToggleCard: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                isPitMode.toggle()
            }
        } label: {
            HStack(spacing: OverstintSpacing.md) {
                Image(systemName: isPitMode ? "bolt.shield.fill" : "bolt.shield")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(isPitMode ? .black : .purple)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        L10n.string(
                            isPitMode
                                ? "track.checklist.pit_mode.toggle_on"
                                : "track.checklist.pit_mode.toggle_off",
                            language: activeLanguage
                        )
                    )
                    .font(.headline.weight(.bold))
                    .foregroundStyle(isPitMode ? .black : .primary)

                    Text(L10n.string("track.checklist.pit_mode.banner_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(isPitMode ? Color.black.opacity(0.75) : .secondary)
                }

                Spacer()

                Image(systemName: isPitMode ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(isPitMode ? .black : .secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget, alignment: .leading)
            .padding(.horizontal, PitModeTokens.cardPadding)
            .padding(.vertical, OverstintSpacing.sm)
            .background(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(isPitMode ? Color.yellow : Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .strokeBorder(
                        isPitMode ? Color.white : Color.primary.opacity(0.10),
                        lineWidth: isPitMode ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var phasePickerControl: some View {
        Picker(
            L10n.string("track.checklist.phase_picker_label", language: activeLanguage),
            selection: $selectedPhase
        ) {
            ForEach(ChecklistPhase.allCases, id: \.self) { phase in
                Text(L10n.string(phase.localizationKey, language: activeLanguage))
                    .tag(phase)
            }
        }
        .pickerStyle(.segmented)
        .tint(isPitMode ? .white : .purple)
    }

    @ViewBuilder
    private var progressSummaryCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("track.checklist.progress_title", language: activeLanguage))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isPitMode ? Color.white.opacity(0.75) : .secondary)

                    Text("\(checkedCount) / \(totalCount)")
                        .font(
                            .system(
                                size: isPitMode ? PitModeTokens.statFontSize : 24,
                                weight: .bold,
                                design: .rounded
                            )
                            .monospacedDigit()
                        )
                        .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : .primary)
                }

                Spacer()

                if isAllReady {
                    OverstintPillBadge(
                        titleKey: "track.checklist.all_ready",
                        systemImage: "checkmark.seal.fill",
                        tint: isPitMode ? .mint : .green
                    )
                }

                Button {
                    resetAllItems()
                } label: {
                    Label(
                        L10n.string("track.checklist.reset_all", language: activeLanguage),
                        systemImage: "arrow.counterclockwise"
                    )
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, OverstintSpacing.md)
                    .padding(.vertical, OverstintSpacing.sm)
                    .frame(minHeight: isPitMode ? PitModeTokens.minTouchTarget : 38)
                    .background(
                        Capsule()
                            .fill(
                                isPitMode
                                    ? Color.white.opacity(checkedCount > 0 ? 0.16 : 0.06)
                                    : Color.secondary.opacity(0.14)
                            )
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isPitMode ? Color.white.opacity(0.35) : Color.clear,
                                lineWidth: 1
                            )
                    )
                    .foregroundStyle(
                        checkedCount > 0
                            ? (isPitMode ? PitModeTokens.highContrastForeground : Color.primary)
                            : Color.secondary
                    )
                }
                .buttonStyle(.plain)
                .disabled(checkedCount == 0)
            }

            ProgressView(
                value: Double(checkedCount),
                total: Double(max(1, totalCount))
            )
            .tint(isAllReady ? .green : (isPitMode ? .yellow : .purple))
            .scaleEffect(x: 1, y: isPitMode ? 1.5 : 1.15, anchor: .center)
        }
        .padding(PitModeTokens.cardPadding)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    @ViewBuilder
    private var checklistItemsSection: some View {
        Section {
            if let activeChecklist, !sortedItems.isEmpty {
                ForEach(sortedItems, id: \.id) { item in
                    checklistRow(item, in: activeChecklist)
                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                deleteItem(item, from: activeChecklist)
                            } label: {
                                Label(
                                    L10n.string("common.delete", language: activeLanguage),
                                    systemImage: "trash"
                                )
                            }
                        }
                        .contextMenu {
                            Button {
                                toggleItem(item)
                            } label: {
                                Label(
                                    item.title,
                                    systemImage: item.isChecked ? "circle" : "checkmark.circle"
                                )
                            }

                            Divider()

                            Button(role: .destructive) {
                                deleteItem(item, from: activeChecklist)
                            } label: {
                                Label(
                                    L10n.string("common.delete", language: activeLanguage),
                                    systemImage: "trash"
                                )
                            }
                        }
                }
            } else {
                emptyChecklistCard
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }

    @ViewBuilder
    private func checklistRow(_ item: ChecklistItem, in checklist: TrackChecklist) -> some View {
        let torque = normalizedNonEmpty(item.torqueSpecNm)

        Button {
            toggleItem(item)
        } label: {
            HStack(alignment: .center, spacing: OverstintSpacing.md) {
                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(checkmarkColor(isChecked: item.isChecked))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(item.title)
                        .font(isPitMode ? .title3.weight(.semibold) : .body.weight(.semibold))
                        .foregroundStyle(titleColor(isChecked: item.isChecked))
                        .strikethrough(item.isChecked && !isPitMode, color: .secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let torque {
                        torqueBadge(torque)
                    }
                }
            }
            .padding(PitModeTokens.cardPadding)
            .frame(
                maxWidth: .infinity,
                minHeight: isPitMode ? PitModeTokens.minTouchTarget : 52,
                alignment: .leading
            )
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(rowBackgroundColor(isChecked: item.isChecked))
            )
            .overlay(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .strokeBorder(rowBorderColor(isChecked: item.isChecked), lineWidth: isPitMode ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.isChecked ? [.isSelected] : [])
        .accessibilityHint(L10n.string("accessibility.hint.toggle_checklist_item", language: activeLanguage))
    }

    @ViewBuilder
    private func torqueBadge(_ torque: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "wrench.adjustable.fill")
                .font(isPitMode ? .subheadline.weight(.bold) : .caption.weight(.bold))
                .accessibilityHidden(true)

            Text(torque)
                .font(
                    (isPitMode ? Font.subheadline : Font.caption)
                        .weight(.bold)
                        .monospaced()
                )
        }
        .foregroundStyle(isPitMode ? Color.black : Color.orange)
        .padding(.horizontal, 10)
        .padding(.vertical, isPitMode ? 6 : 4)
        .background(
            Capsule()
                .fill(isPitMode ? Color.yellow : Color.orange.opacity(0.16))
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    isPitMode ? Color.white : Color.orange.opacity(0.45),
                    lineWidth: isPitMode ? 1.5 : 1
                )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            L10n.format("track.checklist.torque_accessibility_format", language: activeLanguage, torque)
        )
    }

    @ViewBuilder
    private var emptyChecklistCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("track.checklist.empty_title", language: activeLanguage),
                systemImage: "checklist"
            )
            .font(.headline)
            .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : .primary)

            Text(L10n.string("track.checklist.empty_subtitle", language: activeLanguage))
                .font(.subheadline)
                .foregroundStyle(isPitMode ? Color.white.opacity(0.75) : .secondary)

            Button {
                seedMissingChecklistsIfNeeded(restoreEmptyActiveChecklist: true)
            } label: {
                Label(
                    L10n.string("track.checklist.restore_defaults", language: activeLanguage),
                    systemImage: "arrow.counterclockwise.circle.fill"
                )
                .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        }
        .padding(PitModeTokens.cardPadding)
        .background(cardBackground)
        .overlay(cardBorder)
    }

    @ViewBuilder
    private var actionsSection: some View {
        Section {
            VStack(spacing: OverstintSpacing.sm) {
                Button {
                    isShowingAddItemSheet = true
                } label: {
                    Label(
                        L10n.string("track.checklist.add_item", language: activeLanguage),
                        systemImage: "plus.circle.fill"
                    )
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: PitModeTokens.minTouchTarget)
                    .background(
                        RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                            .fill(isPitMode ? Color.white.opacity(0.12) : Color.accentColor.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                            .strokeBorder(
                                isPitMode ? Color.white.opacity(0.45) : Color.accentColor.opacity(0.35),
                                lineWidth: isPitMode ? 1.5 : 1
                            )
                    )
                    .foregroundStyle(isPitMode ? PitModeTokens.highContrastForeground : Color.accentColor)
                }
                .buttonStyle(.plain)

                if missingAnyPhase {
                    Button {
                        seedMissingChecklistsIfNeeded(restoreEmptyActiveChecklist: true)
                    } label: {
                        Label(
                            L10n.string("track.checklist.restore_defaults", language: activeLanguage),
                            systemImage: "arrow.counterclockwise"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(isPitMode ? .white : .purple)
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 24, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: - Styling Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: OverstintSpacing.cardCornerRadius, style: .continuous)
            .fill(
                isPitMode
                    ? PitModeTokens.highContrastBackground
                    : Color(uiColor: .secondarySystemGroupedBackground)
            )
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: OverstintSpacing.cardCornerRadius, style: .continuous)
            .strokeBorder(
                isPitMode ? Color.white.opacity(0.35) : Color.primary.opacity(0.08),
                lineWidth: isPitMode ? 1.5 : 1
            )
    }

    private func checkmarkColor(isChecked: Bool) -> Color {
        if isChecked {
            return isPitMode ? .mint : .green
        }
        return isPitMode ? Color.white.opacity(0.75) : .secondary
    }

    private func titleColor(isChecked: Bool) -> Color {
        if isPitMode {
            return isChecked ? Color.white.opacity(0.70) : PitModeTokens.highContrastForeground
        }
        return isChecked ? .secondary : .primary
    }

    private func rowBackgroundColor(isChecked: Bool) -> Color {
        if isPitMode {
            return isChecked ? Color.white.opacity(0.08) : PitModeTokens.highContrastBackground
        }
        return Color(uiColor: .secondarySystemGroupedBackground)
    }

    private func rowBorderColor(isChecked: Bool) -> Color {
        if isPitMode {
            return isChecked ? Color.mint.opacity(0.65) : Color.white.opacity(0.35)
        }
        return isChecked ? Color.green.opacity(0.35) : Color.primary.opacity(0.08)
    }

    // MARK: - Domain & Persistence Actions

    private func seedMissingChecklistsIfNeeded(restoreEmptyActiveChecklist: Bool) {
        let existingPhases = Set(vehicle.checklists.map(\.phase))
        let needsMissingPhase = !existingPhases.contains(.preTrack) || !existingPhases.contains(.postTrack)
        let activeNeedsItems = restoreEmptyActiveChecklist && (activeChecklist?.items.isEmpty ?? false)

        guard needsMissingPhase || activeNeedsItems else { return }

        let effectiveMode: TrackUsageMode = vehicle.trackUsageMode == .roadOnly
            ? .mixedRoadAndTrack
            : vehicle.trackUsageMode
        let presets = PresetFactory.makePresets(
            vehicleType: vehicle.type,
            trackUsageMode: effectiveMode,
            usageUnit: vehicle.usageUnit,
            language: activeLanguage
        ).checklists

        for checklistPreset in presets {
            if let existing = vehicle.checklists.first(where: { $0.phase == checklistPreset.phase }) {
                if restoreEmptyActiveChecklist,
                   existing.phase == selectedPhase,
                   existing.items.isEmpty {
                    for itemPreset in checklistPreset.items {
                        let item = ChecklistItem(
                            checklist: existing,
                            title: itemPreset.localizedTitle,
                            torqueSpecNm: itemPreset.torqueSpecNm,
                            isChecked: false,
                            sortOrder: itemPreset.sortOrder
                        )
                        modelContext.insert(item)
                        existing.items.append(item)
                    }
                }
            } else {
                let checklist = TrackChecklist(
                    vehicle: vehicle,
                    title: checklistPreset.localizedTitle,
                    phase: checklistPreset.phase
                )
                modelContext.insert(checklist)
                for itemPreset in checklistPreset.items {
                    let item = ChecklistItem(
                        checklist: checklist,
                        title: itemPreset.localizedTitle,
                        torqueSpecNm: itemPreset.torqueSpecNm,
                        isChecked: false,
                        sortOrder: itemPreset.sortOrder
                    )
                    modelContext.insert(item)
                    checklist.items.append(item)
                }
                vehicle.checklists.append(checklist)
            }
        }

        persistChanges()
    }

    private func toggleItem(_ item: ChecklistItem) {
        item.isChecked.toggle()
        checkHapticToken += 1
        persistChanges()
    }

    private func resetAllItems() {
        guard let activeChecklist else { return }
        for item in activeChecklist.items {
            item.isChecked = false
        }
        resetHapticToken += 1
        persistChanges()
    }

    private func deleteItem(_ item: ChecklistItem, from checklist: TrackChecklist) {
        checklist.items.removeAll { $0.id == item.id }
        modelContext.delete(item)
        persistChanges()
    }

    private func persistChanges() {
        do {
            try modelContext.save()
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
}

// MARK: - Add Checklist Item Sheet

private struct AddChecklistItemSheet: View {
    @Bindable var vehicle: Vehicle
    let phase: ChecklistPhase
    let onSaved: @MainActor () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var title: String = ""
    @State private var torqueSpecRaw: String = ""
    @State private var isShowingErrorAlert: Bool = false
    @State private var errorMessage: String = ""

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("track.checklist.add_sheet.title_label", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField(
                        L10n.string("track.checklist.add_sheet.title_placeholder", language: activeLanguage),
                        text: $title
                    )
                }

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("track.checklist.add_sheet.torque_label", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField(
                        L10n.string("track.checklist.add_sheet.torque_placeholder", language: activeLanguage),
                        text: $torqueSpecRaw
                    )
                }
            } header: {
                Text(L10n.string("track.checklist.add_sheet.item_section", language: activeLanguage))
            } footer: {
                Text(L10n.string("track.checklist.add_sheet.torque_hint", language: activeLanguage))
            }
        }
        .navigationTitle(L10n.string("track.checklist.add_sheet.title", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.cancel", language: activeLanguage)) {
                    dismiss()
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.string("common.save", language: activeLanguage)) {
                    saveNewItem()
                }
                .fontWeight(.semibold)
                .disabled(!canSave)
            }
        }
        .alert(
            L10n.string("track.checklist.error_title", language: activeLanguage),
            isPresented: $isShowingErrorAlert
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private func saveNewItem() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let targetChecklist: TrackChecklist
        if let existing = vehicle.checklists.first(where: { $0.phase == phase }) {
            targetChecklist = existing
        } else {
            let created = TrackChecklist(
                vehicle: vehicle,
                title: L10n.string(phase.localizationKey, language: activeLanguage),
                phase: phase
            )
            modelContext.insert(created)
            vehicle.checklists.append(created)
            targetChecklist = created
        }

        let nextSortOrder = (targetChecklist.items.map(\.sortOrder).max() ?? -1) + 1
        let item = ChecklistItem(
            checklist: targetChecklist,
            title: trimmedTitle,
            torqueSpecNm: Self.normalizedTorqueSpec(torqueSpecRaw),
            isChecked: false,
            sortOrder: nextSortOrder
        )
        modelContext.insert(item)
        targetChecklist.items.append(item)

        do {
            try modelContext.save()
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private static func normalizedTorqueSpec(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.range(of: #"^\d+(?:[.,]\d+)?$"#, options: .regularExpression) != nil {
            return "\(trimmed) Nm"
        }
        return trimmed
    }
}
