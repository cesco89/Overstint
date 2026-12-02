import Foundation

/// Pure-Swift factory producing localized (`en`/`it`) default maintenance components,
/// Road Baseline setups, and Pre/Post-Track technical checklists tailored to
/// `VehicleType`, `TrackUsageMode`, and `UsageUnit`.
public enum PresetFactory: Sendable {
    /// Pure `Sendable` blueprint for a `MaintenanceComponent`.
    public struct ComponentPreset: Sendable, Hashable {
        public var category: ComponentCategory
        public var localizedName: String
        public var triggerMode: TriggerMode
        public var usageInterval: Double?
        public var timeIntervalMonths: Int?
        public var isPaused: Bool
        public var trackWearMultiplier: Double
        public var maxHeatCycles: Int?
        public var usesTireWarmers: Bool
        public var warningThresholdPct: Double

        /// Creates a maintenance component preset blueprint.
        public init(
            category: ComponentCategory,
            localizedName: String,
            triggerMode: TriggerMode,
            usageInterval: Double? = nil,
            timeIntervalMonths: Int? = nil,
            isPaused: Bool = false,
            trackWearMultiplier: Double = 1.0,
            maxHeatCycles: Int? = nil,
            usesTireWarmers: Bool = false,
            warningThresholdPct: Double = 0.85
        ) {
            self.category = category
            self.localizedName = localizedName
            self.triggerMode = triggerMode
            self.usageInterval = usageInterval
            self.timeIntervalMonths = timeIntervalMonths
            self.isPaused = isPaused
            self.trackWearMultiplier = trackWearMultiplier
            self.maxHeatCycles = maxHeatCycles
            self.usesTireWarmers = usesTireWarmers
            self.warningThresholdPct = warningThresholdPct
        }
    }

    /// Pure `Sendable` blueprint for a `ChecklistItem`.
    public struct ChecklistItemPreset: Sendable, Hashable {
        public var localizedTitle: String
        public var torqueSpecNm: String?
        public var sortOrder: Int

        /// Creates a checklist item preset blueprint.
        public init(
            localizedTitle: String,
            torqueSpecNm: String? = nil,
            sortOrder: Int
        ) {
            self.localizedTitle = localizedTitle
            self.torqueSpecNm = torqueSpecNm
            self.sortOrder = sortOrder
        }
    }

    /// Pure `Sendable` blueprint for a `TrackChecklist`.
    public struct ChecklistPreset: Sendable, Hashable {
        public var localizedTitle: String
        public var phase: ChecklistPhase
        public var items: [ChecklistItemPreset]

        /// Creates a track checklist preset blueprint.
        public init(
            localizedTitle: String,
            phase: ChecklistPhase,
            items: [ChecklistItemPreset]
        ) {
            self.localizedTitle = localizedTitle
            self.phase = phase
            self.items = items
        }
    }

    /// Pure `Sendable` blueprint for a `VehicleSetup`.
    public struct SetupPreset: Sendable, Hashable {
        public var localizedName: String
        public var isRoadBaseline: Bool

        /// Creates a setup preset blueprint.
        public init(localizedName: String, isRoadBaseline: Bool = true) {
            self.localizedName = localizedName
            self.isRoadBaseline = isRoadBaseline
        }
    }

    /// Complete localized preset bundle generated for a new vehicle.
    public struct VehiclePresetBundle: Sendable, Hashable {
        public var components: [ComponentPreset]
        public var roadBaselineSetup: SetupPreset?
        public var checklists: [ChecklistPreset]

        /// Creates a vehicle preset bundle.
        public init(
            components: [ComponentPreset],
            roadBaselineSetup: SetupPreset? = nil,
            checklists: [ChecklistPreset] = []
        ) {
            self.components = components
            self.roadBaselineSetup = roadBaselineSetup
            self.checklists = checklists
        }
    }

    // MARK: - Public Preset Generation

