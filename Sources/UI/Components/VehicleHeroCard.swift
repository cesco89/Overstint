import SwiftUI
import UIKit

/// Asynchronously loads and pre-decodes an image from `LocalMediaStore` off `@MainActor`,
/// displaying `placeholder` whenever the path is nil, missing, or still loading.
struct AsyncLocalImageView<Placeholder: View>: View {
    let relativePath: String?
    var maxPixelSize: CGFloat? = 1024
    var contentMode: ContentMode = .fit
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?
    @State private var loadedTaskKey: String?

    private var taskKey: String {
        let normalizedPath = relativePath ?? ""
        let sizeKey = maxPixelSize.map { Int($0.rounded()) } ?? 0
        return "\(normalizedPath)#\(sizeKey)"
    }

    var body: some View {
        Group {
            if let image, loadedTaskKey == taskKey {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: taskKey) {
            let currentKey = taskKey
            guard let relativePath, !relativePath.isEmpty else {
                image = nil
                loadedTaskKey = currentKey
                return
            }

            let decoded = await LocalMediaStore.shared.loadImage(
                relativePath: relativePath,
                maxPixelSize: maxPixelSize
            )
            guard !Task.isCancelled else { return }
            image = decoded
            loadedTaskKey = currentKey
        }
    }
}

/// Studio hero card rendering a vehicle's visual stage (cutout photo, AI studio illustration, or dynamic vector silhouette),
/// wear status badge, formatted odometer/hour counter, license plate, track mode, and seasonal storage pills.
struct VehicleHeroCard: View {
    private let observedVehicle: Vehicle?
    private let snapshotName: String
    private let snapshotBrand: String
    private let snapshotModel: String
    private let snapshotYear: Int
    private let snapshotLicensePlate: String?
    private let snapshotUsageUnit: UsageUnit
    private let snapshotCurrentCounter: Double
    private let snapshotAccentHexColor: String
    private let snapshotVisualStyle: VehicleVisualStyle
    private let snapshotSilhouetteCategory: SilhouetteCategory
    private let snapshotHeroImagePath: String?
    private let snapshotTrackUsageMode: TrackUsageMode
    private let snapshotIsInSeasonalStorage: Bool

    let worstStatus: WearStatus
    var isCompact: Bool = false

    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    /// Creates a hero card bound directly to a SwiftData `Vehicle` model.
    init(vehicle: Vehicle, worstStatus: WearStatus, isCompact: Bool = false) {
        self.observedVehicle = vehicle
        self.snapshotName = vehicle.name
        self.snapshotBrand = vehicle.brand
        self.snapshotModel = vehicle.model
        self.snapshotYear = vehicle.year
        self.snapshotLicensePlate = vehicle.licensePlate
        self.snapshotUsageUnit = vehicle.usageUnit
        self.snapshotCurrentCounter = vehicle.currentCounter
        self.snapshotAccentHexColor = vehicle.accentHexColor
        self.snapshotVisualStyle = vehicle.visualStyle
        self.snapshotSilhouetteCategory = vehicle.silhouetteCategory
        self.snapshotHeroImagePath = vehicle.heroImagePath
        self.snapshotTrackUsageMode = vehicle.trackUsageMode
        self.snapshotIsInSeasonalStorage = vehicle.isInSeasonalStorage
        self.worstStatus = worstStatus
        self.isCompact = isCompact
    }

    /// Creates a hero card from plain field values (e.g., for unsaved wizard previews).
    init(
        name: String,
        brand: String = "",
        model: String = "",
        year: Int = 0,
        licensePlate: String? = nil,
        usageUnit: UsageUnit = .kilometers,
        currentCounter: Double = 0,
        accentHexColor: String = VehicleAccentPalette.defaultHex,
        visualStyle: VehicleVisualStyle = .silhouette,
        silhouetteCategory: SilhouetteCategory = .generic,
        heroImagePath: String? = nil,
        trackUsageMode: TrackUsageMode = .roadOnly,
        isInSeasonalStorage: Bool = false,
        worstStatus: WearStatus = .ok,
        isCompact: Bool = false
    ) {
        self.observedVehicle = nil
        self.snapshotName = name
        self.snapshotBrand = brand
        self.snapshotModel = model
        self.snapshotYear = year
        self.snapshotLicensePlate = licensePlate
        self.snapshotUsageUnit = usageUnit
        self.snapshotCurrentCounter = currentCounter
        self.snapshotAccentHexColor = accentHexColor
        self.snapshotVisualStyle = visualStyle
        self.snapshotSilhouetteCategory = silhouetteCategory
        self.snapshotHeroImagePath = heroImagePath
        self.snapshotTrackUsageMode = trackUsageMode
        self.snapshotIsInSeasonalStorage = isInSeasonalStorage
        self.worstStatus = worstStatus
        self.isCompact = isCompact
    }

