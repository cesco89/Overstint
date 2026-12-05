import Foundation
import SwiftData

/// Runs the single-entry deadline merge (`DeadlineUniqueness`) with a localized note for the cost of
/// removed duplicates that had no document. Called at launch and after a backup restore, always
/// before notifications are rescheduled.
enum DeadlineMergeRunner {
    /// Returns the number of removed duplicates. On a save failure nothing changes (rollback)
    /// and the merge runs again at the next launch.
    @MainActor
    @discardableResult
    static func run(
        in context: ModelContext,
        preferences: AppPreferences,
        language: AppLanguage
    ) async -> Int {
        let locale = L10n.locale(for: language)
        let currencyCode = preferences.effectiveCurrencyCode()
        do {
            return try DeadlineUniqueness.mergeAllDuplicates(in: context) { duplicate in
                noteLine(for: duplicate, locale: locale, currencyCode: currencyCode, language: language)
            }
        } catch {
            return 0
        }
    }

    /// "Merged duplicate: Road Tax, due 30 Sep 2025, cost €200.00" (localized).
    static func noteLine(
        for duplicate: DocumentDeadline,
        locale: Locale,
        currencyCode: String,
        language: AppLanguage
    ) -> String {
        L10n.format(
            "deadline.merge.note_format",
            language: language,
            duplicate.title,
            duplicate.expiryDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)),
            (duplicate.estimatedCost ?? 0).formatted(.currency(code: currencyCode).locale(locale))
        )
    }
}
