import Foundation

/// Fields read deterministically from a road tax (bollo) payment receipt.
struct RoadTaxReceiptFields: Sendable, Equatable {
    var paymentDate: Date?
    var amountPaid: Double?
}

/// Label-based parser for road tax receipts: bank receipts (A DEBITO / VALUTA columns),
/// pagoPA attestations and tobacconist slips. The receipt never says which due month it pays:
/// only the payment date and the total paid are read here (see `BureaucracyEngine.roadTaxReceiptOutcome`).
enum RoadTaxReceiptTextParser: Sendable {
    /// Largest plausible road tax payment.
    static let maxAmount = 5_000.0
    /// "Totale" or "Totale pagato"; never a partial total such as "Totale commissioni" or "Totale spese".
    private static let totalLabel = #"\btotale\b(?!\s*(?:commission|spese|imposte|oneri|costi))(?:\s+(?:pagato|addebitato|operazione|da\s+pagare))?\s*:?"#
    private static let amountLabel = #"\bimporto\b(?:\s+(?:pagato|totale|addebitato|operazione|versato))?\s*:?"#
    private static let debitLabel = #"\ba\s+debito\b"#
    private static let feeLabel = #"\b(?:commission[ei]|spese|costo\s+(?:del\s+)?servizio)\b\s*:?"#
    /// A fee line that sums the others ("Totale commissioni"): used only when no single fee line is printed.
    private static let feeTotalLabel = #"\btotale\b"#
    private static let paymentDateLabel = #"\b(?:data\s+(?:di\s+)?pagamento|data\s+operazione|data\s+valuta|pagato\s+il|valuta)\b\s*:?"#
    private static let genericDateLabel = #"\bdata\b\s*:?\s*(?=\d)"#
    private static let placeDateLine = #"^[A-Za-zÀ-ÿ' .\-]+,\s*\d{1,2}/\d{1,2}/\d{4}\s*$"#
    /// Lines read below a column header ("A DEBITO", "VALUTA") to find its value.
    private static let valueWindow = 4
    /// Lines scanned below a column header. Header cells split over several lines ("(Euro)", "A CREDITO")
    /// hold no digit and do not count toward `valueWindow`.
    private static let headerScanLimit = 10

    static func parse(
        _ text: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> RoadTaxReceiptFields {
        let lines = ItalianDocumentFormats.lines(of: text)
        return RoadTaxReceiptFields(
            paymentDate: paymentDate(in: lines, referenceDate: referenceDate, calendar: calendar),
            amountPaid: amountPaid(in: lines)
        )
    }

    /// Total paid, fees included: a "Totale" line wins unless it is smaller than the "Importo" (then it is a
    /// partial total); otherwise "Importo" plus the fee lines (a "Totale commissioni" line only without single fees);
    /// otherwise the amount below "A DEBITO" (a bank debit already includes its fees).
    private static func amountPaid(in lines: [String]) -> Double? {
        let amount = firstAmount(after: amountLabel, in: lines, searchBelow: false)
        if let total = firstAmount(after: totalLabel, in: lines, searchBelow: false), total >= (amount ?? 0) {
            return total
        }
        if let amount {
            var singleFees: [Double] = []
            var totalFees: [Double] = []
            for line in lines {
                guard let parts = ItalianDocumentFormats.split(line, at: feeLabel),
                      let fee = ItalianDocumentFormats.parseAmount(parts.after)
                else {
                    continue
                }
                if ItalianDocumentFormats.contains(feeTotalLabel, in: line) {
                    totalFees.append(fee)
                } else {
                    singleFees.append(fee)
                }
            }
            let fees = singleFees.isEmpty ? totalFees : singleFees
            let sum = amount + fees.reduce(0, +)
            return sum <= maxAmount ? (sum * 100).rounded() / 100 : nil
        }
        return firstAmount(after: debitLabel, in: lines, searchBelow: true)
    }

    /// The lines below the header at `index` that can hold its value: the first `valueWindow` lines with a
    /// digit among the next `headerScanLimit` lines.
    private static func valueLines(below index: Int, in lines: [String]) -> [String] {
        let below = lines.dropFirst(index + 1).prefix(headerScanLimit)
        return Array(below.filter { $0.contains(where: \.isNumber) }.prefix(valueWindow))
    }

    /// First plausible amount after `label`: same line, then the next line when nothing follows
    /// the label, or the next `valueWindow` lines when `searchBelow` (column headers).
    private static func firstAmount(after label: String, in lines: [String], searchBelow: Bool) -> Double? {
        for (index, line) in lines.enumerated() {
            guard let parts = ItalianDocumentFormats.split(line, at: label) else { continue }
            var candidates = [parts.after]
            if searchBelow {
                candidates += valueLines(below: index, in: lines)
            } else if parts.after.isEmpty, index + 1 < lines.count {
                candidates.append(lines[index + 1])
            }
            for candidate in candidates {
                if let amount = ItalianDocumentFormats.parseAmount(candidate), amount > 0, amount <= maxAmount {
                    return amount
                }
            }
        }
        return nil
    }

    /// Payment date: a payment / value-date label (same line or the lines below a column header),
    /// then a generic "DATA <date>", then a "<City>, <date>" line. Never a future date or a date
    /// before 2000; the footer print date has no label and is never read.
    private static func paymentDate(in lines: [String], referenceDate: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: referenceDate)
        let earliest = calendar.date(from: DateComponents(year: 2000, month: 1, day: 1)) ?? .distantPast
        let isPlausible: (Date) -> Bool = { date in
            date >= earliest && calendar.startOfDay(for: date) <= today
        }

        for (index, line) in lines.enumerated() {
            guard let parts = ItalianDocumentFormats.split(line, at: paymentDateLabel) else { continue }
            let candidates = [parts.after] + valueLines(below: index, in: lines)
            for candidate in candidates {
                if let date = ItalianDocumentFormats.dates(in: candidate, calendar: calendar).first(where: isPlausible) {
                    return date
                }
            }
        }
        for line in lines {
            if let parts = ItalianDocumentFormats.split(line, at: genericDateLabel),
               let date = ItalianDocumentFormats.dates(in: parts.after, calendar: calendar).first(where: isPlausible) {
                return date
            }
        }
        for line in lines where ItalianDocumentFormats.contains(placeDateLine, in: line) {
            if let date = ItalianDocumentFormats.dates(in: line, calendar: calendar).first(where: isPlausible) {
                return date
            }
        }
        return nil
    }
}