    private var activeName: String { observedVehicle?.name ?? snapshotName }
    private var activeBrand: String { observedVehicle?.brand ?? snapshotBrand }
    private var activeModel: String { observedVehicle?.model ?? snapshotModel }
    private var activeYear: Int { observedVehicle?.year ?? snapshotYear }
    private var activeLicensePlate: String? { observedVehicle?.licensePlate ?? snapshotLicensePlate }
    private var activeUsageUnit: UsageUnit { observedVehicle?.usageUnit ?? snapshotUsageUnit }
    private var activeCurrentCounter: Double { observedVehicle?.currentCounter ?? snapshotCurrentCounter }
    private var activeAccentHexColor: String { observedVehicle?.accentHexColor ?? snapshotAccentHexColor }
    private var activeVisualStyle: VehicleVisualStyle { observedVehicle?.visualStyle ?? snapshotVisualStyle }
    private var activeSilhouetteCategory: SilhouetteCategory {
        observedVehicle?.silhouetteCategory ?? snapshotSilhouetteCategory
    }
    private var activeHeroImagePath: String? { observedVehicle?.heroImagePath ?? snapshotHeroImagePath }
    private var activeTrackUsageMode: TrackUsageMode { observedVehicle?.trackUsageMode ?? snapshotTrackUsageMode }
    private var activeIsInSeasonalStorage: Bool {
        observedVehicle?.isInSeasonalStorage ?? snapshotIsInSeasonalStorage
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var accentColor: Color {
        Color(hex: activeAccentHexColor)
    }

    private var stageHeight: CGFloat {
        isCompact ? 130 : 170
    }

    private var subtitleText: String? {
        let makeModel = [activeBrand, activeModel]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let yearText = activeYear > 0 ? String(activeYear) : ""
        let parts = [makeModel, yearText].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private var sanitizedLicensePlate: String? {
        guard let trimmed = activeLicensePlate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed.uppercased()
    }

    private var formattedCounter: String {
        OverstintFormatters.counter(
            activeCurrentCounter,
            unit: activeUsageUnit,
            language: activeLanguage
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            visualStage
            metadataSection
        }
        .overstintSurfaceCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var visualStage: some View {
        let studioBackdrop = ZStack {
            LinearGradient(
                colors: [
                    accentColor.opacity(colorScheme == .dark ? 0.14 : 0.08),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    accentColor.opacity(colorScheme == .dark ? 0.34 : 0.22),
                    accentColor.opacity(0.05),
                    .clear
                ],
                center: .center,
                startRadius: 8,
                endRadius: stageHeight * 1.15
            )
        }

        ZStack {
            studioBackdrop

            switch activeVisualStyle {
            case .cutoutPhoto:
                AsyncLocalImageView(
                    relativePath: activeHeroImagePath,
                    maxPixelSize: isCompact ? 768 : 1024,
                    contentMode: .fit
                ) {
                    fallbackSilhouette
                }
                .padding(.horizontal, OverstintSpacing.lg)
                .padding(.vertical, OverstintSpacing.sm)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.55 : 0.24),
                    radius: 12,
                    x: 0,
                    y: 8
                )

            case .illustratedAI:
                AsyncLocalImageView(
                    relativePath: activeHeroImagePath,
                    maxPixelSize: isCompact ? 768 : 1024,
                    contentMode: .fill
                ) {
                    fallbackSilhouette
                }
                .frame(maxWidth: .infinity)
                .frame(height: max(80, stageHeight - OverstintSpacing.lg))
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: OverstintSpacing.controlCornerRadius,
                        style: .continuous
                    )
                )
                .overlay(
                    RoundedRectangle(
                        cornerRadius: OverstintSpacing.controlCornerRadius,
                        style: .continuous
                    )
                    .strokeBorder(accentColor.opacity(0.45), lineWidth: 1.5)
                )
                .padding(.horizontal, OverstintSpacing.md)
                .padding(.vertical, OverstintSpacing.sm)

            case .silhouette:
                fallbackSilhouette
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: stageHeight)
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var fallbackSilhouette: some View {
        VehicleSilhouetteView(
            category: activeSilhouetteCategory,
            accentColor: accentColor
        )
        .padding(.horizontal, isCompact ? OverstintSpacing.lg : OverstintSpacing.xl)
        .padding(.vertical, OverstintSpacing.sm)
    }

    @ViewBuilder
    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeName)
                        .font(isCompact ? .headline : .title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)

                    if let subtitleText {
                        Text(subtitleText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: OverstintSpacing.xs)

                StatusBadge(status: worstStatus, prefixLabel: activeName, useGlass: true)
            }

            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Text(formattedCounter)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)

                Spacer(minLength: OverstintSpacing.xs)

                if let sanitizedLicensePlate {
                    Text(sanitizedLicensePlate)
                        .font(.caption.weight(.semibold).monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, OverstintSpacing.sm)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        )
                }
            }

            if activeTrackUsageMode != .roadOnly || activeIsInSeasonalStorage {
                HStack(spacing: OverstintSpacing.xs) {
                    if activeTrackUsageMode != .roadOnly {
                        OverstintPillBadge(
                            titleKey: activeTrackUsageMode.localizationKey,
                            systemImage: activeTrackUsageMode.systemImage,
                            tint: .purple
                        )
                    }

                    if activeIsInSeasonalStorage {
                        OverstintPillBadge(
                            titleKey: "badge.seasonal_storage",
                            systemImage: "snowflake",
                            tint: .cyan
                        )
                    }

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, OverstintSpacing.lg)
        .padding(.top, OverstintSpacing.md)
        .padding(.bottom, OverstintSpacing.lg)
    }
}
