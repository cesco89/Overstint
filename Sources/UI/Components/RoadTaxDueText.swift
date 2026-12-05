import Foundation

/// Shared texts for a road tax (bollo): its due month and its payment deadline.
/// Callers pass the stored due date (`expiryDate`) and the payment deadline from
/// `BureaucracyEngine.roadTaxPaymentDeadline(dueDate:calendar:)`.
enum RoadTaxDueText {
    /// "Due month: November 2026" / "Mese di scadenza: novembre 2026".
    static func dueMonth(_ dueDate: Date, locale: Locale, language: AppLanguage) -> String {
        L10n.format(
            "vehicle.deadlines.road_tax_due_month",
            language: language,
            dueDate.formatted(Date.FormatStyle.dateTime.month(.wide).year().locale(locale))
        )
    }

    /// "Payable until 31 Dec 2026" / "Pagabile entro il 31 dic 2026".
    static func payableUntil(_ paymentDeadline: Date, locale: Locale, language: AppLanguage) -> String {
        L10n.format(
            "vehicle.deadlines.payable_until",
            language: language,
            paymentDeadline.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
        )
    }
}
