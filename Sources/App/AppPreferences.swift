import Foundation
import Observation

/// Pure `Sendable` snapshot of notification and periodic odometer-reminder preferences
/// passed across concurrency boundaries into `NotificationScheduler`.
struct NotificationPreferencesSnapshot: Sendable, Hashable, Codable {
    var notificationsEnabled: Bool
    var odometerReminderEnabled: Bool
    var odometerReminderIntervalDays: Int
    var notificationHour: Int

    /// Creates a notification preferences snapshot with standard defaults.
    init(
        notificationsEnabled: Bool = true,
        odometerReminderEnabled: Bool = false,
        odometerReminderIntervalDays: Int = 30,
        notificationHour: Int = 9
    ) {
        self.notificationsEnabled = notificationsEnabled
        self.odometerReminderEnabled = odometerReminderEnabled
        self.odometerReminderIntervalDays = odometerReminderIntervalDays
        self.notificationHour = notificationHour
    }
}

/// Reactive `@MainActor @Observable` preferences store unifying `OverstintFormatters`'s
/// currency/pressure/temperature `UserDefaults` override keys with local notification settings.
@MainActor
@Observable
final class AppPreferences {
    nonisolated static let notificationsEnabledKey = "settings.notificationsEnabled"
    nonisolated static let odometerReminderEnabledKey = "settings.odometerReminderEnabled"
    nonisolated static let odometerReminderIntervalDaysKey = "settings.odometerReminderIntervalDays"
    nonisolated static let notificationHourKey = "settings.notificationHour"

    nonisolated static let defaultOdometerReminderIntervalDays = 30
    nonisolated static let defaultNotificationHour = 9
    nonisolated static let odometerReminderIntervalRange = 1...365
    nonisolated static let notificationHourRange = 0...23

    @ObservationIgnored private let defaultsSuiteName: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isReloading = false

    /// Manual currency code override (`nil` means auto-detect from `Locale`).
    var currencyCodeOverride: String? = nil {
        didSet {
            guard !isReloading else { return }
            let canonical = Self.normalizedCurrencyCode(currencyCodeOverride)
            if currencyCodeOverride != canonical {
                isReloading = true
                currencyCodeOverride = canonical
                isReloading = false
            }
            OverstintFormatters.setCurrencyCodeOverride(canonical, defaultsSuiteName: defaultsSuiteName)
        }
    }

    /// Manual pressure unit override (`nil` means auto-detect from `Locale`).
    var pressureUnitOverride: TrackEngine.PressureUnitPreference? = nil {
        didSet {
            guard !isReloading else { return }
            OverstintFormatters.setPressureUnitOverride(pressureUnitOverride, defaultsSuiteName: defaultsSuiteName)
        }
    }

    /// Manual temperature unit override (`nil` means auto-detect from `Locale`).
    var temperatureUnitOverride: TemperatureUnitPreference? = nil {
        didSet {
            guard !isReloading else { return }
            OverstintFormatters.setTemperatureUnitOverride(temperatureUnitOverride, defaultsSuiteName: defaultsSuiteName)
        }
    }

    /// Master switch enabling local deadline and maintenance notifications.
    var notificationsEnabled: Bool = true {
        didSet {
            guard !isReloading else { return }
            defaults.set(notificationsEnabled, forKey: Self.notificationsEnabledKey)
        }
    }

    /// Enables optional periodic "Update Odometer" local reminders.
    var odometerReminderEnabled: Bool = false {
        didSet {
            guard !isReloading else { return }
            defaults.set(odometerReminderEnabled, forKey: Self.odometerReminderEnabledKey)
        }
    }

    /// Cadence in days (`1...365`) for periodic odometer update reminders.
    var odometerReminderIntervalDays: Int = AppPreferences.defaultOdometerReminderIntervalDays {
        didSet {
            guard !isReloading else { return }
            let clamped = Self.clampedIntervalDays(odometerReminderIntervalDays)
            if odometerReminderIntervalDays != clamped {
                isReloading = true
                odometerReminderIntervalDays = clamped
                isReloading = false
            }
            defaults.set(clamped, forKey: Self.odometerReminderIntervalDaysKey)
        }
    }

    /// Preferred local hour of day (`0...23`) when scheduled notifications fire.
    var notificationHour: Int = AppPreferences.defaultNotificationHour {
        didSet {
            guard !isReloading else { return }
            let clamped = Self.clampedNotificationHour(notificationHour)
            if notificationHour != clamped {
                isReloading = true
                notificationHour = clamped
                isReloading = false
            }
            defaults.set(clamped, forKey: Self.notificationHourKey)
        }
    }

    /// Initializes the preferences store backed by `defaultsSuiteName` (or `.standard` when `nil`).
    init(defaultsSuiteName: String? = nil) {
        self.defaultsSuiteName = defaultsSuiteName
        self.defaults = defaultsSuiteName.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        reloadFromDefaults()
    }

