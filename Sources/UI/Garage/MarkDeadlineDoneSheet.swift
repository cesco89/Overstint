import SwiftData
import SwiftUI

/// Sheet closing a recurring deadline ("Mark as Done / Paid / Renewed"): proposes the next
/// due date via BureaucracyEngine, allows a custom date, then saves and reschedules notifications.
struct MarkDeadlineDoneSheet: View {
    @Bindable var deadline: DocumentDeadline

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var completedOn: Date = .now
    @State private var useCustomDate: Bool = false
    @State private var customNextDueDate: Date = .now
    @State private var hasInitialized: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""
    @State private var saveSuccessToken: Int = 0

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var proposedNextDueDate: Date? {
        BureaucracyEngine.nextDueDateAfterCompletion(
            kind: deadline.kind,
            currentExpiryDate: deadline.expiryDate,
            completedOn: completedOn,
            recurrenceMonths: deadline.recurrenceMonths,
            calendar: calendar
        )
    }

    private var completedOnLabelKey: String {
        switch deadline.kind {
        case .bollo:
            "deadline.complete.paid_on"
        case .revisione, .assicurazione, .warrantyManufacturer, .warrantyExtended, .custom:
            "deadline.complete.completed_on"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.string("policy.section.details", language: activeLanguage)) {
                    Text(deadline.title)
                        .font(.headline)

                    LabeledContent(
                        L10n.string("policy.field.current_expiry", language: activeLanguage),
                        value: formattedDate(deadline.expiryDate)
                    )

                    if deadline.kind == .bollo {
                        Text(paymentDeadlineText(for: deadline.expiryDate))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    DatePicker(
                        L10n.string(completedOnLabelKey, language: activeLanguage),
                        selection: $completedOn,
                        in: ...Date.now,
                        displayedComponents: .date
                    )
                }

                Section(L10n.string("deadline.complete.next_due_section", language: activeLanguage)) {
                    if let proposed = proposedNextDueDate {
                        Text(formattedDate(proposed))
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)

                        if deadline.kind == .bollo {
                            Text(paymentDeadlineText(for: proposed))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(
                        L10n.string("deadline.complete.custom_toggle", language: activeLanguage),
                        isOn: $useCustomDate
                    )

                    if useCustomDate {
                        DatePicker(
                            L10n.string("deadline.complete.custom_date_label", language: activeLanguage),
                            selection: $customNextDueDate,
                            displayedComponents: .date
                        )
                    }
                }
            }
            .navigationTitle(L10n.string("deadline.complete.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("deadline.complete.confirm", language: activeLanguage)) {
                        confirm()
                    }
                    .fontWeight(.semibold)
                    .disabled(proposedNextDueDate == nil && !useCustomDate)
                }
            }
            .onAppear(perform: initializeIfNeeded)
            .onChange(of: useCustomDate) { _, isEnabled in
                if isEnabled {
                    customNextDueDate = proposedNextDueDate ?? deadline.expiryDate
                }
            }
            .alert(
                L10n.string("vehicle.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
        .sensoryFeedback(.success, trigger: saveSuccessToken)
    }

    // MARK: - Helpers & Actions

    private func initializeIfNeeded() {
        guard !hasInitialized else { return }
        hasInitialized = true

        completedOn = .now
        customNextDueDate = proposedNextDueDate ?? deadline.expiryDate
    }

    private func confirm() {
        let previousExpiryDate = deadline.expiryDate

        BureaucracyEngine.markCompleted(
            deadline: deadline,
            completedOn: completedOn,
            customNextDueDate: useCustomDate ? customNextDueDate : nil,
            calendar: calendar
        )

        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            saveSuccessToken += 1
            dismiss()
        } catch {
            deadline.expiryDate = previousExpiryDate
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }

    private func paymentDeadlineText(for dueDate: Date) -> String {
        RoadTaxDueText.payableUntil(
            BureaucracyEngine.roadTaxPaymentDeadline(dueDate: dueDate, calendar: calendar),
            locale: locale,
            language: activeLanguage
        )
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted)
                .locale(locale)
        )
    }
}
