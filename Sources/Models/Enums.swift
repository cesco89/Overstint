import Foundation

/// Broad vehicle categories supported by Overstint.
public enum VehicleType: String, Codable, CaseIterable, Sendable, Hashable {
    case motorcycle
    case scooter
    case car
    case other

    /// Localization key in `Localizable.xcstrings` for this vehicle type.
    public var localizationKey: String {
        switch self {
        case .car: "enum.vehicle_type.car"
        case .motorcycle: "enum.vehicle_type.motorcycle"
        case .scooter: "enum.vehicle_type.scooter"
        case .other: "enum.vehicle_type.other"
        }
    }
}

/// Usage profile determining whether track & paddock features and road bureaucracy are enabled.
public enum TrackUsageMode: String, Codable, CaseIterable, Sendable, Hashable {
    case roadOnly
    case mixedRoadAndTrack
    case trackOnly

    /// Localization key in `Localizable.xcstrings` for this usage mode.
    public var localizationKey: String {
        switch self {
        case .roadOnly: "enum.track_mode.road_only"
        case .mixedRoadAndTrack: "enum.track_mode.mixed_road_and_track"
        case .trackOnly: "enum.track_mode.track_only"
        }
    }
}

/// Primary counter unit tracked on a vehicle's odometer or hour meter.
public enum UsageUnit: String, Codable, CaseIterable, Sendable, Hashable {
    case kilometers
    case miles
    case hours
    case cycles

    /// Full unit name key in `Localizable.xcstrings` (e.g., `"Kilometers"` / `"Chilometri"`).
    public var localizationKey: String {
        switch self {
        case .kilometers: "enum.usage_unit.kilometers"
        case .miles: "enum.usage_unit.miles"
        case .hours: "enum.usage_unit.hours"
        case .cycles: "enum.usage_unit.cycles"
        }
    }

    /// Compact unit symbol key in `Localizable.xcstrings` (e.g., `"km"`, `"mi"`, `"h"`).
    public var shortUnitLocalizationKey: String {
        switch self {
        case .kilometers: "unit.km"
        case .miles: "unit.mi"
        case .hours: "unit.hours"
        case .cycles: "unit.cycles"
        }
    }

    /// Unit key for an amount shown next to it: an amount that displays as 1 hour (one decimal) uses the singular
    /// `unit.hour` ("1 ora", "1 hr"); everything else keeps `shortUnitLocalizationKey` (Phase 5.1).
    public func shortUnitLocalizationKey(forAmount amount: Double) -> String {
        if self == .hours, amount.isFinite, (max(0, amount) * 10).rounded() == 10 {
            return "unit.hour"
        }
        return shortUnitLocalizationKey
    }
}

/// Visual representation style chosen for a vehicle hero card.
public enum VehicleVisualStyle: String, Codable, CaseIterable, Sendable, Hashable {
    case cutoutPhoto
    case illustratedAI
    case silhouette

    /// Localization key in `Localizable.xcstrings` for this visual style.
    public var localizationKey: String {
        switch self {
        case .cutoutPhoto: "enum.visual_style.cutout_photo"
        case .illustratedAI: "enum.visual_style.illustrated_ai"
        case .silhouette: "enum.visual_style.silhouette"
        }
    }
}

