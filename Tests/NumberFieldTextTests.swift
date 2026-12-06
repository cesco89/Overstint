import Foundation
import Testing
@testable import Overstint

@Suite("NumberFieldText")
struct NumberFieldTextTests {
    @Test("Reads whole and decimal values in Italian and English")
    func readsValues() {
        #expect(NumberFieldText.parse("57000", language: .it) == 57_000)
        #expect(NumberFieldText.parse(" 57000 ", language: .it) == 57_000)
        #expect(NumberFieldText.parse("57000,5", language: .it) == 57_000.5)
        #expect(NumberFieldText.parse("57.000,5", language: .it) == 57_000.5)
        #expect(NumberFieldText.parse("57000.5", language: .en) == 57_000.5)
        #expect(NumberFieldText.parse("57,000.5", language: .en) == 57_000.5)
    }

    @Test("Rejects empty, invalid and negative input")
    func rejectsInvalid() {
        #expect(NumberFieldText.parse("", language: .it) == nil)
        #expect(NumberFieldText.parse("   ", language: .en) == nil)
        #expect(NumberFieldText.parse("abc", language: .it) == nil)
        #expect(NumberFieldText.parse("-5", language: .it) == nil)
        #expect(NumberFieldText.parse("12.3.4", language: .it) == nil)
    }

    @Test("Formats without grouping and reads back")
    func formatsAndReadsBack() {
        #expect(NumberFieldText.format(57_000, language: .it) == "57000")
        #expect(NumberFieldText.format(57_000.5, language: .it) == "57000,5")
        #expect(NumberFieldText.format(57_000.5, language: .en) == "57000.5")
        #expect(NumberFieldText.format(-3, language: .it) == "0")
        #expect(NumberFieldText.format(.nan, language: .en) == "0")
        for value in [0, 12_500, 27_000, 30_000, 57_000, 57_010.5] as [Double] {
            for language in [AppLanguage.it, AppLanguage.en] {
                let text = NumberFieldText.format(value, language: language)
                #expect(NumberFieldText.parse(text, language: language) == value)
            }
        }
    }

    @Test("Italian dot with three digits is a thousands separator")
    func italianThousandsSeparator() {
        #expect(NumberFieldText.parse("57.000", language: .it) == 57_000)
        #expect(NumberFieldText.parse(" 57.000 ", language: .it) == 57_000)
        #expect(NumberFieldText.parse("12.500", language: .it) == 12_500)
        #expect(NumberFieldText.parse("8.000", language: .it) == 8_000)
        #expect(NumberFieldText.parse("1.000", language: .it) == 1_000)
        #expect(NumberFieldText.parse("999.999", language: .it) == 999_999)
    }

    @Test("Other dotted Italian texts stay decimals")
    func italianOtherDottedTexts() {
        #expect(NumberFieldText.parse("12.5", language: .it) == 12.5)
        #expect(NumberFieldText.parse("0.250", language: .it) == 0.25)
        #expect(NumberFieldText.parse("57.00", language: .it) == 57)
        #expect(NumberFieldText.parse("57.0", language: .it) == 57)
        #expect(NumberFieldText.parse("1234.567", language: .it) == 1_234.567)
        #expect(NumberFieldText.parse("57.0000", language: .it) == 57)
        #expect(NumberFieldText.parse("-57.000", language: .it) == nil)
        #expect(NumberFieldText.parse("57.000,5", language: .it) == 57_000.5)
        #expect(NumberFieldText.parse("1.234.567", language: .it) == 1_234_567)
    }

    @Test("English and the odometer parser are unchanged")
    func englishAndOdometerUnchanged() {
        #expect(NumberFieldText.parse("57.000", language: .en) == 57)
        #expect(DashboardEngine.parseCounterInput("12.500", locale: Locale(identifier: "it_IT")) == 12.5)
        #expect(NumberFieldText.isItalianThousandsGrouping("0.250") == false)
        #expect(NumberFieldText.isItalianThousandsGrouping("12.5") == false)
        #expect(NumberFieldText.isItalianThousandsGrouping("57.000") == true)
    }
}
