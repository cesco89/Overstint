import Foundation

/// A deadline form field that a read document can fill.
enum DeadlineDocumentField: String, Sendable, Hashable, CaseIterable {
    case expiryDate
    case cost
    case provider
    case policyNumber
    case notes
}

/// The values of a deadline form when a document has been read.
struct DeadlineFormValues: Sendable, Equatable {
    var expiryDate: Date
    var cost: Double?
    var providerName: String
    var policyNumber: String
    var notes: String
}

/// What a read document changes in a deadline form. Pure value: callers decide what to show and save.
struct DeadlineDocumentFill: Sendable, Equatable {
    /// Form values after filling (unchanged fields keep the form's values).
    var values: DeadlineFormValues
    /// Fields changed by the document (to highlight).
    var filledFields: Set<DeadlineDocumentField>
    /// False when the document gave no usable value ("fill in manually").
    var foundAnything: Bool
    /// True when the document is older than the saved deadline: the UI must ask overwrite or only archive.
    var isOlderThanRecorded: Bool
    /// Date the document refers to (insurance: contract expiry; road tax: settled due date). Used when archiving only.
    var documentDate: Date?
    /// Amount on the document. Used when archiving only.
    var documentCost: Double?
    /// Road tax receipt placed on the due chain (settled due date and proposed next due date).
    var roadTaxOutcome: BureaucracyEngine.RoadTaxReceiptOutcome?
    /// Road tax receipt read, but no registration date and no saved entry: the due date was not touched.
    var roadTaxDueMonthUnknown: Bool
}

/// Single rule for applying a read insurance / road tax document to a deadline form
/// (Add Vehicle wizard, Add/Edit Deadline sheet, Documents Wallet).
enum DeadlineDocumentApplier: Sendable {
    /// - Parameters:
    ///   - userEdited: fields the user typed in this form session; never overwritten.
    ///   - recordedExpiryDate: the saved deadline's expiry (nil for a new deadline or the wizard).
    ///   - registrationDate: the vehicle's first registration date (road tax due month), if known.
    static func fill(
        parsed: ParsedDeadlineDocument?,
        kind: DeadlineKind,
        form: DeadlineFormValues,
        userEdited: Set<DeadlineDocumentField>,
        recordedExpiryDate: Date?,
        registrationDate: Date?,
        language: AppLanguage,
        calendar: Calendar = .current
    ) -> DeadlineDocumentFill {
        var result = DeadlineDocumentFill(
            values: form,
            filledFields: [],
            foundAnything: false,
            isOlderThanRecorded: false,
            documentDate: nil,
            documentCost: nil,
            roadTaxOutcome: nil,
            roadTaxDueMonthUnknown: false
        )
        guard let parsed else { return result }
        let cost = parsed.cost.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        result.documentCost = cost

        switch kind {
        case .assicurazione:
            let provider = AIParsingHelpers.sanitizedOptionalText(parsed.providerName)
            let policy = AIParsingHelpers.sanitizedOptionalText(parsed.policyOrContractNumber)
            let intermediary = AIParsingHelpers.sanitizedOptionalText(parsed.intermediaryName)
            result.foundAnything = parsed.expiryDate != nil || cost != nil || provider != nil
                || policy != nil || intermediary != nil || parsed.paymentDate != nil
            if let expiry = parsed.expiryDate {
                result.documentDate = expiry
                if let recordedExpiryDate {
                    result.isOlderThanRecorded = calendar.startOfDay(for: expiry) < calendar.startOfDay(for: recordedExpiryDate)
                }
                if !userEdited.contains(.expiryDate) {
                    result.values.expiryDate = expiry
                    result.filledFields.insert(.expiryDate)
                }
            }
            if let provider, !userEdited.contains(.provider) {
                result.values.providerName = provider
                result.filledFields.insert(.provider)
            }
            if let policy, !userEdited.contains(.policyNumber) {
                result.values.policyNumber = policy
                result.filledFields.insert(.policyNumber)
            }
            if let intermediary {
                appendNote(
                    { L10n.format("documents.read.note_intermediary_format", language: $0, intermediary) },
                    language: language,
                    to: &result
                )
            }
        case .bollo:
            result.foundAnything = cost != nil || parsed.paymentDate != nil
            if let paymentDate = parsed.paymentDate {
                if let dueMonth = BureaucracyEngine.roadTaxDueMonth(
                    registrationDate: registrationDate,
                    recordedDueDate: recordedExpiryDate,
                    calendar: calendar
                ),
                   let outcome = BureaucracyEngine.roadTaxReceiptOutcome(
                    paymentDate: paymentDate,
                    dueMonth: dueMonth,
                    calendar: calendar
                   ) {
                    result.roadTaxOutcome = outcome
                    result.documentDate = outcome.settledDueDate
                    let next = calendar.startOfDay(for: outcome.nextDueDate)
                    if let recordedExpiryDate {
                        result.isOlderThanRecorded = next < calendar.startOfDay(for: recordedExpiryDate)
                    }
                    // Without a saved entry, a receipt for an older year never moves the suggested date backwards.
                    let movesSuggestionBackwards = recordedExpiryDate == nil
                        && next < calendar.startOfDay(for: form.expiryDate)
                    if !userEdited.contains(.expiryDate), !movesSuggestionBackwards {
                        result.values.expiryDate = outcome.nextDueDate
                        result.filledFields.insert(.expiryDate)
                    }
                } else {
                    result.roadTaxDueMonthUnknown = true
                }
            }
        case .revisione, .warrantyManufacturer, .warrantyExtended, .custom:
            return result
        }

        if let cost, !userEdited.contains(.cost) {
            result.values.cost = cost
            result.filledFields.insert(.cost)
        }
        if let paymentDate = parsed.paymentDate {
            appendNote({ paidOnLine(paymentDate, language: $0, calendar: calendar) }, language: language, to: &result)
        }
        return result
    }

    /// "Paid on <date>": day, month and 4-digit year in the language's order (it: 14/03/2026, en: 03/14/2026).
    private static func paidOnLine(_ paymentDate: Date, language: AppLanguage, calendar: Calendar) -> String {
        let style = Date.FormatStyle(
            locale: L10n.locale(for: language),
            calendar: calendar,
            timeZone: calendar.timeZone
        )
        .day(.twoDigits)
        .month(.twoDigits)
        .year()
        return L10n.format("documents.read.note_paid_on_format", language: language, paymentDate.formatted(style))
    }

    /// Appends the note line for `language` unless the notes already hold the same note in ANY app
    /// language (the app language may change between reads). Lines with other values (an earlier payment)
    /// stay: they are the payment history. Existing notes are kept exactly as typed, never trimmed or replaced.
    private static func appendNote(
        _ makeLine: (AppLanguage) -> String,
        language: AppLanguage,
        to result: inout DeadlineDocumentFill
    ) {
        let notes = result.values.notes
        guard !AppLanguage.allCases.contains(where: { notes.contains(makeLine($0)) }) else { return }
        let line = makeLine(language)
        if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.values.notes = line
        } else if notes.hasSuffix("\n") {
            result.values.notes = notes + line
        } else {
            result.values.notes = notes + "\n" + line
        }
        result.filledFields.insert(.notes)
    }
}

extension DocumentDeadline {
    /// Older document kept only in the history: the saved values and the current attachment stay as they are.
    func archiveOnly(_ document: ArchivedDeadlineDocument) {
        archivedDocuments.insert(document, at: 0)
    }
}
