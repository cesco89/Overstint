import Foundation

/// Fields read deterministically from an Italian motor insurance certificate or payment receipt (quietanza).
struct InsuranceTextFields: Sendable, Equatable {
    var policyNumber: String?
    var insurerName: String?
    var intermediaryName: String?
    var contractExpiryDate: Date?
    var premiumPaid: Double?
    var paymentDate: Date?
}

/// Label-based parser for Italian insurance documents. Every value comes from a known label, so
/// vehicle value, coverage limits, net premiums, taxes, SSN or commissions are never taken as the
/// premium, the agency is never taken as the insurer, and the IUR or producer code never as the policy.
enum InsuranceTextParser: Sendable {
    /// Largest plausible premium paid at once.
    static let maxPremium = 20_000.0
    private static let policyLabels = [
        #"\bpolizza\s*(?:numero|num\.?|nr\.?|n\s*[°º.o*]?)\s*:?"#,
        #"\b(?:numero|nr\.?|n\.)\s*(?:di\s+)?polizza\b\s*:?"#
    ]
    private static let policyTokenPattern = #"[A-Za-z0-9][A-Za-z0-9/.\-]{3,}"#
    private static let contractExpiryLabels = [
        #"\bscad(?:\.|enza)?\s*(?:del\s+)?contratto\b\s*:?"#,
        #"\bscadenza\s*(?:della\s+)?polizza\b\s*:?"#
    ]
    private static let periodEndLabel = #"\balle\s*(?:h\.?|ore)\s*24(?:[:.]00)?\s*del\b"#
    private static let installmentEndLabel = #"(?:^|\s)al\s*:"#
    private static let premiumLabels = [
        #"\bpremio\s*dovuto\s*alla\s*firma\b\s*:?"#,
        #"\b(?:totale|importo)\s*(?:da\s+pagare|pagato|versato)\b\s*:?"#
    ]
    private static let paymentLabels = [
        #"\bha\s+pagato\s+il\s+premio\b"#,
        #"\bdata\s*(?:di\s+)?pagamento\b\s*:?"#
    ]
    private static let insurerLabels = [
        #"\bthis\s+card\s+has\s+been\s+issued\s+by\b\s*:?"#,
        #"\b(?:impresa|compagnia)(?:\s+di\s+assicurazion[ei])?\s*:"#
    ]
    private static let intermediaryLabel = #"\b(?:agenzia|intermediario|broker)\s*:"#
    private static let intermediaryWords = #"\b(?:agenzia|agency|intermediari[oa]?|broker|agente|rui|produttore)\b"#
    private static let legalEntityPattern = #"\bs\.?\s?p\.?\s?a\b|\bassicurazioni\b"#
    private static let notInsurerLineWords = #"\b(?:certificato|contraente)\b"#
    /// Words of a company that is not an insurer: leasing, rental, finance company or bank (G4).
    static let nonInsurerCompanyWords = #"\b(?:leasing|noleggio|locazione|rent(?:al)?|finanz\w*|banca|bank)\b"#
    /// Words that make a company an insurer even with a bank or finance word ("TEST BANCA ASSICURAZIONI S.p.A.").
    /// "Assicurato" (the insured person) is not one of them.
    static let insurerCompanyWords = #"\b(?:assicurazion[ei]|insurance|assurances?|versicherung\w*)\b"#

    /// A leasing, rental, finance or bank company that is not also named as an insurer (G4, Phase 5.1).
    static func isNonInsurerCompany(_ text: String) -> Bool {
        ItalianDocumentFormats.contains(nonInsurerCompanyWords, in: text)
            && !ItalianDocumentFormats.contains(insurerCompanyWords, in: text)
    }
    /// A company name ends with its legal-entity suffix ("... S.p.A.", "... Assicurazioni"). A row that goes on
    /// with codes or other cells (an agency value row under a header) is not the insurer.
    private static let legalEntityAtEnd = #"(?:\bs\.?\s?p\.?\s?a\.?|\bassicurazioni)$"#
    /// Date labels of a SINTESI header row whose values come on the next row ("Rata dal : Al : Scad. Contratto: Fraz.:").
    private static let dateColumnLabel = #"(?:^|\s)(?:rata\s+)?dal\s*:|(?:^|\s)al\s*:|\bscad(?:\.|enza)?\s*(?:del\s+)?contratto\b\s*:?"#
    /// Where a name value ends: " - ", a comma, a column gap, a pipe, or the next known label.
    private static let valueCutPattern = #"\s+-\s+|,|\s{2,}|\||\s(?:rata|al|scad|fraz|polizza|valore|premio|cod)\b"#

