import SwiftData
import SwiftUI

/// Confirm-first review of inspection and road tax after the registration date changes.
/// Existing deadlines are updated only for the switches the user turns on (default off).
struct RegistrationDeadlinesReviewSheet: View {
    @Bindable var vehicle: Vehicle

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var inspectionChoice: BureaucracyEngine.PastDueChoice?
    @State private var inspectionCompletionDate: Date = .now
    @State private var roadTaxChoice: BureaucracyEngine.PastDueChoice?
    @State private var applyInspection: Bool = false
    @State private var applyRoadTax: Bool = false
    @State private var hasInitialized: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var inspectionSchedule: BureaucracyEngine.ScheduledDueDate? {
        vehicle.registrationDate.map {
            BureaucracyEngine.inspectionSchedule(registrationDate: $0, calendar: calendar)
        }
    }

    private var roadTaxSchedule: BureaucracyEngine.ScheduledDueDate? {
        vehicle.registrationDate.map {
            BureaucracyEngine.roadTaxSchedule(registrationDate: $0, calendar: calendar)
        }
    }

    private var proposedInspectionDate: Date? {
        inspectionSchedule.map {
            BureaucracyEngine.resolveDueDate(
                kind: .revisione,
                schedule: $0,
                choice: inspectionChoice,
                completionDate: inspectionCompletionDate,
                calendar: calendar
            )
        }
    }

    private var proposedRoadTaxDate: Date? {
        roadTaxSchedule.map {
            BureaucracyEngine.resolveDueDate(
                kind: .bollo,
                schedule: $0,
                choice: roadTaxChoice,
                completionDate: $0.date,
                calendar: calendar
            )
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if vehicle.registrationDate != nil {
                    inspectionSection
                    roadTaxSection
                }

                Section {
                    EmptyView()
                } footer: {
                    Text(L10n.string("vehicle.registration_review.footer", language: activeLanguage))
                }
            }
            .navigationTitle(L10n.string("vehicle.registration_review.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        applyChanges()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear(perform: initializeIfNeeded)
            .alert(
                L10n.string("vehicle.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
    }

    // MARK: - Sections

    private var inspectionSection: some View {
        let existing = existingDeadline(of: .revisione)

        return Section(L10n.string("enum.deadline_kind.revisione", language: activeLanguage)) {
            dateRows(kind: .revisione, existing: existing, proposed: proposedInspectionDate)

            if let registration = vehicle.registrationDate,
               let schedule = inspectionSchedule,
               let proposed = proposedInspectionDate,
               schedule.isPastDue {
                PastDueQuestionView(
                    kind: .revisione,
                    pastDueDate: schedule.date,
                    choice: $inspectionChoice,
                    completionDate: $inspectionCompletionDate,
                    completionRange: registration...max(registration, Date.now),
                    resultingDate: proposed
                )
            }

            Toggle(
                L10n.string(
                    existing == nil
                        ? "vehicle.registration_review.add_toggle"
                        : "vehicle.registration_review.apply_toggle",
                    language: activeLanguage
                ),
                isOn: $applyInspection
            )
        }
    }

    private var roadTaxSection: some View {
        let existing = existingDeadline(of: .bollo)

        return Section(L10n.string("enum.deadline_kind.bollo", language: activeLanguage)) {
            dateRows(kind: .bollo, existing: existing, proposed: proposedRoadTaxDate)

            if let schedule = roadTaxSchedule,
               let proposed = proposedRoadTaxDate,
               schedule.isPastDue {
                PastDueQuestionView(
                    kind: .bollo,
                    pastDueDate: schedule.date,
                    choice: $roadTaxChoice,
                    completionDate: .constant(schedule.date),
                    completionRange: schedule.date...schedule.date,
                    resultingDate: proposed
                )
            }

            Toggle(
                L10n.string(
                    existing == nil
                        ? "vehicle.registration_review.add_toggle"
                        : "vehicle.registration_review.apply_toggle",
                    language: activeLanguage
                ),
                isOn: $applyRoadTax
            )
        }
    }

    @ViewBuilder
    private func dateRows(kind: DeadlineKind, existing: DocumentDeadline?, proposed: Date?) -> some View {
        LabeledContent(
            L10n.string("vehicle.registration_review.current_date", language: activeLanguage),
            value: existing.map { formattedDate($0.expiryDate) }
                ?? L10n.string("vehicle.registration_review.none", language: activeLanguage)
        )

        if let proposed {
            LabeledContent(
                L10n.string("vehicle.registration_review.proposed_date", language: activeLanguage),
                value: formattedDate(proposed)
            )

            if kind == .bollo {
                Text(RoadTaxDueText.payableUntil(
                    BureaucracyEngine.roadTaxPaymentDeadline(dueDate: proposed, calendar: calendar),
                    locale: locale,
                    language: activeLanguage
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers & Actions

    /// The vehicle's inspection / road tax entry. One per kind (Plan 1.15 merge); if an old
    /// duplicate is still present, the latest expiry is the one that stays after the merge.
    private func existingDeadline(of kind: DeadlineKind) -> DocumentDeadline? {
        vehicle.deadlines
            .filter { $0.kind == kind }
            .max { lhs, rhs in lhs.expiryDate < rhs.expiryDate }
    }

    private func initializeIfNeeded() {
        guard !hasInitialized else { return }
        hasInitialized = true
        inspectionCompletionDate = inspectionSchedule?.date ?? .now
    }

    private func applyChanges() {
        guard applyInspection || applyRoadTax else {
            dismiss()
            return
        }

        var previousExpiryDates: [(deadline: DocumentDeadline, expiryDate: Date)] = []
        var insertedDeadlines: [DocumentDeadline] = []

        if applyInspection,
           let registration = vehicle.registrationDate,
           let date = proposedInspectionDate {
            if let existing = existingDeadline(of: .revisione) {
                previousExpiryDates.append((deadline: existing, expiryDate: existing.expiryDate))
                existing.expiryDate = date
            } else {
                var draft = BureaucracyEngine.inspectionDraft(
                    registrationDate: registration,
                    language: activeLanguage
                )
                draft.expiryDate = date
                let deadline = BureaucracyEngine.makeDeadline(from: draft, vehicle: vehicle)
                vehicle.deadlines.append(deadline)
                insertedDeadlines.append(deadline)
            }
        }

        if applyRoadTax, let date = proposedRoadTaxDate {
            if let existing = existingDeadline(of: .bollo) {
                previousExpiryDates.append((deadline: existing, expiryDate: existing.expiryDate))
                existing.expiryDate = date
            } else {
                let deadline = BureaucracyEngine.makeDeadline(
                    from: BureaucracyEngine.roadTaxDraft(expiryDate: date, language: activeLanguage),
                    vehicle: vehicle
                )
                vehicle.deadlines.append(deadline)
                insertedDeadlines.append(deadline)
            }
        }

        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            dismiss()
        } catch {
            for entry in previousExpiryDates {
                entry.deadline.expiryDate = entry.expiryDate
            }
            for deadline in insertedDeadlines {
                vehicle.deadlines.removeAll { $0.id == deadline.id }
                modelContext.delete(deadline)
            }
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted)
                .locale(locale)
        )
    }
}
