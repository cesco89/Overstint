import Foundation

/// Turns deterministic parser fields into `ParsedDeadlineDocument` and merges them with the optional
/// Apple Intelligence result. Deterministic values always win; AI values fill gaps only after sanity checks.
enum DeadlineDocumentMerge: Sendable {
    private static let intermediaryWords = ["agenzia", "agency", "broker", "intermediari", "agente"]

    static func document(from fields: InsuranceTextFields) -> ParsedDeadlineDocument {
        ParsedDeadlineDocument(
            expiryDate: fields.contractExpiryDate,
            cost: fields.premiumPaid,
            providerName: fields.insurerName,
            policyOrContractNumber: fields.policyNumber,
            paymentDate: fields.paymentDate,
            intermediaryName: fields.intermediaryName
        )
    }

    /// A receipt never states the due month, so no expiry date; the bank is not the provider.
    static func document(from fields: RoadTaxReceiptFields) -> ParsedDeadlineDocument {
        ParsedDeadlineDocument(
            expiryDate: nil,
            cost: fields.amountPaid,
            providerName: nil,
            policyOrContractNumber: nil,
            paymentDate: fields.paymentDate,
            intermediaryName: nil
        )
    }

    /// True when the rules found every field the AI is asked for: insurance expiry, cost, insurer, policy
    /// number and payment date; road tax cost and payment date. Then the AI is not called.
    static func hasEssentialFields(_ document: ParsedDeadlineDocument, kind: DeadlineKind) -> Bool {
        switch kind {
        case .assicurazione:
            return document.expiryDate != nil
                && document.cost != nil
                && nonEmpty(document.providerName) != nil
                && nonEmpty(document.policyOrContractNumber) != nil
                && document.paymentDate != nil
        case .bollo:
            return document.cost != nil && document.paymentDate != nil
        case .revisione, .warrantyManufacturer, .warrantyExtended, .custom:
            return true
        }
    }

    /// Nil when nothing usable remains, or for kinds other than insurance and road tax.
    static func merge(
        deterministic: ParsedDeadlineDocument,
        ai: ParsedDeadlineDocument?,
        kind: DeadlineKind,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ParsedDeadlineDocument? {
        let today = calendar.startOfDay(for: referenceDate)
        let aiPaymentDate = ai?.paymentDate.flatMap { calendar.startOfDay(for: $0) <= today ? $0 : nil }
        let result: ParsedDeadlineDocument
        switch kind {
        case .assicurazione:
            result = ParsedDeadlineDocument(
                expiryDate: deterministic.expiryDate ?? ai?.expiryDate,
                cost: deterministic.cost ?? plausibleAmount(ai?.cost, max: InsuranceTextParser.maxPremium),
                providerName: nonEmpty(deterministic.providerName) ?? acceptedInsurer(ai?.providerName),
                policyOrContractNumber: nonEmpty(deterministic.policyOrContractNumber) ?? nonEmpty(ai?.policyOrContractNumber),
                paymentDate: deterministic.paymentDate ?? aiPaymentDate,
                intermediaryName: nonEmpty(deterministic.intermediaryName) ?? nonEmpty(ai?.intermediaryName)
            )
        case .bollo:
            result = ParsedDeadlineDocument(
                expiryDate: nil,
                cost: deterministic.cost ?? plausibleAmount(ai?.cost, max: RoadTaxReceiptTextParser.maxAmount),
                providerName: nil,
                policyOrContractNumber: nil,
                paymentDate: deterministic.paymentDate ?? aiPaymentDate,
                intermediaryName: nil
            )
        case .revisione, .warrantyManufacturer, .warrantyExtended, .custom:
            return nil
        }
        let isEmpty = result.expiryDate == nil
            && result.cost == nil
            && result.providerName == nil
            && result.policyOrContractNumber == nil
            && result.paymentDate == nil
            && result.intermediaryName == nil
        return isEmpty ? nil : result
    }

    /// Italian-aware extraction rules for the on-device model. No output-language instruction:
    /// names, codes and amounts must stay exactly as printed.
    static func aiInstructions(for kind: DeadlineKind) -> String {
        switch kind {
        case .assicurazione:
            return """
            Extract fields from the OCR text of an Italian motor insurance certificate or payment receipt (quietanza).
            - policyOrContractNumber: the policy number ("Polizza n.", "Numero polizza"). Never the IUR code, producer code, certificate number or license plate.
            - providerName: the insurance company ("Impresa", "Compagnia", often "... S.p.A.", or after "This Card has been issued by"). Never the agency, broker or intermediary.
            - intermediaryName: the agency, broker or intermediary, if printed.
            - cost: the total amount actually paid ("Premio dovuto alla firma", "Totale pagato"). Never the vehicle value, coverage limits (massimali), net, taxable, RCA-only premium, taxes, SSN or commissions.
            - expiryDateISO: the CONTRACT expiry ("Scad. contratto"); only if absent, the end of the insured period. Never the start, issue or payment date, never a birth date.
            - paymentDateISO: the date the premium was paid.
            Dates in YYYY-MM-DD. Return only values clearly present in the text; leave missing fields nil. Keep names and codes exactly as printed.
            """
        case .bollo:
            return """
            Extract fields from the OCR text of an Italian road tax (bollo auto) payment receipt (bank receipt, pagoPA attestation or tobacconist slip).
            - cost: the total amount debited or paid, fees included, as a positive number.
            - paymentDateISO: the payment or value date ("Valuta", "Data pagamento", "Data operazione"). Never the print date in the footer.
            - expiryDateISO, providerName, policyOrContractNumber, intermediaryName: leave nil.
            Dates in YYYY-MM-DD. Return only values clearly present in the text; leave missing fields nil.
            """
        case .revisione, .warrantyManufacturer, .warrantyExtended, .custom:
            return "Extract the requested fields from the OCR text. Return only values clearly present in the text; leave missing fields nil."
        }
    }

    private static func plausibleAmount(_ value: Double?, max: Double) -> Double? {
        guard let value, value.isFinite else { return nil }
        let magnitude = abs(value)
        guard magnitude > 0, magnitude <= max else { return nil }
        return (magnitude * 100).rounded() / 100
    }

    /// The AI provider, unless it is an agency, or a leasing, rental, finance or bank company (G4).
    private static func acceptedInsurer(_ value: String?) -> String? {
        guard let name = nonEmpty(value) else { return nil }
        let lowered = name.lowercased()
        if intermediaryWords.contains(where: { lowered.contains($0) }) {
            return nil
        }
        if ItalianDocumentFormats.contains(InsuranceTextParser.nonInsurerCompanyWords, in: name) {
            return nil
        }
        return name
    }

    private static func nonEmpty(_ value: String?) -> String? {
        AIParsingHelpers.sanitizedOptionalText(value)
    }
}
