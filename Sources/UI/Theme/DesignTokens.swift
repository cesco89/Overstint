import Foundation
import SwiftUI
import UIKit

/// Standard spacing and corner-radius tokens across Overstint UI surfaces.
enum OverstintSpacing: Sendable {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let cardCornerRadius: CGFloat = 20
    static let controlCornerRadius: CGFloat = 14
}

/// High-contrast, large-touch-target tokens shared by track paddock and Pit Mode views.
enum PitModeTokens: Sendable {
    static let minTouchTarget: CGFloat = 52
    static let cardPadding: CGFloat = 16
    static let statFontSize: CGFloat = 28
    static let highContrastBackground: Color = .black
    static let highContrastForeground: Color = .white
}

// MARK: - Semantic Model Colors & Icons

extension WearStatus {
    /// Semantic traffic-light SwiftUI tint for wear badges and progress indicators.
    var color: Color {
        switch self {
        case .paused: .secondary
        case .ok: .green
        case .warning: .orange
        case .overdue: .red
        }
    }

    /// Standard SF Symbol icon matching this wear status.
    var systemImage: String {
        switch self {
        case .paused: "pause.circle.fill"
        case .ok: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .overdue: "exclamationmark.octagon.fill"
        }
    }

    /// Severity ordering used when summarizing the worst wear state across a vehicle's components.
    var severityRank: Int {
        switch self {
        case .paused: 0
        case .ok: 1
        case .warning: 2
        case .overdue: 3
        }
    }
}

extension ServiceCategory {
    /// Semantic SwiftUI tint distinguishing ordinary service, unexpected repairs, and warranty claims.
    var color: Color {
        switch self {
        case .ordinary: .blue
        case .generalMaintenance: .indigo
        case .unexpectedRepair: .orange
        case .warranty: .teal
        }
    }

    /// Standard SF Symbol icon representing this service category.
    var systemImage: String {
        switch self {
        case .ordinary: "wrench.and.screwdriver.fill"
        case .generalMaintenance: "wrench.adjustable.fill"
        case .unexpectedRepair: "exclamationmark.triangle.fill"
        case .warranty: "checkmark.shield.fill"
        }
    }
}

extension ComponentCategory {
    /// Standard SF Symbol icon representing this component category.
    var systemImage: String {
        switch self {
        case .serviceTagliando: "wrench.and.screwdriver.fill"
        case .brakePadsFront: "circle.circle.fill"
        case .brakePadsRear: "circle.circle"
        case .tiresFront: "circle.inset.filled"
        case .tiresRear: "record.circle.fill"
        case .tireSetSummer: "sun.max.fill"
        case .tireSetWinter: "snowflake"
        case .chainDrive: "link"
        case .brakeFluid: "drop.fill"
        case .suspensionFork: "arrow.up.and.down.circle.fill"
        case .suspensionShock: "arrow.up.and.down.circle"
        case .valveClearance: "slider.horizontal.3"
        case .clutch: "gearshape.2.fill"
        case .battery: "battery.100"
        case .sparkPlugs: "bolt.fill"
        case .timingBelt: "arrow.triangle.2.circlepath"
        case .custom: "wrench.fill"
        }
    }
}

extension TrackUsageMode {
    /// Standard SF Symbol icon representing road vs track usage profile.
    var systemImage: String {
        switch self {
        case .roadOnly: "road.lanes"
        case .mixedRoadAndTrack: "flag.checkered.2.crossed"
        case .trackOnly: "flag.checkered"
        }
    }
}

// MARK: - Hex Color Helpers & Vehicle Accent Palette

extension Color {
    /// Parses `#RRGGBB`, `RRGGBB`, or `#RRGGBBAA` hex strings into an sRGB SwiftUI `Color`,
    /// falling back to `fallback` when the string is malformed.
    init(
        hex: String,
        fallback: Color = Color(
            .sRGB,
            red: 10.0 / 255.0,
            green: 132.0 / 255.0,
            blue: 1.0,
            opacity: 1.0
        )
    ) {
        guard let components = Self.parseRGBAComponents(from: hex) else {
            self = fallback
            return
        }
        self.init(
            .sRGB,
            red: components.red,
            green: components.green,
            blue: components.blue,
            opacity: components.alpha
        )
    }

