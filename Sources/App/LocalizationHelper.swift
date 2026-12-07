import Foundation

/// Supported application languages backed by `Localizable.xcstrings` and `InfoPlist.xcstrings`.
public enum AppLanguage: String, CaseIterable, Sendable, Hashable, Codable {
    case en
    case it
}

/// Nonisolated localization helpers supporting both runtime active-locale resolution
/// and explicit `en`/`it` `.lproj` sub-bundle lookups for domain engines, PDF export, and tests.
public enum L10n: Sendable {
    /// Returns the `.lproj` bundle for an explicit language when present, falling back to `baseBundle`.
    public nonisolated static func bundle(for language: AppLanguage?, baseBundle: Bundle = .main) -> Bundle {
        guard let language,
              let path = baseBundle.path(forResource: language.rawValue, ofType: "lproj"),
              let localizedBundle = Bundle(path: path) else {
            return baseBundle
        }
        return localizedBundle
    }

    /// Returns an explicit `Locale` for the requested language, or `.current` when unspecified.
    public nonisolated static func locale(for language: AppLanguage?) -> Locale {
        language.map { Locale(identifier: $0.rawValue) } ?? .current
    }

    /// Locale for user-visible dates and numbers (Phase 4, Q3): the app language plus the device region.
    /// Returns `current` unchanged when it already uses `language`, so user settings such as the
    /// 24-hour clock are kept. Number PARSING keeps using `locale(for:)`.
    public nonisolated static func displayLocale(
        for language: AppLanguage?,
        current: Locale = .current
    ) -> Locale {
        guard let language else { return current }
        if current.language.languageCode?.identifier == language.rawValue {
            return current
        }
        guard let regionCode = current.region?.identifier else {
            return Locale(identifier: language.rawValue)
        }
        return Locale(identifier: "\(language.rawValue)_\(regionCode)")
    }

    /// Resolves a localized string for `key` from the target language `.lproj` bundle (or `baseBundle`).
    public nonisolated static func string(
        _ key: String,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> String {
        self.bundle(for: language, baseBundle: bundle)
            .localizedString(forKey: key, value: nil, table: nil)
    }

    /// Formats a localized template string using the resolved language bundle and locale.
    public nonisolated static func format(
        _ key: String,
        language: AppLanguage? = nil,
        bundle: Bundle = .main,
        _ arguments: CVarArg...
    ) -> String {
        format(key, language: language, bundle: bundle, arguments: arguments)
    }

    /// Formats a localized template string from an explicit `CVarArg` array.
    public nonisolated static func format(
        _ key: String,
        language: AppLanguage? = nil,
        bundle: Bundle = .main,
        arguments: [CVarArg]
    ) -> String {
        let template = string(key, language: language, bundle: bundle)
        return String(format: template, locale: locale(for: language), arguments: arguments)
    }

    /// Maps a `Locale` to the active app language (`it` when identifier starts with `"it"`, else `en`).
    public nonisolated static func activeAppLanguage(locale: Locale = .current) -> AppLanguage {
        if let identifier = locale.language.languageCode?.identifier,
           identifier.lowercased().hasPrefix("it") {
            return .it
        }
        return .en
    }
}