    /// Reloads all overrides and notification preferences from `UserDefaults` without triggering write-back.
    func reloadFromDefaults() {
        isReloading = true
        defer { isReloading = false }

        currencyCodeOverride = Self.normalizedCurrencyCode(
            defaults.string(forKey: OverstintFormatters.currencyCodeOverrideKey)
        )

        if let rawPressure = Self.normalizedNonEmpty(
            defaults.string(forKey: OverstintFormatters.pressureUnitOverrideKey)
        ) {
            pressureUnitOverride = TrackEngine.PressureUnitPreference(rawValue: rawPressure)
        } else {
            pressureUnitOverride = nil
        }

        if let rawTemperature = Self.normalizedNonEmpty(
            defaults.string(forKey: OverstintFormatters.temperatureUnitOverrideKey)
        ) {
            temperatureUnitOverride = TemperatureUnitPreference(rawValue: rawTemperature)
        } else {
            temperatureUnitOverride = nil
        }

        if defaults.object(forKey: Self.notificationsEnabledKey) != nil {
            notificationsEnabled = defaults.bool(forKey: Self.notificationsEnabledKey)
        } else {
            notificationsEnabled = true
        }

        if defaults.object(forKey: Self.odometerReminderEnabledKey) != nil {
            odometerReminderEnabled = defaults.bool(forKey: Self.odometerReminderEnabledKey)
        } else {
            odometerReminderEnabled = false
        }

        if defaults.object(forKey: Self.odometerReminderIntervalDaysKey) != nil {
            odometerReminderIntervalDays = Self.clampedIntervalDays(
                defaults.integer(forKey: Self.odometerReminderIntervalDaysKey)
            )
        } else {
            odometerReminderIntervalDays = Self.defaultOdometerReminderIntervalDays
        }

        if defaults.object(forKey: Self.notificationHourKey) != nil {
            notificationHour = Self.clampedNotificationHour(
                defaults.integer(forKey: Self.notificationHourKey)
            )
        } else {
            notificationHour = Self.defaultNotificationHour
        }
    }

    /// Returns the effective currency code (`currencyCodeOverride` if set, otherwise auto-detected from `locale`).
    func effectiveCurrencyCode(locale: Locale = .current) -> String {
        currencyCodeOverride ?? OverstintFormatters.detectedCurrencyCode(locale: locale)
    }

    /// Returns the effective pressure unit (`pressureUnitOverride` if set, otherwise auto-detected from `locale`).
    func effectivePressureUnit(locale: Locale = .current) -> TrackEngine.PressureUnitPreference {
        pressureUnitOverride ?? OverstintFormatters.detectedPressureUnit(locale: locale)
    }

    /// Returns the effective temperature unit (`temperatureUnitOverride` if set, otherwise auto-detected from `locale`).
    func effectiveTemperatureUnit(locale: Locale = .current) -> TemperatureUnitPreference {
        temperatureUnitOverride ?? OverstintFormatters.detectedTemperatureUnit(locale: locale)
    }

    /// Formats a monetary amount using the active override or locale-detected currency.
    func formatCurrency(_ amount: Double, locale: Locale = .current) -> String {
        OverstintFormatters.currency(
            amount,
            currencyCode: effectiveCurrencyCode(locale: locale),
            locale: locale,
            defaultsSuiteName: defaultsSuiteName
        )
    }

    /// Converts canonical `bar` pressure to the active unit and formats with localized unit symbol.
    func formatPressure(
        fromBar bar: Double,
        locale: Locale = .current,
        bundle: Bundle = .main
    ) -> String {
        OverstintFormatters.pressure(
            fromBar: bar,
            pressureUnit: effectivePressureUnit(locale: locale),
            locale: locale,
            defaultsSuiteName: defaultsSuiteName,
            bundle: bundle
        )
    }

    /// Converts canonical `bar` pressure into the user's active pressure unit.
    func convertPressureFromBar(_ bar: Double, locale: Locale = .current) -> Double {
        TrackEngine.convertPressureFromBar(bar, to: effectivePressureUnit(locale: locale))
    }

    /// Converts a pressure reading in the user's active pressure unit back to canonical `bar`.
    func convertPressureToBar(_ value: Double, locale: Locale = .current) -> Double {
        TrackEngine.convertPressureToBar(value, from: effectivePressureUnit(locale: locale))
    }

    /// Converts canonical `°C` temperature to the active unit and formats with localized unit symbol.
    func formatTemperature(
        fromCelsius celsius: Double,
        locale: Locale = .current,
        bundle: Bundle = .main
    ) -> String {
        OverstintFormatters.temperature(
            fromCelsius: celsius,
            temperatureUnit: effectiveTemperatureUnit(locale: locale),
            locale: locale,
            defaultsSuiteName: defaultsSuiteName,
            bundle: bundle
        )
    }

    /// Converts canonical `°C` temperature into the user's active temperature unit.
    func convertTemperatureFromCelsius(_ celsius: Double, locale: Locale = .current) -> Double {
        OverstintFormatters.convertTemperatureFromCelsius(
            celsius,
            to: effectiveTemperatureUnit(locale: locale)
        )
    }

    /// Converts a temperature reading in the user's active temperature unit back to canonical `°C`.
    func convertTemperatureToCelsius(_ value: Double, locale: Locale = .current) -> Double {
        OverstintFormatters.convertTemperatureToCelsius(
            value,
            from: effectiveTemperatureUnit(locale: locale)
        )
    }

    /// Returns an immutable `Sendable` snapshot of notification preferences for background scheduling.
    var notificationPreferencesSnapshot: NotificationPreferencesSnapshot {
        NotificationPreferencesSnapshot(
            notificationsEnabled: notificationsEnabled,
            odometerReminderEnabled: odometerReminderEnabled,
            odometerReminderIntervalDays: odometerReminderIntervalDays,
            notificationHour: notificationHour
        )
    }

    // MARK: - Private Normalization & Clamping Helpers

    nonisolated private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    nonisolated private static func normalizedCurrencyCode(_ raw: String?) -> String? {
        normalizedNonEmpty(raw)?.uppercased()
    }

    nonisolated private static func clampedIntervalDays(_ days: Int) -> Int {
        min(odometerReminderIntervalRange.upperBound, max(odometerReminderIntervalRange.lowerBound, days))
    }

    nonisolated private static func clampedNotificationHour(_ hour: Int) -> Int {
        min(notificationHourRange.upperBound, max(notificationHourRange.lowerBound, hour))
    }
}