/// Vector silhouette template category used as fallback or primary vehicle visual.
public enum SilhouetteCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case sedan
    case hatchback
    case suv
    case wagon
    case sportCar
    case nakedMoto
    case touringMoto
    case sportMoto
    case scooter
    case generic

    /// Localization key in `Localizable.xcstrings` for this silhouette category.
    public var localizationKey: String {
        switch self {
        case .sedan: "enum.silhouette.sedan"
        case .hatchback: "enum.silhouette.hatchback"
        case .suv: "enum.silhouette.suv"
        case .wagon: "enum.silhouette.wagon"
        case .sportCar: "enum.silhouette.sport_car"
        case .nakedMoto: "enum.silhouette.naked_moto"
        case .touringMoto: "enum.silhouette.touring_moto"
        case .sportMoto: "enum.silhouette.sport_moto"
        case .scooter: "enum.silhouette.scooter"
        case .generic: "enum.silhouette.generic"
        }
    }

    /// Suggested silhouette categories ordered for the given `VehicleType` (while `allCases` remains selectable).
    public static func suggestedCategories(for type: VehicleType) -> [SilhouetteCategory] {
        switch type {
        case .car:
            [.sedan, .hatchback, .suv, .wagon, .sportCar, .generic]
        case .motorcycle:
            [.nakedMoto, .sportMoto, .touringMoto, .generic]
        case .scooter:
            [.scooter, .generic]
        case .other:
            [.generic]
        }
    }

    /// Default silhouette category for a given `VehicleType`.
    public static func defaultCategory(for type: VehicleType) -> SilhouetteCategory {
        switch type {
        case .car: .sedan
        case .motorcycle: .nakedMoto
        case .scooter: .scooter
        case .other: .generic
        }
    }
}

/// Origin of an odometer or engine-hour reading.
public enum CounterLogSource: String, Codable, CaseIterable, Sendable, Hashable {
    case manual
    case serviceLog
    case trackDay
}

/// Cyclical maintenance or racing wear component classification.
public enum ComponentCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case serviceTagliando
    case brakePadsFront
    case brakePadsRear
    case tiresFront
    case tiresRear
    case tireSetSummer
    case tireSetWinter
    case chainDrive
    case brakeFluid
    case suspensionFork
    case suspensionShock
    case valveClearance
    case clutch
    case battery
    case sparkPlugs
    case timingBelt
    case custom

    /// Localization key in `Localizable.xcstrings` for the default component name.
    public var localizationKey: String {
        switch self {
        case .serviceTagliando: "preset.component.service_tagliando"
        case .brakePadsFront: "preset.component.brake_pads_front"
        case .brakePadsRear: "preset.component.brake_pads_rear"
        case .tiresFront: "preset.component.tires_front"
        case .tiresRear: "preset.component.tires_rear"
        case .tireSetSummer: "preset.component.tire_set_summer"
        case .tireSetWinter: "preset.component.tire_set_winter"
        case .chainDrive: "preset.component.chain_drive"
        case .brakeFluid: "preset.component.brake_fluid"
        case .suspensionFork: "preset.component.suspension_fork"
        case .suspensionShock: "preset.component.suspension_shock"
        case .valveClearance: "preset.component.valve_clearance"
        case .clutch: "preset.component.clutch"
        case .battery: "preset.component.battery"
        case .sparkPlugs: "preset.component.spark_plugs"
        case .timingBelt: "preset.component.timing_belt"
        case .custom: "preset.component.custom"
        }
    }
}

/// Scheduling trigger mode for a cyclical maintenance component.
public enum TriggerMode: String, Codable, CaseIterable, Sendable, Hashable {
    case usageOnly
    case timeOnly
    case bothFirstWins

    /// Localization key in `Localizable.xcstrings` for this trigger mode.
    public var localizationKey: String {
        switch self {
        case .usageOnly: "enum.trigger_mode.usage_only"
        case .timeOnly: "enum.trigger_mode.time_only"
        case .bothFirstWins: "enum.trigger_mode.both_first_wins"
        }
    }
}

/// Dominant asymmetric tire wear side (useful when deciding tire rotation/flipping).
public enum TireWearSide: String, Codable, CaseIterable, Sendable, Hashable {
    case left
    case right
    case balanced

    /// Localization key in `Localizable.xcstrings` for this dominant wear side.
    public var localizationKey: String {
        switch self {
        case .left: "enum.tire_wear_side.left"
        case .right: "enum.tire_wear_side.right"
        case .balanced: "enum.tire_wear_side.balanced"
        }
    }
}

/// Traffic-light wear status computed by `WearEngine`.
public enum WearStatus: String, Codable, CaseIterable, Sendable, Hashable {
    case paused
    case ok
    case warning
    case overdue

