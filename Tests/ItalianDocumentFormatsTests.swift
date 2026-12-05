import Foundation
import Testing
@testable import Overstint

@Suite("ItalianDocumentFormats")
struct ItalianDocumentFormatsTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(calendar: utcCalendar, timeZone: .gmt, year: year, month: month, day: day)
        return try #require(utcCalendar.date(from: components))
    }

    @Test("Italian and dot-decimal amounts parse to positive values")
    func amountsParse() {
        #expect(ItalianDocumentFormats.parseAmount("1.234,56") == 1234.56)
        #expect(ItalianDocumentFormats.parseAmount("1234,56") == 1234.56)
        #expect(ItalianDocumentFormats.parseAmount("€ 85,00") == 85.0)
        #expect(ItalianDocumentFormats.parseAmount("EUR 85,00") == 85.0)
        #expect(ItalianDocumentFormats.parseAmount("85,00 €") == 85.0)
        #expect(ItalianDocumentFormats.parseAmount("-187,45") == 187.45)
        #expect(ItalianDocumentFormats.parseAmount("85.00") == 85.0)
        #expect(ItalianDocumentFormats.parseAmount("6.450.000,00") == 6_450_000.0)
    }

    @Test("Dates, codes, times and integers are not amounts")
    func nonAmounts() {
        #expect(ItalianDocumentFormats.parseAmount("15/03/2026") == nil)
        #expect(ItalianDocumentFormats.parseAmount("15.03.2026") == nil)
        #expect(ItalianDocumentFormats.parseAmount("1234567890") == nil)
        #expect(ItalianDocumentFormats.parseAmount("1.000.000") == nil)
        #expect(ItalianDocumentFormats.parseAmount("1234,5") == nil)
        #expect(ItalianDocumentFormats.parseAmount("ore 10:30") == nil)
    }

    @Test("All amounts of a line are returned left to right")
    func amountsInLine() {
        #expect(ItalianDocumentFormats.amounts(in: "Imposte: 37,38 S.S.N.: 26,25 Totale 343,63") == [37.38, 26.25, 343.63])
    }

    @Test("Dates with slash, dot and dash; impossible days and out-of-range years are rejected")
    func datesParse() throws {
        let calendar = Self.utcCalendar
        let start = try Self.makeDate(year: 2026, month: 3, day: 15)
        let end = try Self.makeDate(year: 2027, month: 3, day: 15)
        let print = try Self.makeDate(year: 2026, month: 3, day: 21)
        let april = try Self.makeDate(year: 2026, month: 4, day: 1)
        #expect(ItalianDocumentFormats.dates(in: "dalle h. 24:00 del 15/03/2026 alle h. 24:00 del 15/03/2027", calendar: calendar) == [start, end])
        #expect(ItalianDocumentFormats.firstDate(in: "21.03.2026 Pagina 1 di 1", calendar: calendar) == print)
        #expect(ItalianDocumentFormats.firstDate(in: "Valuta 15-03-2026", calendar: calendar) == start)
        #expect(ItalianDocumentFormats.firstDate(in: "1/4/2026", calendar: calendar) == april)
        #expect(ItalianDocumentFormats.dates(in: "31/02/2026", calendar: calendar).isEmpty)
        #expect(ItalianDocumentFormats.dates(in: "15/03/1890", calendar: calendar).isEmpty)
    }

    @Test("Label split is case-insensitive and returns trimmed text around the label")
    func splitAtLabel() throws {
        let parts = try #require(ItalianDocumentFormats.split("POLIZZA N°: 1234567890", at: #"polizza\s*n°\s*:"#))
        #expect(parts.before == "")
        #expect(parts.after == "1234567890")
        #expect(ItalianDocumentFormats.split("Agenzia AGENZIA TEST SRL", at: #"agenzia\s*:"#) == nil)
        #expect(ItalianDocumentFormats.contains(#"\bvaluta\b"#, in: "A DEBITO (Euro) VALUTA DESCRIZIONE"))
    }
}