    /// Formats this color as an uppercase `#RRGGBB` sRGB hex string via `UIColor`.
    var hexString: String {
        let uiColor = UIColor(self)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        if uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            let r = Int((max(0, min(1, red)) * 255).rounded())
            let g = Int((max(0, min(1, green)) * 255).rounded())
            let b = Int((max(0, min(1, blue)) * 255).rounded())
            return String(format: "#%02X%02X%02X", r, g, b)
        }

        var white: CGFloat = 0
        if uiColor.getWhite(&white, alpha: &alpha) {
            let v = Int((max(0, min(1, white)) * 255).rounded())
            return String(format: "#%02X%02X%02X", v, v, v)
        }

        return VehicleAccentPalette.defaultHex
    }

    /// Returns a contrast-safe foreground color for Light/Dark Liquid Glass pill badges,
    /// deepening bright Light-mode hues (such as cyan, green, or orange) and boosting translucent grays.
    @MainActor
    func adaptiveGlassForeground(for colorScheme: ColorScheme) -> Color {
        let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        let resolved = UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))

        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        if resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            let effectiveAlpha = alpha < 0.85 ? 0.85 : alpha
            if colorScheme == .light {
                let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
                if luminance > 0.36 {
                    let scale: CGFloat = 0.72
                    return Color(
                        .sRGB,
                        red: Double(red * scale),
                        green: Double(green * scale),
                        blue: Double(blue * scale),
                        opacity: Double(effectiveAlpha)
                    )
                }
            }
            if effectiveAlpha != alpha {
                return Color(
                    .sRGB,
                    red: Double(red),
                    green: Double(green),
                    blue: Double(blue),
                    opacity: Double(effectiveAlpha)
                )
            }
            return self
        }

        var white: CGFloat = 0
        if resolved.getWhite(&white, alpha: &alpha) {
            let effectiveAlpha = alpha < 0.85 ? 0.85 : alpha
            if effectiveAlpha != alpha {
                return Color(
                    .sRGB,
                    red: Double(white),
                    green: Double(white),
                    blue: Double(white),
                    opacity: Double(effectiveAlpha)
                )
            }
        }

        return self
    }

    private static func parseRGBAComponents(
        from rawHex: String
    ) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        var sanitized = rawHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if sanitized.hasPrefix("#") {
            sanitized.removeFirst()
        }

        guard sanitized.count == 6 || sanitized.count == 8,
              let value = UInt64(sanitized, radix: 16)
        else {
            return nil
        }

        if sanitized.count == 6 {
            let r = Double((value & 0xFF0000) >> 16) / 255.0
            let g = Double((value & 0x00FF00) >> 8) / 255.0
            let b = Double(value & 0x0000FF) / 255.0
            return (r, g, b, 1.0)
        } else {
            let r = Double((value & 0xFF000000) >> 24) / 255.0
            let g = Double((value & 0x00FF0000) >> 16) / 255.0
            let b = Double((value & 0x0000FF00) >> 8) / 255.0
            let a = Double(value & 0x000000FF) / 255.0
            return (r, g, b, a)
        }
    }
}

/// Curated accent swatch selectable for vehicle studio backdrops and silhouettes.
struct AccentSwatch: Identifiable, Sendable, Hashable {
    let id: String
    let hex: String
    let labelKey: String

    /// SwiftUI `Color` representation of `hex`.
    var color: Color {
        Color(hex: hex)
    }
}

/// Curated palette of vehicle studio accent colors.
enum VehicleAccentPalette: Sendable {
    static let defaultHex = "#0A84FF"

