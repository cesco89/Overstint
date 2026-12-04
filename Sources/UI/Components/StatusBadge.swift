import SwiftUI

/// Reusable capsule pill badge supporting localized keys, verbatim labels, optional SF Symbols,
/// and optional iOS 26 Liquid Glass styling for hero/overlay contexts.
struct OverstintPillBadge: View {
    private enum TitleSource {
        case localizedKey(String)
        case verbatim(String)
    }

    private let titleSource: TitleSource
    private let systemImage: String?
    private let tint: Color
    private let useGlass: Bool
    private let customAccessibilityLabel: String?

    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    /// Creates a pill badge displaying a localized string key from `Localizable.xcstrings`.
    init(
        titleKey: String,
        systemImage: String? = nil,
        tint: Color = .accentColor,
        useGlass: Bool = false,
        accessibilityLabel: String? = nil
    ) {
        self.titleSource = .localizedKey(titleKey)
        self.systemImage = systemImage
        self.tint = tint
        self.useGlass = useGlass
        self.customAccessibilityLabel = accessibilityLabel
    }

    /// Creates a pill badge displaying an already-formatted verbatim string (e.g., `"4x"` or `"4/12"`).
    init(
        verbatim: String,
        systemImage: String? = nil,
        tint: Color = .accentColor,
        useGlass: Bool = false,
        accessibilityLabel: String? = nil
    ) {
        self.titleSource = .verbatim(verbatim)
        self.systemImage = systemImage
        self.tint = tint
        self.useGlass = useGlass
        self.customAccessibilityLabel = accessibilityLabel
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var resolvedTitle: String {
        switch titleSource {
        case let .localizedKey(key):
            L10n.string(key, language: activeLanguage)
        case let .verbatim(text):
            text
        }
    }

    private var resolvedAccessibilityLabel: String {
        if let customAccessibilityLabel,
           !customAccessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customAccessibilityLabel
        }
        return resolvedTitle
    }

    var body: some View {
        let foregroundTint = useGlass ? tint.adaptiveGlassForeground(for: colorScheme) : tint
        let pillContent = HStack(spacing: OverstintSpacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            Text(resolvedTitle)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(foregroundTint)
        .padding(.horizontal, OverstintSpacing.sm)
        .padding(.vertical, OverstintSpacing.xs)

        Group {
            if useGlass {
                pillContent
                    .overstintGlassPill(
                        tint: tint.opacity(colorScheme == .dark ? 0.22 : 0.18),
                        borderTint: tint
                    )
            } else {
                pillContent
                    .background(Capsule().fill(tint.opacity(0.14)))
                    .overlay(Capsule().strokeBorder(tint.opacity(0.30), lineWidth: 1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(resolvedAccessibilityLabel)
    }
}

/// Semantic traffic-light badge rendering a `WearStatus` icon, localized title, and combined accessibility label.
struct StatusBadge: View {
    let status: WearStatus
    var prefixLabel: String? = nil
    var useGlass: Bool = false

    @Environment(\.locale) private var locale

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var combinedAccessibilityLabel: String {
        let statusText = L10n.string(status.localizationKey, language: activeLanguage)
        if let prefixLabel,
           !prefixLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(prefixLabel): \(statusText)"
        }
        return L10n.format(
            "badge.wear_status_accessibility",
            language: activeLanguage,
            statusText
        )
    }

    var body: some View {
        OverstintPillBadge(
            titleKey: status.localizationKey,
            systemImage: status.systemImage,
            tint: status.color,
            useGlass: useGlass,
            accessibilityLabel: combinedAccessibilityLabel
        )
    }
}
