import SwiftUI

/// The user's answer on `DocumentReadReviewSheet`.
enum DocumentReviewDecision: Sendable, Equatable {
    /// Attach the document and save the values read (the current document goes to the history).
    case applyValues
    /// Attach the document, keep the saved values (the current document goes to the history).
    case attachOnly
    /// Older document: keep the saved values and attachment, add the document to the history.
    case archiveOnly
}

/// Documents Wallet confirmation: shows what was read from a document before anything is saved.
struct DocumentReadReviewSheet: View {
    let deadline: DocumentDeadline
    let fill: DeadlineDocumentFill
    let onDecision: @MainActor (DocumentReviewDecision) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var orderedFields: [DeadlineDocumentField] {
        DeadlineDocumentField.allCases.filter { fill.filledFields.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DocumentReadFeedbackView(
                        feedback: DocumentReadFeedback(fill: fill),
                        locale: locale,
                        language: activeLanguage
                    )
                }

                if !orderedFields.isEmpty {
                    Section(L10n.string("documents.review.section_values", language: activeLanguage)) {
                        ForEach(orderedFields, id: \.self) { field in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(label(for: field))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(newValue(for: field))
                                    .font(.body.weight(.semibold))
                                Text(
                                    L10n.format(
                                        "documents.review.current_value_format",
                                        language: activeLanguage,
                                        currentValue(for: field)
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if fill.isOlderThanRecorded {
                    Section(L10n.string("documents.read.older.title", language: activeLanguage)) {
                        Text(
                            DocumentReadText.olderMessage(
                                documentDate: fill.documentDate ?? deadline.expiryDate,
                                recordedDate: deadline.expiryDate,
                                locale: locale,
                                language: activeLanguage
                            )
                        )
                        .font(.callout)
                    }
                }

                Section {
                    if fill.isOlderThanRecorded {
                        Button(L10n.string("documents.read.older.overwrite", language: activeLanguage)) {
                            decide(.applyValues)
                        }
                        Button(L10n.string("documents.read.older.archive_only", language: activeLanguage)) {
                            decide(.archiveOnly)
                        }
                    } else {
                        if !orderedFields.isEmpty {
                            Button(L10n.string("common.save", language: activeLanguage)) {
                                decide(.applyValues)
                            }
                            .fontWeight(.semibold)
                        }
                        Button(L10n.string("documents.review.attach_only", language: activeLanguage)) {
                            decide(.attachOnly)
                        }
                    }
                }
            }
            .navigationTitle(L10n.string("documents.review.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func decide(_ decision: DocumentReviewDecision) {
        onDecision(decision)
        dismiss()
    }

    private func label(for field: DeadlineDocumentField) -> String {
        switch field {
        case .expiryDate:
            return L10n.string("vehicle.deadline_add.expiry_date", language: activeLanguage)
        case .cost:
            return L10n.string("vehicle.deadline_add.cost", language: activeLanguage)
        case .provider:
            return L10n.string("vehicle.deadline_add.provider", language: activeLanguage)
        case .policyNumber:
            return L10n.string("vehicle.deadline_add.policy_number", language: activeLanguage)
        case .notes:
            return L10n.string("vehicle.deadline_add.notes", language: activeLanguage)
        }
    }

    private func newValue(for field: DeadlineDocumentField) -> String {
        switch field {
        case .expiryDate:
            return formattedDate(fill.values.expiryDate)
        case .cost:
            return formattedCost(fill.values.cost)
        case .provider:
            return displayText(fill.values.providerName)
        case .policyNumber:
            return displayText(fill.values.policyNumber)
        case .notes:
            return displayText(fill.values.notes)
        }
    }

    private func currentValue(for field: DeadlineDocumentField) -> String {
        switch field {
        case .expiryDate:
            return formattedDate(deadline.expiryDate)
        case .cost:
            return formattedCost(deadline.estimatedCost)
        case .provider:
            return displayText(deadline.providerName)
        case .policyNumber:
            return displayText(deadline.policyOrContractNumber)
        case .notes:
            return displayText(deadline.notes)
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    private func formattedCost(_ cost: Double?) -> String {
        guard let cost, cost > 0 else {
            return L10n.string("documents.review.empty_value", language: activeLanguage)
        }
        let code = (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
        return cost.formatted(.currency(code: code).locale(locale))
    }

    private func displayText(_ text: String?) -> String {
        AIParsingHelpers.sanitizedOptionalText(text)
            ?? L10n.string("documents.review.empty_value", language: activeLanguage)
    }
}