    static let swatches: [AccentSwatch] = [
        AccentSwatch(id: "blue", hex: "#0A84FF", labelKey: "accent.blue"),
        AccentSwatch(id: "red", hex: "#FF3B30", labelKey: "accent.red"),
        AccentSwatch(id: "green", hex: "#30D158", labelKey: "accent.green"),
        AccentSwatch(id: "orange", hex: "#FF9F0A", labelKey: "accent.orange"),
        AccentSwatch(id: "indigo", hex: "#5E5CE6", labelKey: "accent.indigo"),
        AccentSwatch(id: "purple", hex: "#AF52DE", labelKey: "accent.purple"),
        AccentSwatch(id: "cyan", hex: "#64D2FF", labelKey: "accent.cyan"),
        AccentSwatch(id: "graphite", hex: "#8E8E93", labelKey: "accent.graphite")
    ]

    /// Finds the matching curated swatch for a hex string, normalizing case and `#` prefix.
    static func swatch(forHex hex: String) -> AccentSwatch? {
        let normalized = Color(hex: hex).hexString.uppercased()
        return swatches.first { $0.hex.uppercased() == normalized }
    }
}

// MARK: - iOS 26 Liquid Glass & Grouped Card Surface Helpers

private struct OverstintGlassPillModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool
    let borderTint: Color?

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let baseGlass: Glass = tint.map { .regular.tint($0) } ?? .regular
        let configuredGlass = interactive ? baseGlass.interactive() : baseGlass
        let resolvedBorder: Color = borderTint.map {
            $0.opacity(colorScheme == .dark ? 0.38 : 0.28)
        } ?? Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10)

        return content
            .glassEffect(configuredGlass, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(resolvedBorder, lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
    }
}

@MainActor
extension View {
    /// Applies iOS 26 Liquid Glass capsule styling for floating controls, pills, and studio overlays.
    func overstintGlassPill(
        tint: Color? = nil,
        interactive: Bool = false,
        borderTint: Color? = nil
    ) -> some View {
        modifier(
            OverstintGlassPillModifier(
                tint: tint,
                interactive: interactive,
                borderTint: borderTint
            )
        )
    }

    /// Applies a clean grouped card surface with a subtle hairline border for dense scrolling lists and forms.
    func overstintSurfaceCard(cornerRadius: CGFloat = OverstintSpacing.cardCornerRadius) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

// MARK: - Locale-Aware Preferences & Formatters (ADR-005)

/// Temperature display unit preference used across track weather and paddock views.
enum TemperatureUnitPreference: String, Sendable, CaseIterable, Codable, Hashable {
    case celsius
    case fahrenheit

    /// Localization key for the short temperature unit symbol (`°C` / `°F`).
    var localizationKey: String {
        switch self {
        case .celsius: "unit.celsius"
        case .fahrenheit: "unit.fahrenheit"
        }
    }
}

extension TrackEngine.PressureUnitPreference {
    /// Localization key for the pressure unit symbol (`bar` / `psi`).
    var localizationKey: String {
        switch self {
        case .bar: "unit.bar"
        case .psi: "unit.psi"
        }
    }
}

/// Stateless, `Sendable` formatting helpers using Swift `FormatStyle`, device locale auto-detection,
/// and optional `UserDefaults` overrides matching ADR-005.
enum OverstintFormatters: Sendable {
    static let currencyCodeOverrideKey = "settings.currencyCodeOverride"
    static let pressureUnitOverrideKey = "settings.pressureUnitOverride"
    static let temperatureUnitOverrideKey = "settings.temperatureUnitOverride"

    // MARK: Auto-Detection & Override Resolution

    /// Returns the currency code detected from `locale`, defaulting to `"EUR"`.
    static func detectedCurrencyCode(locale: Locale = .current) -> String {
        locale.currency?.identifier ?? "EUR"
    }

    /// Returns the user-overridden currency code when stored in `UserDefaults`, else auto-detected currency.
    static func effectiveCurrencyCode(
        locale: Locale = .current,
        defaultsSuiteName: String? = nil
    ) -> String {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)
        if let override = normalizedNonEmpty(defaults.string(forKey: currencyCodeOverrideKey)) {
            return override.uppercased()
        }
        return detectedCurrencyCode(locale: locale)
    }

    /// Returns the tire pressure unit detected from `locale` (`psi` for US measurement system, else `bar`).
    static func detectedPressureUnit(locale: Locale = .current) -> TrackEngine.PressureUnitPreference {
        locale.measurementSystem == .us ? .psi : .bar
    }

