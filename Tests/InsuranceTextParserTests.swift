import Foundation
import Testing
@testable import Overstint

@Suite("InsuranceTextParser")
struct InsuranceTextParserTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(calendar: utcCalendar, timeZone: .gmt, year: year, month: month, day: day)
        return try #require(utcCalendar.date(from: components))
    }

    private static func parse(_ text: String) throws -> InsuranceTextFields {
        InsuranceTextParser.parse(text, referenceDate: try makeDate(year: 2026, month: 12, day: 5), calendar: utcCalendar)
    }

    /// Synthetic annual certificate + receipt, embedded PDF text order (header rows, values below).
    private static let annual = """
    CERTIFICATO DI ASSICURAZIONE IUR 0000ABCD0000000000000000
    Agenzia Cod. produttore Cod. Conv. Polizza N. Targa V./ Natante Tipo Veicolo / Natante
    AGENZIA TEST SRL 00123 00 1234567890 XX000XX AUTOVETTURA
    TESTCOGNOME TESTNOME VIA TEST 1 00000 TESTCITTA
    Massimale per sinistro Massimale per persona Massim. per cose e animali Valore veicolo
    6.450.000,00 6.450.000,00 1.300.000,00 12.000,00
    premio Netto R.C.A. Sconto R.C.A. in % Premio Netto Altre Garanzie Premio Imponibile Imposte S.S.N. % Provvigioni Premio Dovuto Alla Firma
    250,00 10,00 30,00 280,00 37,38 26,25 8,00 343,63
    Periodo di assicurazione per il quale è stato pagato il premio:
    dalle h. 24:00 del 15/03/2026 alle h. 24:00 del 15/03/2027
    Il contraente ha pagato il premio relativo al presente certificato il 14/03/2026 ore 10:30
    This Card has been issued by:
    TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.
    PROSPETTO GARANZIE
    R.C.A. 6.450.000,00 250,00 31,25 26,25 307,50
    SINTESI QUIETANZA E PROSPETTO DEI PREMI
    Polizza n°: 1234567890 Agenzia: AGENZIA TEST SRL
    Rata dal : 15/03/2026 Al : 15/03/2027 Scad. Contratto: 15/03/2027 Fraz.: ANNUALE
    Valore veicolo: 12.000,00 Premio netto RCA: 250,00 SSN: 26,25
    Premio lordo: 343,63 Premio dovuto alla firma: 343,63
    Premio annuo lordo RCA 307,50 di cui provvigioni 20,00
    """

    /// Semi-annual installment: period and installment end differ from the contract expiry.
    private static let semiAnnual = """
    dalle h. 24:00 del 15/03/2026 alle h. 24:00 del 15/09/2026
    Polizza n°: 1234567890 Agenzia: AGENZIA TEST SRL
    Rata dal : 15/03/2026 Al : 15/09/2026 Scad. Contratto: 15/03/2027 Fraz.: SEMESTRALE
    Premio lordo: 343,63 Premio dovuto alla firma: 171,82
    """

    /// OCR column order: every label alone on its line, value on the next line.
    private static let columnOrder = """
    SINTESI QUIETANZA E PROSPETTO DEI PREMI
    Polizza n°:
    1234567890
    Agenzia:
    AGENZIA TEST SRL
    Scad. Contratto:
    15/03/2027
    Premio dovuto alla firma:
    343,63
    """

    @Test("Annual certificate: every field from its own label, never from the traps")
    func annualCertificate() throws {
        let fields = try Self.parse(Self.annual)
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        let paid = try Self.makeDate(year: 2026, month: 3, day: 14)
        #expect(fields.policyNumber == "1234567890")
        #expect(fields.insurerName == "TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.")
        #expect(fields.intermediaryName == "AGENZIA TEST SRL")
        #expect(fields.contractExpiryDate == expiry)
        #expect(fields.premiumPaid == 343.63)
        #expect(fields.paymentDate == paid)
    }

    @Test("Installments: contract expiry, not the installment end; premium due at signing, not premio lordo")
    func semiAnnualInstallment() throws {
        let fields = try Self.parse(Self.semiAnnual)
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(fields.contractExpiryDate == expiry)
        #expect(fields.premiumPaid == 171.82)
    }

    @Test("Labels alone on their line read the value on the next line")
    func columnOrderLayout() throws {
        let fields = try Self.parse(Self.columnOrder)
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(fields.policyNumber == "1234567890")
        #expect(fields.intermediaryName == "AGENZIA TEST SRL")
        #expect(fields.contractExpiryDate == expiry)
        #expect(fields.premiumPaid == 343.63)
    }

    @Test("Without a contract expiry label, the end of the insured period is used (wrapped line)")
    func periodEndFallback() throws {
        let fields = try Self.parse("dalle h. 24:00 del 15/03/2026 alle h. 24:00 del\n15/03/2027")
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(fields.contractExpiryDate == expiry)
    }

    @Test("Values, limits, net premiums, IUR, producer code, agency and birth date are never read")
    func trapsOnly() throws {
        let text = """
        IUR 0000ABCD0000000000000000
        Cod. produttore 00123
        Valore veicolo: 12.000,00
        Massimale per sinistro 6.450.000,00
        Premio lordo: 343,63
        Premio netto RCA: 250,00
        AGENZIA TEST SRL - Iscr. RUI A000000000
        Data di nascita 01/01/1980
        """
        let fields = try Self.parse(text)
        #expect(fields == InsuranceTextFields())
    }

    @Test("Insurer fallback skips agency lines and cuts the legal address")
    func insurerFallback() throws {
        let text = """
        AGENZIA TEST S.p.A. - Iscr. RUI A000000000
        TESTASSICURAZIONI S.p.A. - Sede legale Via Test 1, 00000 Testcitta
        """
        let fields = try Self.parse(text)
        #expect(fields.insurerName == "TESTASSICURAZIONI S.p.A.")
    }

    @Test("Implausible premium and future payment date are rejected")
    func implausibleValues() throws {
        let text = """
        Premio dovuto alla firma: 25.000,00
        Il contraente ha pagato il premio relativo al presente certificato il 14/03/2027 ore 10:30
        """
        let fields = try Self.parse(text)
        #expect(fields.premiumPaid == nil)
        #expect(fields.paymentDate == nil)
    }

    @Test("F2: a bilingual green-card label reads the insurer on the next line, not the leasing policyholder")
    func bilingualInsurerLabel() throws {
        let text = """
        TEST LEASING S.p.A.
        Questa carta e' rilasciata da / This Card has been issued by:
        TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.
        """
        let fields = try Self.parse(text)
        #expect(fields.insurerName == "TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.")
    }

    @Test("F2: an agency value row with 'Assicurazioni' in its name is never the insurer")
    func agencyValueRowIsNotInsurer() throws {
        let header = "Agenzia Cod. produttore Cod. Conv. Polizza N. Targa V./ Natante Tipo Veicolo / Natante"
        let agencyRow = "TESTROSSI ASSICURAZIONI SAS 00123 00 1234567890 XX000XX AUTOVETTURA"
        let onlyAgency = try Self.parse(header + "\n" + agencyRow)
        #expect(onlyAgency.insurerName == nil)

        let withInsurer = try Self.parse(
            header + "\n" + agencyRow + "\nTESTASSICURAZIONI S.p.A. - Sede legale Via Test 1, 00000 Testcitta"
        )
        #expect(withInsurer.insurerName == "TESTASSICURAZIONI S.p.A.")
    }

    @Test("F3: SINTESI labels and values on separate rows give the contract expiry, not the period end")
    func sintesiHeaderRow() throws {
        let text = """
        dalle h. 24:00 del 15/03/2026 alle h. 24:00 del 15/09/2026
        Rata dal : Al : Scad. Contratto: Fraz.:
        15/03/2026 15/09/2026 15/03/2027 SEMESTRALE
        """
        let fields = try Self.parse(text)
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(fields.contractExpiryDate == expiry)
    }

    @Test("F3: a header row whose value row is too short is not read")
    func sintesiHeaderRowMisaligned() throws {
        let fields = try Self.parse("Rata dal : Al : Scad. Contratto: Fraz.:\n15/03/2026 15/09/2026")
        #expect(fields.contractExpiryDate == nil)
    }

    @Test("G4: a leasing, rental or bank company is never the insurer")
    func leasingCompanyIsNotInsurer() throws {
        let leasing = try Self.parse("TEST LEASING S.p.A.\nPolizza N. 1234567890")
        #expect(leasing.insurerName == nil)
        #expect(leasing.policyNumber == "1234567890")

        let rental = try Self.parse("TESTNOLEGGIO RENT S.p.A.")
        #expect(rental.insurerName == nil)

        let bankThenInsurer = try Self.parse("TEST BANK S.p.A.\nTESTASSICURAZIONI S.p.A. - Sede legale Via Test 1")
        #expect(bankThenInsurer.insurerName == "TESTASSICURAZIONI S.p.A.")
    }

    @Test("G4: an insurer alone is still found")
    func insurerAloneStillFound() throws {
        let fields = try Self.parse("TESTASSICURAZIONI S.p.A.")
        #expect(fields.insurerName == "TESTASSICURAZIONI S.p.A.")
    }

    @Test("G5: a label line in another language after the green-card label is skipped, never taken as insurer")
    func greenCardLabelLineSkipped() throws {
        let fields = try Self.parse(
            "This Card has been issued by:\nCette carte a ete delivree par:\nTESTASSICURAZIONI S.p.A."
        )
        #expect(fields.insurerName == "TESTASSICURAZIONI S.p.A.")

        let onlyLabels = try Self.parse("This Card has been issued by:\nCette carte a ete delivree par:")
        #expect(onlyLabels.insurerName == nil)
    }

    @Test("G4: the merge drops an AI provider that is a leasing or bank company, keeps a real insurer")
    func mergeRejectsNonInsurerAIProvider() throws {
        let deterministic = DeadlineDocumentMerge.document(from: try Self.parse("TEST LEASING S.p.A."))
        #expect(deterministic.providerName == nil)
        let leasingName = ParsedDeadlineDocument(providerName: "TESTFIN LEASING S.p.A.")
        let bankName = ParsedDeadlineDocument(providerName: "Banca TEST S.p.A.")
        let insurer = ParsedDeadlineDocument(providerName: "TESTASSICURAZIONI S.p.A.")

        let first = DeadlineDocumentMerge.merge(deterministic: deterministic, ai: leasingName, kind: .assicurazione)
        #expect(first?.providerName == nil)
        let second = DeadlineDocumentMerge.merge(deterministic: deterministic, ai: bankName, kind: .assicurazione)
        #expect(second?.providerName == nil)
        let third = DeadlineDocumentMerge.merge(deterministic: deterministic, ai: insurer, kind: .assicurazione)
        #expect(third?.providerName == "TESTASSICURAZIONI S.p.A.")
    }

    @Test("Phase 5.1: a bank or finance name that is also an insurer is kept; leasing alone stays rejected")
    func bankNamedInsurerKept() throws {
        #expect(try Self.parse("TEST BANCA ASSICURAZIONI S.p.A.\nPolizza N. 1234567890").insurerName == "TEST BANCA ASSICURAZIONI S.p.A.")
        #expect(try Self.parse("TESTFINANZ ASSICURAZIONI S.p.A.").insurerName == "TESTFINANZ ASSICURAZIONI S.p.A.")
        #expect(try Self.parse("TEST LEASING S.p.A.").insurerName == nil)
        #expect(try Self.parse("Assicurato: TEST LEASING S.p.A.").insurerName == nil)
        #expect(InsuranceTextParser.isNonInsurerCompany("TEST BANK S.p.A."))
        #expect(!InsuranceTextParser.isNonInsurerCompany("TEST BANK INSURANCE S.p.A."))
    }

    @Test("Phase 5.1: the merge keeps an AI provider with a bank word and an insurer word")
    func mergeKeepsBankNamedInsurer() throws {
        let deterministic = DeadlineDocumentMerge.document(from: try Self.parse("TEST LEASING S.p.A."))
        let bankInsurer = ParsedDeadlineDocument(providerName: "Banca TEST Assicurazioni S.p.A.")
        let leasing = ParsedDeadlineDocument(providerName: "TESTFIN LEASING S.p.A.")
        #expect(DeadlineDocumentMerge.merge(deterministic: deterministic, ai: bankInsurer, kind: .assicurazione)?.providerName == "Banca TEST Assicurazioni S.p.A.")
        #expect(DeadlineDocumentMerge.merge(deterministic: deterministic, ai: leasing, kind: .assicurazione)?.providerName == nil)
    }
}