    /// Generates tailored, localized component, baseline setup, and paddock checklist presets.
    public static func makePresets(
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> VehiclePresetBundle {
        let components = componentPresets(
            vehicleType: vehicleType,
            trackUsageMode: trackUsageMode,
            usageUnit: usageUnit,
            language: language,
            bundle: bundle
        )

        guard trackUsageMode != .roadOnly else {
            return VehiclePresetBundle(
                components: components,
                roadBaselineSetup: nil,
                checklists: []
            )
        }

        let roadBaseline = SetupPreset(
            localizedName: L10n.string("preset.setup.road_baseline", language: language, bundle: bundle),
            isRoadBaseline: true
        )

        let checklists = trackChecklists(
            vehicleType: vehicleType,
            trackUsageMode: trackUsageMode,
            language: language,
            bundle: bundle
        )

        return VehiclePresetBundle(
            components: components,
            roadBaselineSetup: roadBaseline,
            checklists: checklists
        )
    }

    // MARK: - Component Presets

    private static func componentPresets(
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        language: AppLanguage?,
        bundle: Bundle
    ) -> [ComponentPreset] {
        func make(
            _ category: ComponentCategory,
            triggerMode: TriggerMode,
            km: Double? = nil,
            hours: Double? = nil,
            cycles: Double? = nil,
            months: Int? = nil,
            isPaused: Bool = false,
            trackWearMultiplier: Double = 1.0,
            maxHeatCycles: Int? = nil,
            usesTireWarmers: Bool = false
        ) -> ComponentPreset {
            let interval: Double? = if triggerMode == .timeOnly {
                nil
            } else if let km, let hours {
                scaledInterval(km: km, hours: hours, cycles: cycles, unit: usageUnit)
            } else {
                nil
            }

            return ComponentPreset(
                category: category,
                localizedName: L10n.string(category.localizationKey, language: language, bundle: bundle),
                triggerMode: triggerMode,
                usageInterval: interval,
                timeIntervalMonths: months,
                isPaused: isPaused,
                trackWearMultiplier: trackWearMultiplier,
                maxHeatCycles: maxHeatCycles,
                usesTireWarmers: usesTireWarmers
            )
        }

        switch vehicleType {
        case .car:
            return carPresets(trackUsageMode: trackUsageMode, make: make)
        case .motorcycle:
            return motorcyclePresets(trackUsageMode: trackUsageMode, make: make)
        case .scooter:
            return scooterPresets(trackUsageMode: trackUsageMode, make: make)
        case .other:
            return otherPresets(trackUsageMode: trackUsageMode, make: make)
        }
    }

    private typealias ComponentBuilder = (
        ComponentCategory,
        TriggerMode,
        Double?,
        Double?,
        Double?,
        Int?,
        Bool,
        Double,
        Int?,
        Bool
    ) -> ComponentPreset

    private static func carPresets(
        trackUsageMode: TrackUsageMode,
        make: ComponentBuilder
    ) -> [ComponentPreset] {
        if trackUsageMode == .trackOnly {
            return [
                make(.serviceTagliando, .bothFirstWins, 1_500, 20, 15, 6, false, 1.0, nil, false),
                make(.brakePadsFront, .usageOnly, 1_200, 15, 12, nil, false, 1.0, nil, false),
                make(.brakePadsRear, .usageOnly, 2_500, 30, 25, nil, false, 1.0, nil, false),
                make(.tireSetSummer, .usageOnly, 1_000, 12, 16, nil, false, 1.0, 16, false),
                make(.brakeFluid, .bothFirstWins, 1_500, 20, 15, 6, false, 1.0, nil, false),
                make(.battery, .timeOnly, nil, nil, nil, 36, false, 1.0, nil, false)
            ]
        }

        let isMixed = trackUsageMode == .mixedRoadAndTrack
        return [
            make(.serviceTagliando, .bothFirstWins, 15_000, 150, nil, 12, false, isMixed ? 4.0 : 1.0, nil, false),
            make(.brakePadsFront, .usageOnly, 30_000, 200, nil, nil, false, isMixed ? 4.0 : 1.0, nil, false),
            make(.brakePadsRear, .usageOnly, 40_000, 250, nil, nil, false, isMixed ? 3.0 : 1.0, nil, false),
            make(.tireSetSummer, .bothFirstWins, 40_000, 200, 24, 60, false, isMixed ? 5.0 : 1.0, isMixed ? 24 : nil, false),
            make(.tireSetWinter, .bothFirstWins, 40_000, 200, nil, 60, true, 1.0, nil, false),
            make(
                .brakeFluid,
                isMixed ? .bothFirstWins : .timeOnly,
                isMixed ? 15_000 : nil,
                isMixed ? 100 : nil,
                nil,
                isMixed ? 12 : 24,
                false,
                isMixed ? 3.0 : 1.0,
                nil,
                false
            ),
            make(.battery, .timeOnly, nil, nil, nil, 48, false, 1.0, nil, false)
        ]
    }

    private static func motorcyclePresets(
        trackUsageMode: TrackUsageMode,
        make: ComponentBuilder
    ) -> [ComponentPreset] {
        switch trackUsageMode {
        case .roadOnly:
            return [
                make(.serviceTagliando, .bothFirstWins, 10_000, 100, nil, 12, false, 1.0, nil, false),
                make(.chainDrive, .usageOnly, 20_000, 200, nil, nil, false, 1.0, nil, false),
                make(.brakePadsFront, .usageOnly, 15_000, 150, nil, nil, false, 1.0, nil, false),
                make(.brakePadsRear, .usageOnly, 25_000, 250, nil, nil, false, 1.0, nil, false),
                make(.tiresFront, .bothFirstWins, 10_000, 100, nil, 48, false, 1.0, nil, false),
                make(.tiresRear, .bothFirstWins, 8_000, 80, nil, 48, false, 1.0, nil, false),
                make(.brakeFluid, .timeOnly, nil, nil, nil, 24, false, 1.0, nil, false),
                make(.suspensionFork, .bothFirstWins, 24_000, 250, nil, 24, false, 1.0, nil, false),
                make(.valveClearance, .usageOnly, 24_000, 250, nil, nil, false, 1.0, nil, false)
            ]

        case .mixedRoadAndTrack:
            return [
                make(.serviceTagliando, .bothFirstWins, 10_000, 100, nil, 12, false, 4.0, nil, false),
                make(.chainDrive, .usageOnly, 20_000, 200, nil, nil, false, 3.0, nil, false),
                make(.brakePadsFront, .usageOnly, 15_000, 150, nil, nil, false, 4.0, nil, false),
                make(.brakePadsRear, .usageOnly, 25_000, 250, nil, nil, false, 2.0, nil, false),
                make(.tiresFront, .bothFirstWins, 10_000, 100, 18, 36, false, 6.0, 18, false),
                make(.tiresRear, .bothFirstWins, 8_000, 80, 14, 36, false, 6.0, 14, false),
                make(.brakeFluid, .bothFirstWins, 12_000, 100, nil, 12, false, 4.0, nil, false),
                make(.suspensionFork, .bothFirstWins, 20_000, 180, nil, 24, false, 3.0, nil, false),
                make(.valveClearance, .usageOnly, 24_000, 240, nil, nil, false, 2.5, nil, false)
            ]

        case .trackOnly:
            return [
                make(.serviceTagliando, .bothFirstWins, 1_000, 15, 10, 12, false, 1.0, nil, false),
                make(.chainDrive, .usageOnly, 3_000, 50, 30, nil, false, 1.0, nil, false),
                make(.brakePadsFront, .usageOnly, 1_200, 20, 15, nil, false, 1.0, nil, false),
                make(.brakePadsRear, .usageOnly, 3_000, 50, 35, nil, false, 1.0, nil, false),
                make(.tiresFront, .usageOnly, 800, 12, 12, nil, false, 1.0, 12, true),
                make(.tiresRear, .usageOnly, 600, 8, 8, nil, false, 1.0, 8, true),
                make(.brakeFluid, .bothFirstWins, 1_500, 20, 15, 6, false, 1.0, nil, false),
                make(.suspensionFork, .bothFirstWins, 2_000, 30, 25, 12, false, 1.0, nil, false),
                make(.suspensionShock, .bothFirstWins, 2_500, 40, 30, 12, false, 1.0, nil, false),
                make(.valveClearance, .usageOnly, 3_000, 50, 40, nil, false, 1.0, nil, false)
            ]
        }
    }

    private static func scooterPresets(
        trackUsageMode: TrackUsageMode,
        make: ComponentBuilder
    ) -> [ComponentPreset] {
        let isMixed = trackUsageMode == .mixedRoadAndTrack
        let isTrackOnly = trackUsageMode == .trackOnly
        return [
            make(.serviceTagliando, .bothFirstWins, isTrackOnly ? 1_000 : 4_000, isTrackOnly ? 15 : 60, nil, 12, false, isMixed ? 3.0 : 1.0, nil, false),
            make(.timingBelt, .bothFirstWins, isTrackOnly ? 2_500 : 15_000, isTrackOnly ? 40 : 200, nil, isTrackOnly ? 12 : 36, false, isMixed ? 2.5 : 1.0, nil, false),
            make(.brakePadsFront, .usageOnly, isTrackOnly ? 1_200 : 10_000, isTrackOnly ? 20 : 150, nil, nil, false, isMixed ? 3.0 : 1.0, nil, false),
            make(.brakePadsRear, .usageOnly, isTrackOnly ? 1_500 : 12_000, isTrackOnly ? 25 : 180, nil, nil, false, isMixed ? 2.0 : 1.0, nil, false),
            make(.tiresFront, .bothFirstWins, isTrackOnly ? 1_000 : 12_000, isTrackOnly ? 15 : 180, nil, 48, false, isMixed ? 4.0 : 1.0, trackUsageMode == .roadOnly ? nil : 16, false),
            make(.tiresRear, .bothFirstWins, isTrackOnly ? 800 : 10_000, isTrackOnly ? 12 : 150, nil, 48, false, isMixed ? 4.0 : 1.0, trackUsageMode == .roadOnly ? nil : 14, false),
            make(.brakeFluid, .timeOnly, nil, nil, nil, isTrackOnly ? 12 : 24, false, isMixed ? 3.0 : 1.0, nil, false)
        ]
    }

    private static func otherPresets(
        trackUsageMode: TrackUsageMode,
        make: ComponentBuilder
    ) -> [ComponentPreset] {
        let isMixed = trackUsageMode == .mixedRoadAndTrack
        let isTrackOnly = trackUsageMode == .trackOnly
        return [
            make(.serviceTagliando, .bothFirstWins, isTrackOnly ? 1_000 : 10_000, isTrackOnly ? 15 : 50, 15, 12, false, isMixed ? 3.0 : 1.0, nil, false),
            make(.brakePadsFront, .usageOnly, isTrackOnly ? 1_500 : 20_000, isTrackOnly ? 20 : 100, 20, nil, false, isMixed ? 3.0 : 1.0, nil, false),
            make(.tiresFront, .bothFirstWins, isTrackOnly ? 1_000 : 15_000, isTrackOnly ? 12 : 80, 12, 48, false, isMixed ? 4.0 : 1.0, trackUsageMode == .roadOnly ? nil : 16, false),
            make(.battery, .timeOnly, nil, nil, nil, 36, false, 1.0, nil, false)
        ]
    }

    // MARK: - Interval Unit Scaling

    private static func scaledInterval(
        km: Double,
        hours: Double,
        cycles: Double?,
        unit: UsageUnit
    ) -> Double {
        switch unit {
        case .kilometers:
            return km
        case .miles:
            return kilometersToCleanMiles(km)
        case .hours:
            return hours
        case .cycles:
            return cycles ?? max(1, (hours / 2.0).rounded())
        }
    }

    private static func kilometersToCleanMiles(_ km: Double) -> Double {
        let lookup: [Double: Double] = [
            40_000: 25_000,
            30_000: 20_000,
            25_000: 15_000,
            24_000: 15_000,
            20_000: 12_000,
            15_000: 10_000,
            12_000: 7_500,
            10_000: 6_000,
            8_000: 5_000,
            6_000: 4_000,
            4_000: 2_500,
            3_000: 2_000,
            2_500: 1_500,
            2_000: 1_200,
            1_500: 1_000,
            1_200: 750,
            1_000: 600,
            800: 500,
            600: 400
        ]
        if let mapped = lookup[km] {
            return mapped
        }
        let rawMiles = km * 0.621371
        if rawMiles >= 2_000 {
            return (rawMiles / 500.0).rounded() * 500.0
        }
        return (rawMiles / 50.0).rounded() * 50.0
    }

    // MARK: - Track Checklists

    private static func trackChecklists(
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode,
        language: AppLanguage?,
        bundle: Bundle
    ) -> [ChecklistPreset] {
        func item(_ key: String, torqueSpecNm: String? = nil, sortOrder: Int) -> ChecklistItemPreset {
            ChecklistItemPreset(
                localizedTitle: L10n.string(key, language: language, bundle: bundle),
                torqueSpecNm: torqueSpecNm,
                sortOrder: sortOrder
            )
        }

        var preItems: [ChecklistItemPreset] = [
            item("preset.checklist.item.tire_pressure", sortOrder: 0)
        ]

        switch vehicleType {
        case .car:
            preItems.append(item("preset.checklist.item.wheel_lug_torque", torqueSpecNm: "120 Nm", sortOrder: 1))
            preItems.append(item("preset.checklist.item.brake_caliper_bolts", torqueSpecNm: "63 Nm", sortOrder: 2))
            preItems.append(item("preset.checklist.item.oil_drain_filter", torqueSpecNm: "25 Nm", sortOrder: 3))

        case .motorcycle:
            preItems.append(item("preset.checklist.item.axle_nuts", torqueSpecNm: "100 Nm", sortOrder: 1))
            preItems.append(item("preset.checklist.item.brake_caliper_bolts", torqueSpecNm: "63 Nm", sortOrder: 2))
            preItems.append(item("preset.checklist.item.chain_tension", sortOrder: 3))
            preItems.append(item("preset.checklist.item.oil_drain_filter", torqueSpecNm: "25 Nm", sortOrder: 4))
            if trackUsageMode == .mixedRoadAndTrack {
                preItems.append(item("preset.checklist.item.mirrors_plate", sortOrder: 5))
            }

        case .scooter, .other:
            preItems.append(item("preset.checklist.item.axle_nuts", torqueSpecNm: "100 Nm", sortOrder: 1))
            preItems.append(item("preset.checklist.item.brake_caliper_bolts", torqueSpecNm: "45 Nm", sortOrder: 2))
            preItems.append(item("preset.checklist.item.oil_drain_filter", torqueSpecNm: "25 Nm", sortOrder: 3))
            if trackUsageMode == .mixedRoadAndTrack {
                preItems.append(item("preset.checklist.item.mirrors_plate", sortOrder: 4))
            }
        }

        var postItems: [ChecklistItemPreset] = [
            item("preset.checklist.item.road_pressures", sortOrder: 0),
            item("preset.checklist.item.road_setup_restore", sortOrder: 1)
        ]

        if vehicleType == .car {
            postItems.append(item("preset.checklist.item.wheel_lug_torque", torqueSpecNm: "120 Nm", sortOrder: 2))
        } else {
            postItems.append(item("preset.checklist.item.axle_nuts", torqueSpecNm: "100 Nm", sortOrder: 2))
            if vehicleType == .motorcycle {
                postItems.append(item("preset.checklist.item.chain_tension", sortOrder: 3))
            }
        }

        if trackUsageMode == .mixedRoadAndTrack {
            postItems.append(item("preset.checklist.item.lights_signals", sortOrder: postItems.count))
        }

        return [
            ChecklistPreset(
                localizedTitle: L10n.string(ChecklistPhase.preTrack.localizationKey, language: language, bundle: bundle),
                phase: .preTrack,
                items: preItems
            ),
            ChecklistPreset(
                localizedTitle: L10n.string(ChecklistPhase.postTrack.localizationKey, language: language, bundle: bundle),
                phase: .postTrack,
                items: postItems
            )
        ]
    }
}

// MARK: - SwiftData @Model Adapters

extension PresetFactory {
    /// Populates a SwiftData `Vehicle` with localized components, Road Baseline setup,
    /// and Pre/Post-Track checklists based on its type, usage mode, and counter unit.
    static func populateVehicle(
        _ vehicle: Vehicle,
        language: AppLanguage? = nil,
        bundle: Bundle = .main,
        referenceDate: Date = .now
    ) {
        let presetBundle = makePresets(
            vehicleType: vehicle.type,
            trackUsageMode: vehicle.trackUsageMode,
            usageUnit: vehicle.usageUnit,
            language: language,
            bundle: bundle
        )

        for compPreset in presetBundle.components {
            let component = MaintenanceComponent(
                vehicle: vehicle,
                name: compPreset.localizedName,
                category: compPreset.category,
                triggerMode: compPreset.triggerMode,
                usageInterval: compPreset.usageInterval,
                timeIntervalMonths: compPreset.timeIntervalMonths,
                lastResetCounter: vehicle.currentCounter,
                lastResetDate: referenceDate,
                isPaused: compPreset.isPaused,
                trackWearMultiplier: compPreset.trackWearMultiplier,
                maxHeatCycles: compPreset.maxHeatCycles,
                usesTireWarmers: compPreset.usesTireWarmers,
                warningThresholdPct: compPreset.warningThresholdPct
            )
            vehicle.components.append(component)
        }

        if let setupPreset = presetBundle.roadBaselineSetup {
            let baseline = VehicleSetup(
                vehicle: vehicle,
                name: setupPreset.localizedName,
                isRoadBaseline: setupPreset.isRoadBaseline,
                updatedAt: referenceDate
            )
            vehicle.setups.append(baseline)
            vehicle.activeSetupID = baseline.id
        }

        for checklistPreset in presetBundle.checklists {
            let checklist = TrackChecklist(
                vehicle: vehicle,
                title: checklistPreset.localizedTitle,
                phase: checklistPreset.phase
            )
            for itemPreset in checklistPreset.items {
                let item = ChecklistItem(
                    checklist: checklist,
                    title: itemPreset.localizedTitle,
                    torqueSpecNm: itemPreset.torqueSpecNm,
                    isChecked: false,
                    sortOrder: itemPreset.sortOrder
                )
                checklist.items.append(item)
            }
            vehicle.checklists.append(checklist)
        }
    }
}
