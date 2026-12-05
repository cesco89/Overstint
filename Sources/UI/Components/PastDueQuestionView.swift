import SwiftUI

/// Inline question shown when a computed inspection / road tax due date is already past.
/// Never blocks saving: with no answer, the past date is kept and shown as overdue.
struct PastDueQuestionView: View {
    let kind: DeadlineKind                 // .revisione or .bollo
    let pastDueDate: Date
    @Binding var choice: BureaucracyEngine.PastDueChoice?
    @Binding var completionDate: Date      // used only for .revisione
    let completionRange: ClosedRange<Date>
    let resultingDate: Date
    var referenceDate: Date = .now

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var questionText: String {
        L10n.format(
            kind == .bollo ? "deadline.past_due.question_road_tax" : "deadline.past_due.question_inspection",
            language: activeLanguage,
            formattedDate(pastDueDate)
        )
    }

    private var isResultOverdue: Bool {
        BureaucracyEngine.scheduleForDueDate(
            kind: kind,
            dueDate: resultingDate,
            referenceDate: referenceDate,
            calendar: calendar
        ).isPastDue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Label {
                Text(questionText)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .font(.subheadline.weight(.semibold))

            Picker(questionText, selection: $choice) {
                Text(L10n.string(
                    kind == .bollo ? "deadline.past_due.answer_paid" : "deadline.past_due.answer_done",
                    language: activeLanguage
                ))
                .tag(BureaucracyEngine.PastDueChoice?.some(.done))

                Text(L10n.string("deadline.past_due.answer_not_done", language: activeLanguage))
                    .tag(BureaucracyEngine.PastDueChoice?.some(.notDone))
            }
            .pickerStyle(.segmented)

            if choice == .done && kind == .revisione {
                DatePicker(
                    L10n.string("deadline.past_due.done_on", language: activeLanguage),
                    selection: $completionDate,
                    in: completionRange,
                    displayedComponents: .date
                )
                .font(.subheadline)
            }

            Text(L10n.format(
                "deadline.past_due.next_due_format",
                language: activeLanguage,
                formattedDate(resultingDate)
            ))
            .font(.caption.weight(.semibold))

            if kind == .bollo {
                Text(RoadTaxDueText.payableUntil(
                    BureaucracyEngine.roadTaxPaymentDeadline(dueDate: resultingDate, calendar: calendar),
                    locale: locale,
                    language: activeLanguage
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if isResultOverdue {
                if choice == .done {
                    Text(L10n.string("deadline.past_due.still_overdue_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Text(L10n.string("deadline.past_due.overdue_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }
}
