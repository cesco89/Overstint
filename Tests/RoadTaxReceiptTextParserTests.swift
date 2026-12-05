import Foundation
import Testing
@testable import Overstint

@Suite("RoadTaxReceiptTextParser")
struct RoadTaxReceiptTextParserTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(calendar: utcCalendar, timeZone: .gmt, year: year, month: month, day: day)
        return try #require(utcCalendar.date(from: components))
    }

    private static func parse(_ text: String) throws -> RoadTaxReceiptFields {
        RoadTaxReceiptTextParser.parse(text, referenceDate: try makeDate(year: 2026, month: 12, day: 5), calendar: utcCalendar)
    }

    /// Bank receipt, values on the row below the header (embedded PDF text order).
    private static let bankRows = """
    BANCA TEST S.p.A.
    TESTCOGNOME TESTNOME
    VIA TEST 1 00000 TESTCITTA
    RICEVUTA
    TESTCITTA, 19/03/2026
    Vi informiamo che è stata disposta l'esecuzione dell'operazione sotto specificata
    A DEBITO (Euro) A CREDITO (Euro) VALUTA DESCRIZIONE
    -187,45 20/03/2026 PAG. UTENZE VARIE - BOLLO
    DETTAGLI
    PAG. UTENZE VARIE - BOLLO AUTO ACI TARGA: XX000XX
    Dipendenze: 01234 Num. conto: 000012345678
    21.03.2026 Pagina 1 di 1
    """

    /// Same receipt with every cell on its own line (OCR column order).
    private static let bankColumns = """
    RICEVUTA
    TESTCITTA, 19/03/2026
    A DEBITO (Euro)
    A CREDITO (Euro)
    VALUTA
    DESCRIZIONE
    -187,45
    20/03/2026
    PAG. UTENZE VARIE - BOLLO
    21.03.2026
    Pagina 1 di 1
    """

    private static let tobacconist = """
    TABACCHERIA TEST
    PAGAMENTO BOLLO AUTO
    TARGA XX000XX
    DATA 05/11/2026 ORA 10:15
    IMPORTO 172,30
    COMMISSIONE 2,00
    TOTALE 174,30
    """

    private static let pagoPA = """
    ATTESTAZIONE DI PAGAMENTO
    Data pagamento: 30/11/2026
    Importo pagato: € 215,60
    Commissioni: 1,00
    Codice avviso: 000000000000000000
    IUV: 00000000000000000
    """

    @Test("Bank receipt: VALUTA date and debited amount, not the issue or footer date")
    func bankReceiptRows() throws {
        let fields = try Self.parse(Self.bankRows)
        let expected = try Self.makeDate(year: 2026, month: 3, day: 20)
        #expect(fields.paymentDate == expected)
        #expect(fields.amountPaid == 187.45)
    }

    @Test("Bank receipt in OCR column order reads the same values")
    func bankReceiptColumns() throws {
        let fields = try Self.parse(Self.bankColumns)
        let expected = try Self.makeDate(year: 2026, month: 3, day: 20)
        #expect(fields.paymentDate == expected)
        #expect(fields.amountPaid == 187.45)
    }

    @Test("Tobacconist slip: DATA line and TOTALE including the commission")
    func tobacconistSlip() throws {
        let fields = try Self.parse(Self.tobacconist)
        let expected = try Self.makeDate(year: 2026, month: 11, day: 5)
        #expect(fields.paymentDate == expected)
        #expect(fields.amountPaid == 174.3)
    }

    @Test("pagoPA attestation: amount plus separate commission when no total is printed")
    func pagoPAAttestation() throws {
        let fields = try Self.parse(Self.pagoPA)
        let expected = try Self.makeDate(year: 2026, month: 11, day: 30)
        #expect(fields.paymentDate == expected)
        #expect(fields.amountPaid == 216.6)
    }

    @Test("Issue date line is the fallback payment date")
    func placeDateFallback() throws {
        let fields = try Self.parse("RICEVUTA\nTESTCITTA, 19/03/2026\nImporto: 187,45")
        let expected = try Self.makeDate(year: 2026, month: 3, day: 19)
        #expect(fields.paymentDate == expected)
        #expect(fields.amountPaid == 187.45)
    }

    @Test("Footer print date, account number and future dates are never read")
    func trapsAreIgnored() throws {
        let footerOnly = try Self.parse("BANCA TEST S.p.A.\nDipendenze: 01234 Num. conto: 000012345678\n21.03.2026 Pagina 1 di 1")
        #expect(footerOnly.paymentDate == nil)
        #expect(footerOnly.amountPaid == nil)

        let future = try Self.parse("DATA 10/12/2026 ORA 09:00\nTOTALE 174,30")
        #expect(future.paymentDate == nil)
        #expect(future.amountPaid == 174.3)
    }

    @Test("F4: 'Totale commissioni' is not the total paid; importo plus commission is")
    func totalCommissionIsNotTotal() throws {
        let fields = try Self.parse("Data pagamento: 30/11/2026\nImporto: 215,60\nTotale commissioni: 1,00")
        let expected = try Self.makeDate(year: 2026, month: 11, day: 30)
        #expect(fields.paymentDate == expected)
        #expect(fields.amountPaid == 216.6)
    }

    @Test("G2: a commission and its 'Totale commissioni' line are counted once")
    func commissionAndItsTotalCountedOnce() throws {
        let fields = try Self.parse(
            "Data pagamento: 30/11/2026\nImporto: 215,60\nCommissioni: 1,00\nTotale commissioni: 1,00"
        )
        #expect(fields.amountPaid == 216.6)
    }

    @Test("F4: a total smaller than the amount is ignored; a real total after partial totals is read")
    func partialTotals() throws {
        let smallTotal = try Self.parse("IMPORTO 172,30\nTOTALE 2,00")
        #expect(smallTotal.amountPaid == 172.3)

        let realTotal = try Self.parse("Importo pagato: 150,00\nTotale spese: 2,00\nTotale: 152,00")
        #expect(realTotal.amountPaid == 152.0)
    }

    @Test("F7: bank header cells split over several lines still give the debit and the value date")
    func bankHeaderCellsSplit() throws {
        let text = """
        RICEVUTA
        TESTCITTA, 19/03/2026
        A DEBITO
        (Euro)
        A CREDITO
        (Euro)
        VALUTA
        DESCRIZIONE
        -187,45
        20/03/2026
        PAG. UTENZE VARIE - BOLLO
        21.03.2026
        Pagina 1 di 1
        """
        let fields = try Self.parse(text)
        let expected = try Self.makeDate(year: 2026, month: 3, day: 20)
        #expect(fields.amountPaid == 187.45)
        #expect(fields.paymentDate == expected)
    }
}
