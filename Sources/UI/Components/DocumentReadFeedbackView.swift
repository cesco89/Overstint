import SwiftUI

/// Outcome of reading a deadline document, shown under the upload button and in the wallet confirmation.
struct DocumentReadFeedback: Equatable {
    var filledCount: Int
    var foundAnything: Bool
    var roadTaxOutcome: BureaucracyEngine.RoadTaxReceiptOutcome?
    var roadTaxDueMonthUnknown: Bool

    init(fill: DeadlineDocumentFill) {
        filledCount = fill.filledFields.count
        foundAnything = fill.foundAnything
        roadTaxOutcome = fill.roadTaxOutcome
        roadTaxDueMonthUnknown = fill.roadTaxDueMonthUnknown
    }

    /// The summary line to show.
    enum Summary: Equatable {
        /// Some fields were filled (count).
        case filled(Int)
        /// Values were read but no field changed (all typed, or already the same).
        case nothingChanged
        /// No usable value: fill in manually.
        case nothingFound
    }

    var summary: Summary {
        if filledCount > 0 {
            return .filled(filledCount)
        }
        return foundAnything ? .nothingChanged : .nothingFound
    }
}

/// "Values read: N", "Nothing changed" or "Nothing recognized", plus the road tax year a receipt settles.
struct DocumentReadFeedbackView: View {
    let feedback: DocumentReadFeedback
    let locale: Locale
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            switch feedback.summary {
            case .filled(let count):
                Label(
                    L10n.format("documents.read.filled_format", language: language, Int64(count)),
                    systemImage: "doc.text.magnifyingglass"
                )
                .foregroundStyle(Color.accentColor)
            case .nothingChanged:
                Label(
                    L10n.string("documents.read.nothing_changed", language: language),
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.secondary)
            case .nothingFound:
                Label(
                    L10n.string("documents.read.nothing_found", language: language),
                    systemImage: "exclamationmark.circle"
                )
                .foregroundStyle(.orange)
            }
            if let outcome = feedback.roadTaxOutcome {
                Text(DocumentReadText.roadTaxSettled(outcome, locale: locale, language: language))
                    .foregroundStyle(.secondary)
            }
            if feedback.roadTaxDueMonthUnknown {
                Text(L10n.string("documents.read.road_tax_needs_registration", language: language))
                    .foregroundStyle(.orange)
            }
        }
        .font(.caption)
    }
}

/// Texts shared by the screens that read deadline documents.
enum DocumentReadText {
    /// "Receipt for the road tax due in November 2026. Next due: November 2027."
    static func roadTaxSettled(
        _ outcome: BureaucracyEngine.RoadTaxReceiptOutcome,
        locale: Locale,
        language: AppLanguage
    ) -> String {
        let style = Date.FormatStyle.dateTime.month(.wide).year().locale(locale)
        return L10n.format(
            "documents.read.road_tax_settled_format",
            language: language,
            outcome.settledDueDate.formatted(style),
            outcome.nextDueDate.formatted(style)
        )
    }

    /// "This document refers to <date>, the saved deadline to <date>. Overwrite ... or only archive ...?"
    static func olderMessage(
        documentDate: Date,
        recordedDate: Date,
        locale: Locale,
        language: AppLanguage
    ) -> String {
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        return L10n.format(
            "documents.read.older.message_format",
            language: language,
            documentDate.formatted(style),
            recordedDate.formatted(style)
        )
    }
}

/// Tints a form control filled from a document until the user edits it.
struct DocumentReadHighlight: ViewModifier {
    let isActive: Bool
    let language: AppLanguage

    func body(content: Content) -> some View {
        content
            .background {
                if isActive {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .padding(-4)
                }
            }
            .accessibilityHint(isActive ? L10n.string("documents.read.highlight_hint", language: language) : "")
    }
}

extension View {
    /// Highlights a field filled from a read document.
    func documentReadHighlight(_ isActive: Bool, language: AppLanguage) -> some View {
        modifier(DocumentReadHighlight(isActive: isActive, language: language))
    }
}
