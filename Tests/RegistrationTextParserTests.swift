import Foundation
import Testing
@testable import Overstint

@Suite("RegistrationTextParser")
struct RegistrationTextParserTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day
        )
        return try #require(utcCalendar.date(from: components))
    }

    private static func referenceDate() throws -> Date {
        try makeDate(year: 2026, month: 12, day: 5)
    }

    private static func parse(_ text: String) throws -> RegistrationTextFields {
        RegistrationTextParser.parse(text, referenceDate: try referenceDate(), calendar: utcCalendar)
    }

    private static let fixtureA = """
    REPUBBLICA ITALIANA
    (A) XX000XX
    (B) 01.02.2020
    (C.1.1) TESTCOGNOME
    (C.1.2) TESTNOME
    15.06.1980
    (I) 10.03.2021
    (D.1) BRAND
    (D.3) BRAND MODEL X
    (E) ZZZ00000000000000
    (V.9) 134/2014/UE
    """

    private static let fixtureB = """
    (C.1.1) TESTCOGNOME TESTNOME
    NATO IL 15.06.1980
    (B)
    01.02.2020
    (I) 10.03.2021
    (D.1) BRAND
    (D.3)
    BRAND MODEL X
    """

    private static let fixtureC = """
    (A) XX000XX
    (C.1.1) TESTCOGNOME TESTNOME
    15.06.1980
    (I) 10.03.2021
    (D.1) BRAND
    """

    private static let fixtureD = """
    B) 01/02/2020
    (D.1) Brand
    (D.3) Brand Model X
    """

    private static let fixtureE = """
    (B) 31.02.2020
    (I) 10.03.2021
    """

    private static let fixtureF = "(B) 01.01.2030"

    private static let fixtureG = """
    (B) 31.02.2020
    (B) 01.02.2020
    """

    private static let fixtureG2 = """
    (B) 03.04.2019
    (B) 01.02.2020
    """

    private static let fixtureH = """
    (B)
    (C.1.1) TESTCOGNOME TESTNOME
    15.06.1980
    """

    private static let fixtureI = """
    (B) (I) 10.03.2021
    (D.1) BRAND (D.2) TYPE1
    (D.3) BRAND MODEL X (D.2) TYPE1
    """

    private static let fixtureJ = "(B) 01.02.2020 (I) 10.03.2021"

    private static let fixtureK = """
    (8) 01.02.2020
    (C.1.1) TESTCOGNOME TESTNOME
    15.06.1980
    """

    private static let fixtureL = """
    (C.1.1) TESTCOGNOME TESTNOME
    15.06.1980
    (b)
    01.02.2020
    """

    private static let fixtureM = """
    (B) (I) 10.03.2021
    01.02.2020
    (D.1) (D.2) TYPE1
    BRAND
    """

    @Test("Reads (B), (D.1) and (D.3) on the same or following lines")
    func markerFields() throws {
        let expectedDate = try Self.makeDate(year: 2020, month: 2, day: 1)

        for fixture in [Self.fixtureA, Self.fixtureB] {
            let fields = try Self.parse(fixture)
            #expect(fields.registrationDate == expectedDate)
            #expect(fields.brand == "BRAND")
            #expect(fields.model == "MODEL X")
        }

        let mixedCase = try Self.parse(Self.fixtureD)
        #expect(mixedCase.registrationDate == expectedDate)
        #expect(mixedCase.brand == "Brand")
        #expect(mixedCase.model == "Model X")
    }

    @Test("Never selects unlabelled, impossible or future dates")
    func rejectedDates() throws {
        let unlabelled = try Self.parse(Self.fixtureC)
        #expect(unlabelled.registrationDate == nil)
        #expect(unlabelled.brand == "BRAND")
        #expect(unlabelled.model == nil)

        for fixture in [Self.fixtureE, Self.fixtureF, Self.fixtureH] {
            let fields = try Self.parse(fixture)
            #expect(fields.registrationDate == nil)
        }
    }

    @Test("First valid (B) date wins")
    func firstValidDate() throws {
        let skippingInvalid = try Self.parse(Self.fixtureG)
        let expectedAfterInvalid = try Self.makeDate(year: 2020, month: 2, day: 1)
        #expect(skippingInvalid.registrationDate == expectedAfterInvalid)

        let firstOfTwo = try Self.parse(Self.fixtureG2)
        let expectedFirst = try Self.makeDate(year: 2019, month: 4, day: 3)
        #expect(firstOfTwo.registrationDate == expectedFirst)
    }

    @Test("Strips the brand prefix only on a word boundary")
    func brandPrefix() {
        #expect(RegistrationTextParser.stripBrandPrefix(model: "BRAND MODEL X", brand: "BRAND") == "MODEL X")
        #expect(RegistrationTextParser.stripBrandPrefix(model: "BRAND-MODEL X", brand: "Brand") == "MODEL X")
        #expect(RegistrationTextParser.stripBrandPrefix(model: "BRANDON 500", brand: "BRAND") == "BRANDON 500")
        #expect(RegistrationTextParser.stripBrandPrefix(model: "BRAND", brand: "BRAND") == nil)
        #expect(RegistrationTextParser.stripBrandPrefix(model: "MODEL X", brand: nil) == "MODEL X")
        #expect(RegistrationTextParser.stripBrandPrefix(model: nil, brand: "BRAND") == nil)
    }

    @Test("Deterministic fields win over AI fields and the AI year is ignored")
    func mergePrefersDeterministic() throws {
        let ai = ParsedRegistrationDocument(
            brand: "BRAND",
            model: "BRAND MODEL X",
            year: 1980,
            licensePlate: "XX000XX",
            vin: "ZZZ00000000000000",
            registrationDate: try Self.makeDate(year: 1980, month: 6, day: 15)
        )
        let referenceDate = try Self.referenceDate()
        let deterministic = try Self.parse(Self.fixtureA)
        let result = RegistrationTextParser.merge(
            deterministic: deterministic,
            ai: ai,
            ocrText: Self.fixtureA,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let merged = try #require(result)
        let expectedDate = try Self.makeDate(year: 2020, month: 2, day: 1)

        #expect(merged.registrationDate == expectedDate)
        #expect(merged.year == 2020)
        #expect(merged.model == "MODEL X")
        #expect(merged.licensePlate == "XX000XX")
        #expect(merged.vin == "ZZZ00000000000000")
    }

    @Test("The AI registration date is never used")
    func mergeIgnoresAIDate() throws {
        let expectedDate = try Self.makeDate(year: 2020, month: 2, day: 1)
        let ai = ParsedRegistrationDocument(
            brand: nil,
            model: nil,
            year: 1999,
            licensePlate: "XX000XX",
            vin: nil,
            registrationDate: expectedDate
        )

        let referenceDate = try Self.referenceDate()

        let presentResult = RegistrationTextParser.merge(
            deterministic: RegistrationTextFields(),
            ai: ai,
            ocrText: Self.fixtureA,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let present = try #require(presentResult)
        #expect(present.registrationDate == nil)
        #expect(present.year == nil)
        #expect(present.licensePlate == "XX000XX")

        let absentResult = RegistrationTextParser.merge(
            deterministic: RegistrationTextFields(),
            ai: ai,
            ocrText: Self.fixtureC,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let absent = try #require(absentResult)
        #expect(absent.registrationDate == nil)
        #expect(absent.year == nil)

        let empty = RegistrationTextParser.merge(
            deterministic: RegistrationTextFields(),
            ai: nil,
            ocrText: "NOTHING",
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(empty == nil)

        let aiBirth = ParsedRegistrationDocument(
            brand: nil,
            model: nil,
            year: 1999,
            licensePlate: "XX000XX",
            vin: nil,
            registrationDate: try Self.makeDate(year: 1980, month: 6, day: 15)
        )
        let birthResult = RegistrationTextParser.merge(
            deterministic: RegistrationTextFields(),
            ai: aiBirth,
            ocrText: Self.fixtureC,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let birth = try #require(birthResult)
        #expect(birth.registrationDate == nil)
        #expect(birth.year == nil)
    }

    @Test("Same-line values stop at the next field marker")
    func sameLineStopsAtNextMarker() throws {
        let merged = try Self.parse(Self.fixtureI)
        #expect(merged.registrationDate == nil)
        #expect(merged.brand == "BRAND")
        #expect(merged.model == "MODEL X")

        let bothDates = try Self.parse(Self.fixtureJ)
        let expected = try Self.makeDate(year: 2020, month: 2, day: 1)
        #expect(bothDates.registrationDate == expected)

        let laterField = try Self.parse(Self.fixtureM)
        #expect(laterField.registrationDate == nil)
        #expect(laterField.brand == nil)
    }

    @Test("OCR look-alikes of (B) are read with the same rules")
    func lookalikeMarkers() throws {
        let expected = try Self.makeDate(year: 2020, month: 2, day: 1)
        let digitMarker = try Self.parse(Self.fixtureK)
        let lowercaseMarker = try Self.parse(Self.fixtureL)
        #expect(digitMarker.registrationDate == expected)
        #expect(lowercaseMarker.registrationDate == expected)
        // No (B) and no look-alike: the birth date is never picked.
        let unmarked = try Self.parse(Self.fixtureC)
        #expect(unmarked.registrationDate == nil)
    }
}