    static func parse(
        _ text: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> InsuranceTextFields {
        let lines = ItalianDocumentFormats.lines(of: text)
        return InsuranceTextFields(
            policyNumber: policyNumber(in: lines),
            insurerName: insurerName(in: lines),
            intermediaryName: intermediaryName(in: lines),
            contractExpiryDate: contractExpiry(in: lines, calendar: calendar),
            premiumPaid: premium(in: lines),
            paymentDate: paymentDate(in: lines, referenceDate: referenceDate, calendar: calendar)
        )
    }

    /// Text after `label` on every line that has it, in document order. The next line is added
    /// too: always when `nextLineOnlyWhenAlone` is false; otherwise only when the label is alone on
    /// its line (a header row of several labels is followed by a row of several values that cannot
    /// be told apart, so it is never read). With `nextLineWhenLabelEndsLine`, a label that ends its line
    /// also reads the next line even with text before it (a bilingual "... / This Card has been issued by:").
    /// With `skipsLabelLine`, when the next line is itself a label (ends with ':') the line after it is read
    /// instead, at most 2 lines down.
    private static func labelValues(
        _ label: String,
        in lines: [String],
        nextLineOnlyWhenAlone: Bool,
        nextLineWhenLabelEndsLine: Bool = false,
        skipsLabelLine: Bool = false
    ) -> [String] {
        var values: [String] = []
        for (index, line) in lines.enumerated() {
            guard let parts = ItalianDocumentFormats.split(line, at: label) else { continue }
            let after = String(parts.after.drop(while: { " :.-".contains($0) }))
            if !after.isEmpty {
                values.append(after)
            }
            let labelEndsLine = after.isEmpty && (parts.before.isEmpty || nextLineWhenLabelEndsLine)
            let canReadNextLine = !nextLineOnlyWhenAlone || labelEndsLine
            if canReadNextLine, index + 1 < lines.count {
                var next = index + 1
                if skipsLabelLine, isLabelLine(lines[next]), next + 1 < lines.count {
                    next += 1
                }
                values.append(lines[next])
            }
        }
        return values
    }

    private static func policyNumber(in lines: [String]) -> String? {
        for label in policyLabels {
            for value in labelValues(label, in: lines, nextLineOnlyWhenAlone: true) {
                if let token = policyToken(in: value) {
                    return token
                }
            }
        }
        return nil
    }

    /// First code of at least 5 characters with a digit that is neither a date nor an amount.
    private static func policyToken(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: policyTokenPattern) else { return nil }
        let gregorian = Calendar(identifier: .gregorian)
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let token = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".-/"))
            guard token.count >= 5,
                  token.contains(where: \.isNumber),
                  ItalianDocumentFormats.dates(in: token, calendar: gregorian).isEmpty,
                  ItalianDocumentFormats.parseAmount(token) == nil
            else {
                continue
            }
            return token.uppercased()
        }
        return nil
    }

    /// Contract expiry ("Scad. Contratto"); without it, the end of the insured period
    /// ("alle h. 24:00 del <date>", then "Al : <date>").
    private static func contractExpiry(in lines: [String], calendar: Calendar) -> Date? {
        for label in contractExpiryLabels {
            for value in labelValues(label, in: lines, nextLineOnlyWhenAlone: true) {
                if let date = ItalianDocumentFormats.firstDate(in: value, calendar: calendar) {
                    return date
                }
            }
            if let date = headerRowDate(label, in: lines, calendar: calendar) {
                return date
            }
        }
        for value in labelValues(periodEndLabel, in: lines, nextLineOnlyWhenAlone: false) {
            if let date = ItalianDocumentFormats.firstDate(in: value, calendar: calendar) {
                return date
            }
        }
        for value in labelValues(installmentEndLabel, in: lines, nextLineOnlyWhenAlone: true) {
            if let date = ItalianDocumentFormats.firstDate(in: value, calendar: calendar) {
                return date
            }
        }
        return nil
    }

    /// Header row of labels without values and the values on the next row: the date in the same position
    /// as `label` among the row's date labels. Nil when the rows do not line up.
    private static func headerRowDate(_ label: String, in lines: [String], calendar: Calendar) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: dateColumnLabel, options: [.caseInsensitive]) else {
            return nil
        }
        for (index, line) in lines.enumerated() where index + 1 < lines.count {
            guard let parts = ItalianDocumentFormats.split(line, at: label),
                  ItalianDocumentFormats.dates(in: line, calendar: calendar).isEmpty
            else {
                continue
            }
            let position = regex.numberOfMatches(
                in: parts.before,
                range: NSRange(parts.before.startIndex..., in: parts.before)
            )
            let values = ItalianDocumentFormats.dates(in: lines[index + 1], calendar: calendar)
            if position < values.count {
                return values[position]
            }
        }
        return nil
    }

    private static func premium(in lines: [String]) -> Double? {
        for label in premiumLabels {
            for value in labelValues(label, in: lines, nextLineOnlyWhenAlone: true) {
                if let amount = ItalianDocumentFormats.parseAmount(value), amount > 0, amount <= maxPremium {
                    return amount
                }
            }
        }
        return nil
    }

    private static func paymentDate(in lines: [String], referenceDate: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: referenceDate)
        for label in paymentLabels {
            for value in labelValues(label, in: lines, nextLineOnlyWhenAlone: false) {
                let dates = ItalianDocumentFormats.dates(in: value, calendar: calendar)
                if let date = dates.first(where: { calendar.startOfDay(for: $0) <= today }) {
                    return date
                }
            }
        }
        return nil
    }

    /// Insurer from "This Card has been issued by" / "Impresa:" / "Compagnia:"; otherwise the first line whose name (cut at its value end) ends with a legal-entity suffix (S.p.A., "Assicurazioni") and is not an agency, broker, leasing, rental, finance or bank line.
    private static func insurerName(in lines: [String]) -> String? {
        for label in insurerLabels {
            let values = labelValues(
                label,
                in: lines,
                nextLineOnlyWhenAlone: true,
                nextLineWhenLabelEndsLine: true,
                skipsLabelLine: true
            )
            for value in values where !isLabelLine(value) {
                if let name = cleanedName(value), !ItalianDocumentFormats.contains(intermediaryWords, in: name) {
                    return name
                }
            }
        }
        for line in lines {
            guard ItalianDocumentFormats.contains(legalEntityPattern, in: line),
                  !ItalianDocumentFormats.contains(intermediaryWords, in: line),
                  !ItalianDocumentFormats.contains(notInsurerLineWords, in: line),
                  !isNonInsurerCompany(line)
            else {
                continue
            }
            if let name = cleanedName(line), ItalianDocumentFormats.contains(legalEntityAtEnd, in: name) {
                return name
            }
        }
        return nil
    }

    private static func intermediaryName(in lines: [String]) -> String? {
        for value in labelValues(intermediaryLabel, in: lines, nextLineOnlyWhenAlone: true) {
            if let name = cleanedName(value) {
                return name
            }
        }
        return nil
    }

    /// A line that ends with ':' is a label (for example the same label in another language), never a value.
    private static func isLabelLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasSuffix(":")
    }

    /// Cuts a name at the end of its value and requires at least 3 letters.
    private static func cleanedName(_ raw: String) -> String? {
        var name = raw
        if let parts = ItalianDocumentFormats.split(name, at: valueCutPattern) {
            name = parts.before
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.filter(\.isLetter).count >= 3 else { return nil }
        return name
    }
}