    /// Localization key in `Localizable.xcstrings` for this wear status badge.
    public var localizationKey: String {
        switch self {
        case .paused: "enum.wear_status.paused"
        case .ok: "enum.wear_status.ok"
        case .warning: "enum.wear_status.warning"
        case .overdue: "enum.wear_status.overdue"
        }
    }
}

/// Constraint dimension driving a component's current wear percentage.
public enum WearTriggerType: String, Codable, CaseIterable, Sendable, Hashable {
    case usage
    case time
    case heatCycles
}

/// Administrative, legal, or warranty deadline classification.
public enum DeadlineKind: String, Codable, CaseIterable, Sendable, Hashable {
    case revisione
    case assicurazione
    case bollo
    case warrantyManufacturer
    case warrantyExtended
    case custom

    /// Localization key in `Localizable.xcstrings` for this deadline kind.
    public var localizationKey: String {
        switch self {
        case .revisione: "enum.deadline_kind.revisione"
        case .assicurazione: "enum.deadline_kind.assicurazione"
        case .bollo: "enum.deadline_kind.bollo"
        case .warrantyManufacturer: "enum.deadline_kind.warranty_manufacturer"
        case .warrantyExtended: "enum.deadline_kind.warranty_extended"
        case .custom: "enum.deadline_kind.custom"
        }
    }
}

/// Three-in-one service log entry category.
public enum ServiceCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case ordinary
    case generalMaintenance
    case unexpectedRepair
    case warranty

    /// Localization key in `Localizable.xcstrings` for this service category.
    public var localizationKey: String {
        switch self {
        case .ordinary: "enum.service_category.ordinary"
        case .generalMaintenance: "enum.service_category.general_maintenance"
        case .unexpectedRepair: "enum.service_category.unexpected_repair"
        case .warranty: "enum.service_category.warranty"
        }
    }
}

/// Who performed the logged maintenance or repair work.
public enum PerformerType: String, Codable, CaseIterable, Sendable, Hashable {
    case diy
    case workshop
    case authorizedDealer

    /// Localization key in `Localizable.xcstrings` for this performer type.
    public var localizationKey: String {
        switch self {
        case .diy: "enum.performer_type.diy"
        case .workshop: "enum.performer_type.workshop"
        case .authorizedDealer: "enum.performer_type.authorized_dealer"
        }
    }
}

/// Coverage classification for warranty service logs.
public enum WarrantyClaimType: String, Codable, CaseIterable, Sendable, Hashable {
    case legalManufacturer
    case extended
    case officialRecall

    /// Localization key in `Localizable.xcstrings` for this warranty claim type.
    public var localizationKey: String {
        switch self {
        case .legalManufacturer: "enum.warranty_claim_type.legal_manufacturer"
        case .extended: "enum.warranty_claim_type.extended"
        case .officialRecall: "enum.warranty_claim_type.official_recall"
        }
    }
}

/// Weather condition recorded for a track day.
public enum TrackWeather: String, Codable, CaseIterable, Sendable, Hashable {
    case sunny
    case cloudy
    case damp
    case wet

    /// Localization key in `Localizable.xcstrings` for this weather condition.
    public var localizationKey: String {
        switch self {
        case .sunny: "enum.weather.sunny"
        case .cloudy: "enum.weather.cloudy"
        case .damp: "enum.weather.damp"
        case .wet: "enum.weather.wet"
        }
    }
}

/// Phase for technical paddock checklists (`Track Ready` vs `Back to Road`).
public enum ChecklistPhase: String, Codable, CaseIterable, Sendable, Hashable {
    case preTrack
    case postTrack

    /// Localization key in `Localizable.xcstrings` for this checklist phase title.
    public var localizationKey: String {
        switch self {
        case .preTrack: "preset.checklist.track_ready.title"
        case .postTrack: "preset.checklist.back_to_road.title"
        }
    }
}
