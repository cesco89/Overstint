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
        for value in [0, 27_000, 30_000, 57_010.5] as [Double] {
            for language in [AppLanguage.it, AppLanguage.en] {
                let text = NumberFieldText.format(value, language: language)
                #expect(NumberFieldText.parse(text, language: language) == value)
            }
        }
    }
}
