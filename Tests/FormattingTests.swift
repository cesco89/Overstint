import Foundation
import Testing
@testable import Overstint

@Suite("Formatting (Phase 4)")
struct FormattingTests {
    /// 7 Dec 2026 12:00 UTC: the same calendar day in every time zone from UTC-11 to UTC+11.
    static let sampleDate = Date(timeIntervalSince1970: 1_796_644_800)
    static let itIT = Locale(identifier: "it_IT")
    static let enUS = Locale(identifier: "en_US")
    static let enGB = Locale(identifier: "en_GB")

    @Test("Display locale keeps the current locale when the language matches")
    func displayLocaleKeepsCurrentLocale() {
        #expect(L10n.displayLocale(for: .it, current: Self.itIT).identifier == "it_IT")
        #expect(L10n.displayLocale(for: .en, current: Self.enUS).identifier == "en_US")
        #expect(L10n.displayLocale(for: nil, current: Self.itIT).identifier == "it_IT")
    }

    @Test("Display locale combines the app language with the device region")
    func displayLocaleUsesDeviceRegion() {
        #expect(L10n.displayLocale(for: .en, current: Self.itIT).identifier == "en_IT")
        #expect(L10n.displayLocale(for: .it, current: Self.enUS).identifier == "it_US")
        #expect(L10n.displayLocale(for: .en, current: Locale(identifier: "it")).identifier == "en")
    }

    @Test("Parsing locale is unchanged")
    func parsingLocaleUnchanged() {
        #expect(L10n.locale(for: .it).identifier == "it")
        #expect(L10n.locale(for: .en).identifier == "en")
    }

    @Test("Dates use one style per use")
    func datesUseOneStyle() {
        #expect(OverstintFormatters.date(Self.sampleDate, locale: Self.itIT) == "7 dic 2026")
        #expect(OverstintFormatters.date(Self.sampleDate, locale: Self.enUS) == "Dec 7, 2026")
        let regional = OverstintFormatters.date(
            Self.sampleDate,
            locale: L10n.displayLocale(for: .en, current: Locale(identifier: "fr_GB"))
        )
        #expect(regional == OverstintFormatters.date(Self.sampleDate, locale: Self.enGB))
        #expect(regional.hasPrefix("7 "))
        #expect(OverstintFormatters.monthYear(Self.sampleDate, locale: Self.itIT) == "dicembre 2026")
        #expect(OverstintFormatters.monthYear(Self.sampleDate, locale: Self.enUS) == "December 2026")
        #expect(OverstintFormatters.dateTime(Self.sampleDate, locale: Self.itIT).hasPrefix("7 dic 2026"))
        let time = OverstintFormatters.time(Self.sampleDate, locale: Self.itIT)
        #expect(time.contains(":"))
        #expect(!time.contains("2026"))
    }

    @Test("Numbers follow the locale")
    func numbersFollowLocale() {
        #expect(OverstintFormatters.counter(57_000.5, unit: .kilometers, locale: Self.itIT, language: .it) == "57.000,5 km")
        #expect(OverstintFormatters.counter(57_000.5, unit: .kilometers, locale: Self.enUS, language: .en) == "57,000.5 km")
        #expect(OverstintFormatters.counter(-3, unit: .kilometers, locale: Self.itIT, language: .it) == "0 km")
        #expect(OverstintFormatters.counter(1.5, unit: .hours, locale: Self.itIT, language: .it) == "1,5 ore")
        #expect(
            OverstintFormatters.counter(1.5, unit: .hours, language: .it)
                == OverstintFormatters.counter(1.5, unit: .hours, locale: L10n.displayLocale(for: .it), language: .it)
        )
        #expect(OverstintFormatters.percent(0.85, locale: Self.itIT) == "85%")
        #expect(OverstintFormatters.percent(0.85, locale: Self.enUS) == "85%")
        #expect(OverstintFormatters.multiplier(2.5, locale: Self.itIT, language: .it) == "2,5x")
        #expect(OverstintFormatters.multiplier(2.5, locale: Self.enUS, language: .en) == "2.5x")
        #expect(OverstintFormatters.multiplier(2, locale: Self.itIT, language: .it) == "2x")
    }

    @Test("An amount shown as 1 hour uses the singular unit (Phase 5.1)")
    func singularHour() {
        #expect(OverstintFormatters.counter(1, unit: .hours, locale: Self.itIT, language: .it) == "1 ora")
        #expect(OverstintFormatters.counter(1, unit: .hours, locale: Self.enUS, language: .en) == "1 hr")
        #expect(OverstintFormatters.counter(2, unit: .hours, locale: Self.itIT, language: .it) == "2 ore")
        #expect(OverstintFormatters.counter(0, unit: .hours, locale: Self.enUS, language: .en) == "0 hrs")
        #expect(OverstintFormatters.counter(1, unit: .kilometers, locale: Self.itIT, language: .it) == "1 km")
        #expect(UsageUnit.hours.shortUnitLocalizationKey(forAmount: 0.96) == "unit.hour")
        #expect(UsageUnit.hours.shortUnitLocalizationKey(forAmount: 1.5) == "unit.hours")
        #expect(UsageUnit.kilometers.shortUnitLocalizationKey(forAmount: 1) == "unit.km")
    }
}