    /// Returns the user-overridden pressure unit when stored in `UserDefaults`, else auto-detected unit.
    static func effectivePressureUnit(
        locale: Locale = .current,
        defaultsSuiteName: String? = nil
    ) -> TrackEngine.PressureUnitPreference {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)
        if let raw = normalizedNonEmpty(defaults.string(forKey: pressureUnitOverrideKey)),
           let override = TrackEngine.PressureUnitPreference(rawValue: raw) {
            return override
        }
        return detectedPressureUnit(locale: locale)
    }

    /// Returns the temperature unit detected from `locale` (`°F` for US measurement system, else `°C`).
    static func detectedTemperatureUnit(locale: Locale = .current) -> TemperatureUnitPreference {
        locale.measurementSystem == .us ? .fahrenheit : .celsius
    }

    /// Returns the user-overridden temperature unit when stored in `UserDefaults`, else auto-detected unit.
    static func effectiveTemperatureUnit(
        locale: Locale = .current,
        defaultsSuiteName: String? = nil
    ) -> TemperatureUnitPreference {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)
        if let raw = normalizedNonEmpty(defaults.string(forKey: temperatureUnitOverrideKey)),
           let override = TemperatureUnitPreference(rawValue: raw) {
            return override
        }
        return detectedTemperatureUnit(locale: locale)
    }

    /// Persists or clears (`nil`/blank) the manual currency override in `UserDefaults`.
    static func setCurrencyCodeOverride(_ code: String?, defaultsSuiteName: String? = nil) {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)
        if let normalized = normalizedNonEmpty(code) {
            defaults.set(normalized.uppercased(), forKey: currencyCodeOverrideKey)
        } else {
            defaults.removeObject(forKey: currencyCodeOverrideKey)
        }
    }

    /// Persists or clears (`nil`) the manual pressure unit override in `UserDefaults`.
    static func setPressureUnitOverride(
        _ unit: TrackEngine.PressureUnitPreference?,
        defaultsSuiteName: String? = nil
    ) {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)
        if let unit {
            defaults.set(unit.rawValue, forKey: pressureUnitOverrideKey)
        } else {
            defaults.removeObject(forKey: pressureUnitOverrideKey)
        }
    }

    /// Persists or clears (`nil`) the manual temperature unit override in `UserDefaults`.
    static func setTemperatureUnitOverride(
        _ unit: TemperatureUnitPreference?,
        defaultsSuiteName: String? = nil
    ) {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)
        if let unit {
            defaults.set(unit.rawValue, forKey: temperatureUnitOverrideKey)
        } else {
            defaults.removeObject(forKey: temperatureUnitOverrideKey)
        }
    }

    // MARK: Formatting Helpers

    /// Formats a monetary amount using Swift `FormatStyle` and the explicit or resolved currency code.
    static func currency(
        _ amount: Double,
        currencyCode: String? = nil,
        locale: Locale = .current,
        defaultsSuiteName: String? = nil
    ) -> String {
        let resolvedCode = normalizedNonEmpty(currencyCode)?.uppercased()
            ?? effectiveCurrencyCode(locale: locale, defaultsSuiteName: defaultsSuiteName)
        return amount.formatted(.currency(code: resolvedCode).locale(locale))
    }

    /// Converts canonical `bar` pressure to the target display unit and formats with localized unit label.
    static func pressure(
        fromBar bar: Double,
        pressureUnit: TrackEngine.PressureUnitPreference? = nil,
        locale: Locale = .current,
        defaultsSuiteName: String? = nil,
        bundle: Bundle = .main
    ) -> String {
        let resolvedUnit = pressureUnit
            ?? effectivePressureUnit(locale: locale, defaultsSuiteName: defaultsSuiteName)
        let converted = TrackEngine.convertPressureFromBar(bar, to: resolvedUnit)
        let maxFractionDigits = resolvedUnit == .bar ? 2 : 1
        let numberText = converted.formatted(
            .number
                .precision(.fractionLength(0...maxFractionDigits))
                .locale(locale)
        )
        let unitSymbol = L10n.string(
            resolvedUnit.localizationKey,
            language: L10n.activeAppLanguage(locale: locale),
            bundle: bundle
        )
        return "\(numberText) \(unitSymbol)"
    }

    /// Converts canonical `°C` temperature to `unit`.
    static func convertTemperatureFromCelsius(
        _ celsius: Double,
        to unit: TemperatureUnitPreference
    ) -> Double {
        switch unit {
        case .celsius:
            return celsius
        case .fahrenheit:
            return celsius * 9.0 / 5.0 + 32.0
        }
    }

    /// Converts a temperature reading from `unit` back to canonical `°C`.
    static func convertTemperatureToCelsius(
        _ value: Double,
        from unit: TemperatureUnitPreference
    ) -> Double {
        switch unit {
        case .celsius:
            return value
        case .fahrenheit:
            return (value - 32.0) * 5.0 / 9.0
        }
    }

    /// Converts canonical `°C` temperature to the target display unit and formats with localized unit symbol.
    static func temperature(
        fromCelsius celsius: Double,
        temperatureUnit: TemperatureUnitPreference? = nil,
        locale: Locale = .current,
        defaultsSuiteName: String? = nil,
        bundle: Bundle = .main
    ) -> String {
        let resolvedUnit = temperatureUnit
            ?? effectiveTemperatureUnit(locale: locale, defaultsSuiteName: defaultsSuiteName)
        let converted = convertTemperatureFromCelsius(celsius, to: resolvedUnit)
        let numberText = converted.formatted(
            .number
                .precision(.fractionLength(0...1))
                .locale(locale)
        )
        let unitSymbol = L10n.string(
            resolvedUnit.localizationKey,
            language: L10n.activeAppLanguage(locale: locale),
            bundle: bundle
        )
        return "\(numberText) \(unitSymbol)"
    }

    /// Formats a vehicle counter reading (`km`, `mi`, `hrs`/`ore`, or `cycles`/`cicli`) in the display locale.
    static func counter(
        _ value: Double,
        unit: UsageUnit,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> String {
        counter(value, unit: unit, locale: L10n.displayLocale(for: language), language: language, bundle: bundle)
    }

    /// Formats a vehicle counter reading with an explicit locale (unit symbol from `language`).
    static func counter(
        _ value: Double,
        unit: UsageUnit,
        locale: Locale,
        language: AppLanguage?,
        bundle: Bundle = .main
    ) -> String {
        let formattedValue = max(0, value).formatted(
            .number
                .precision(.fractionLength(0...1))
                .locale(locale)
        )
        let unitSymbol = L10n.string(
            unit.shortUnitLocalizationKey(forAmount: value),
            language: language,
            bundle: bundle
        )
        return "\(formattedValue) \(unitSymbol)"
    }

    // MARK: Dates, Percent, Multiplier (Phase 4: one style per use)

    /// App standard date, e.g. "7 dic 2026" / "Dec 7, 2026".
    static func date(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    /// Date and time, e.g. "7 dic 2026, 10:30" (backups, insights footer).
    static func dateTime(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    /// Time only, e.g. "10:30" (session time, reminder hour).
    static func time(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    /// Wide month and year, e.g. "dicembre 2026". Only for the road tax due month.
    static func monthYear(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle.dateTime.month(.wide).year().locale(locale))
    }

    /// Whole percent of a fraction (0.85 -> "85%"). The caller clamps the value.
    static func percent(_ fraction: Double, locale: Locale) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// Track wear multiplier text, e.g. "2,5x" / "2.5x" (`badge.track_multiplier_format`).
    static func multiplier(
        _ value: Double,
        locale: Locale,
        language: AppLanguage?,
        bundle: Bundle = .main
    ) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        return L10n.format("badge.track_multiplier_format", language: language, bundle: bundle, number)
    }

    // MARK: Private Helpers

    private static func resolvedDefaults(suiteName: String?) -> UserDefaults {
        if let suiteName, let custom = UserDefaults(suiteName: suiteName) {
            return custom
        }
        return .standard
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}
