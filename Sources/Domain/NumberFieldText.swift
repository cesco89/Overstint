import Foundation

/// Text of a number field read on every keystroke, in the app language (Italian decimal comma works).
/// In Italian, "57.000" (one dot followed by exactly three digits) is a thousands separator: 57000.
enum NumberFieldText: Sendable {
    /// Non-negative finite value of `text`; nil when empty, invalid, negative or not finite.
    static func parse(_ text: String, language: AppLanguage) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if language == .it, isItalianThousandsGrouping(trimmed) {
            return Double(trimmed.replacingOccurrences(of: ".", with: ""))
        }
        guard let value = DashboardEngine.parseCounterInput(text, locale: L10n.locale(for: language)),
              value.isFinite, value >= 0 else {
            return nil
        }
        return value
    }

    /// Italian only: "57.000" (integer part 1-3 digits not starting with 0, one dot, exactly 3 digits, no comma) is
    /// a thousands separator. "12.5", "0.250", "57.00", "1234.567" stay decimals. `DashboardEngine` keeps its own rule.
    static func isItalianThousandsGrouping(_ text: String) -> Bool {
        text.wholeMatch(of: /[1-9][0-9]{0,2}\.[0-9]{3}/) != nil
    }

    /// Text for `value` without grouping separators, so `parse` reads it back unchanged.
    static func format(_ value: Double, language: AppLanguage, maxFractionDigits: Int = 1) -> String {
        let safe = value.isFinite ? max(0, value) : 0
        return safe.formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(0...max(0, maxFractionDigits)))
                .locale(L10n.locale(for: language))
        )
    }
}
