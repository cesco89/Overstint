import Foundation

/// Text of a number field read on every keystroke, in the app language (Italian decimal comma works).
enum NumberFieldText: Sendable {
    /// Non-negative finite value of `text`; nil when empty, invalid, negative or not finite.
    static func parse(_ text: String, language: AppLanguage) -> Double? {
        guard let value = DashboardEngine.parseCounterInput(text, locale: L10n.locale(for: language)),
              value.isFinite, value >= 0 else {
            return nil
        }
        return value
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
