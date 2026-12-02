import Foundation

/// Pure-Swift domain engine for track-day wear multipliers, tire heat-cycle counting,
/// and localized Setup Diff computation against a vehicle's Road Baseline.
public enum TrackEngine: Sendable {
    /// Display unit preference used when formatting setup pressure differentials.
    public enum PressureUnitPreference: String, Sendable, CaseIterable, Codable, Hashable {
        case bar
        case psi
    }

    /// Conversion constant from canonical bar pressures to psi.
    public static let barToPsiFactor: Double = 14.503773773

    /// Immutable value-type snapshot mirroring all tunable parameters of `VehicleSetup`.
    public struct SetupSnapshot: Sendable, Hashable {
        public var forkCompressionClicks: Int?
        public var forkReboundClicks: Int?
        public var forkPreloadTurns: Double?
        public var forkHeightMm: Double?
        public var shockCompressionClicks: Int?
        public var shockReboundClicks: Int?
        public var shockPreloadTurns: Double?

        public var targetColdFrontBar: Double?
        public var targetColdRearBar: Double?
        public var targetHotFrontBar: Double?
        public var targetHotRearBar: Double?

        public var frontSprocketTeeth: Int?
        public var rearSprocketTeeth: Int?
        public var engineMap: String?
        public var tractionControlLevel: String?
        public var engineBrakeLevel: String?
        public var antiWheelieLevel: String?

        /// Creates a setup snapshot with optional tunable parameters defaulting to `nil`.
        public init(
            forkCompressionClicks: Int? = nil,
            forkReboundClicks: Int? = nil,
            forkPreloadTurns: Double? = nil,
            forkHeightMm: Double? = nil,
            shockCompressionClicks: Int? = nil,
            shockReboundClicks: Int? = nil,
            shockPreloadTurns: Double? = nil,
            targetColdFrontBar: Double? = nil,
            targetColdRearBar: Double? = nil,
            targetHotFrontBar: Double? = nil,
            targetHotRearBar: Double? = nil,
            frontSprocketTeeth: Int? = nil,
            rearSprocketTeeth: Int? = nil,
            engineMap: String? = nil,
            tractionControlLevel: String? = nil,
            engineBrakeLevel: String? = nil,
            antiWheelieLevel: String? = nil
        ) {
            self.forkCompressionClicks = forkCompressionClicks
            self.forkReboundClicks = forkReboundClicks
            self.forkPreloadTurns = forkPreloadTurns
            self.forkHeightMm = forkHeightMm
            self.shockCompressionClicks = shockCompressionClicks
            self.shockReboundClicks = shockReboundClicks
            self.shockPreloadTurns = shockPreloadTurns
            self.targetColdFrontBar = targetColdFrontBar
            self.targetColdRearBar = targetColdRearBar
            self.targetHotFrontBar = targetHotFrontBar
            self.targetHotRearBar = targetHotRearBar
            self.frontSprocketTeeth = frontSprocketTeeth
            self.rearSprocketTeeth = rearSprocketTeeth
            self.engineMap = engineMap
            self.tractionControlLevel = tractionControlLevel
            self.engineBrakeLevel = engineBrakeLevel
            self.antiWheelieLevel = antiWheelieLevel
        }
    }

    /// Single localized difference between a target setup and its baseline reference.
    public struct SetupDiffItem: Sendable, Hashable, Identifiable {
        public let id: String
        public let label: String
        public let formattedSummary: String
        public let baselineDisplay: String
        public let targetDisplay: String

        /// Creates a setup diff entry.
        public init(
            id: String,
            label: String,
            formattedSummary: String,
            baselineDisplay: String,
            targetDisplay: String
        ) {
            self.id = id
            self.label = label
            self.formattedSummary = formattedSummary
            self.baselineDisplay = baselineDisplay
            self.targetDisplay = targetDisplay
        }
    }

    // MARK: - Track Wear Multiplier

    /// Computes the extra weighted track wear `Delta_u_extra = k_track * (m - 1)` without
    /// altering the real odometer. Returns `0` for `.roadOnly`, paused/inactive components,
    /// non-positive distance/hours, or multipliers `<= 1.0`.
    public static func extraTrackWear(
        trackUsageAmount: Double,
        multiplier: Double,
        isActive: Bool,
        isPaused: Bool,
        trackUsageMode: TrackUsageMode
    ) -> Double {
        guard trackUsageMode != .roadOnly,
              isActive,
              !isPaused,
              trackUsageAmount > 0,
              multiplier > 1.0 else {
            return 0
        }
        return trackUsageAmount * (multiplier - 1.0)
    }

    // MARK: - Tire Heat Cycles

    /// Returns `true` when `category` represents a road or track tire component.
    public static func isTireComponentCategory(_ category: ComponentCategory) -> Bool {
        switch category {
        case .tiresFront, .tiresRear, .tireSetSummer, .tireSetWinter:
            return true
        default:
            return false
        }
    }

    /// Returns `true` when a component should receive a heat-cycle increment on track sessions.
    public static func shouldCountHeatCycle(
        category: ComponentCategory,
        maxHeatCycles: Int?,
        isActive: Bool,
        isPaused: Bool
    ) -> Bool {
        isActive && !isPaused && (isTireComponentCategory(category) || maxHeatCycles != nil)
    }

    // MARK: - Setup Diff vs Road Baseline

    /// Converts canonical `bar` pressure to the requested display unit.
    public static func convertPressureFromBar(_ bar: Double, to unit: PressureUnitPreference) -> Double {
        switch unit {
        case .bar:
            return bar
        case .psi:
            return bar * barToPsiFactor
        }
    }

    /// Computes localized differences across all 16 suspension, target pressure, gearing,
    /// and electronics parameters between `target` and `baseline`.
    public static func computeSetupDiff(
        target: SetupSnapshot,
        baseline: SetupSnapshot,
        pressureUnit: PressureUnitPreference = .bar,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> [SetupDiffItem] {
        var diffs: [SetupDiffItem] = []

        func appendIfPresent(_ item: SetupDiffItem?) {
            if let item {
                diffs.append(item)
            }
        }

        // Suspension (7 items)
        appendIfPresent(diffIntField(
            id: "forkCompressionClicks",
            labelKey: "track.diff.fork_compression",
            unitKey: "unit.clicks",
            baseline: baseline.forkCompressionClicks,
            target: target.forkCompressionClicks,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffIntField(
            id: "forkReboundClicks",
            labelKey: "track.diff.fork_rebound",
            unitKey: "unit.clicks",
            baseline: baseline.forkReboundClicks,
            target: target.forkReboundClicks,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffDoubleField(
            id: "forkPreloadTurns",
            labelKey: "track.diff.fork_preload",
            unitKey: "unit.turns",
            baseline: baseline.forkPreloadTurns,
            target: target.forkPreloadTurns,
            maxFractionDigits: 2,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffDoubleField(
            id: "forkHeightMm",
            labelKey: "track.diff.fork_height",
            unitKey: "unit.mm",
            baseline: baseline.forkHeightMm,
            target: target.forkHeightMm,
            maxFractionDigits: 1,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffIntField(
            id: "shockCompressionClicks",
            labelKey: "track.diff.shock_compression",
            unitKey: "unit.clicks",
            baseline: baseline.shockCompressionClicks,
            target: target.shockCompressionClicks,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffIntField(
            id: "shockReboundClicks",
            labelKey: "track.diff.shock_rebound",
            unitKey: "unit.clicks",
            baseline: baseline.shockReboundClicks,
            target: target.shockReboundClicks,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffDoubleField(
            id: "shockPreloadTurns",
            labelKey: "track.diff.shock_preload",
            unitKey: "unit.turns",
            baseline: baseline.shockPreloadTurns,
            target: target.shockPreloadTurns,
            maxFractionDigits: 2,
            language: language,
            bundle: bundle
        ))

        // Canonical tire pressures converted to display unit (4 items)
        let pressureUnitKey = pressureUnit == .bar ? "unit.bar" : "unit.psi"
        let pressureDecimals = pressureUnit == .bar ? 2 : 1
        appendIfPresent(diffDoubleField(
            id: "targetColdFrontBar",
            labelKey: "track.diff.cold_front_pressure",
            unitKey: pressureUnitKey,
            baseline: baseline.targetColdFrontBar.map { convertPressureFromBar($0, to: pressureUnit) },
            target: target.targetColdFrontBar.map { convertPressureFromBar($0, to: pressureUnit) },
            maxFractionDigits: pressureDecimals,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffDoubleField(
            id: "targetColdRearBar",
            labelKey: "track.diff.cold_rear_pressure",
            unitKey: pressureUnitKey,
            baseline: baseline.targetColdRearBar.map { convertPressureFromBar($0, to: pressureUnit) },
            target: target.targetColdRearBar.map { convertPressureFromBar($0, to: pressureUnit) },
            maxFractionDigits: pressureDecimals,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffDoubleField(
            id: "targetHotFrontBar",
            labelKey: "track.diff.hot_front_pressure",
            unitKey: pressureUnitKey,
            baseline: baseline.targetHotFrontBar.map { convertPressureFromBar($0, to: pressureUnit) },
            target: target.targetHotFrontBar.map { convertPressureFromBar($0, to: pressureUnit) },
            maxFractionDigits: pressureDecimals,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffDoubleField(
            id: "targetHotRearBar",
            labelKey: "track.diff.hot_rear_pressure",
            unitKey: pressureUnitKey,
            baseline: baseline.targetHotRearBar.map { convertPressureFromBar($0, to: pressureUnit) },
            target: target.targetHotRearBar.map { convertPressureFromBar($0, to: pressureUnit) },
            maxFractionDigits: pressureDecimals,
            language: language,
            bundle: bundle
        ))

        // Gearing (1 combined item)
        appendIfPresent(diffSprocketsField(
            baselineFront: baseline.frontSprocketTeeth,
            baselineRear: baseline.rearSprocketTeeth,
            targetFront: target.frontSprocketTeeth,
            targetRear: target.rearSprocketTeeth,
            language: language,
            bundle: bundle
        ))

        // Electronics (4 items)
        appendIfPresent(diffStringField(
            id: "engineMap",
            labelKey: "track.diff.engine_map",
            baseline: baseline.engineMap,
            target: target.engineMap,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffStringField(
            id: "tractionControlLevel",
            labelKey: "track.diff.traction_control",
            baseline: baseline.tractionControlLevel,
            target: target.tractionControlLevel,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffStringField(
            id: "engineBrakeLevel",
            labelKey: "track.diff.engine_brake",
            baseline: baseline.engineBrakeLevel,
            target: target.engineBrakeLevel,
            language: language,
            bundle: bundle
        ))
        appendIfPresent(diffStringField(
            id: "antiWheelieLevel",
            labelKey: "track.diff.anti_wheelie",
            baseline: baseline.antiWheelieLevel,
            target: target.antiWheelieLevel,
            language: language,
            bundle: bundle
        ))

        return diffs
    }

    // MARK: - Private Diff Formatting Helpers

    private static func diffIntField(
        id: String,
        labelKey: String,
        unitKey: String,
        baseline: Int?,
        target: Int?,
        language: AppLanguage?,
        bundle: Bundle
    ) -> SetupDiffItem? {
        guard baseline != target else { return nil }

        let label = L10n.string(labelKey, language: language, bundle: bundle)
        let unit = L10n.string(unitKey, language: language, bundle: bundle)
        let noneText = L10n.string("common.none", language: language, bundle: bundle)

        if let b = baseline, let t = target {
            let delta = t - b
            let signedDelta = delta > 0 ? "+\(delta)" : "\(delta)"
            let baselineDisplay = "\(b) \(unit)"
            let targetDisplay = "\(t) \(unit)"
            let summary = L10n.format(
                "track.diff.format.delta_unit",
                language: language,
                bundle: bundle,
                label,
                signedDelta,
                unit
            )
            return SetupDiffItem(
                id: id,
                label: label,
                formattedSummary: summary,
                baselineDisplay: baselineDisplay,
                targetDisplay: targetDisplay
            )
        }

        let baselineDisplay = baseline.map { "\($0) \(unit)" } ?? noneText
        let targetDisplay = target.map { "\($0) \(unit)" } ?? noneText
        let summary = L10n.format(
            "track.diff.format.value_transition",
            language: language,
            bundle: bundle,
            label,
            baselineDisplay,
            targetDisplay
        )
        return SetupDiffItem(
            id: id,
            label: label,
            formattedSummary: summary,
            baselineDisplay: baselineDisplay,
            targetDisplay: targetDisplay
        )
    }

    private static func diffDoubleField(
        id: String,
        labelKey: String,
        unitKey: String,
        baseline: Double?,
        target: Double?,
        maxFractionDigits: Int,
        tolerance: Double = 1e-6,
        language: AppLanguage?,
        bundle: Bundle
    ) -> SetupDiffItem? {
        switch (baseline, target) {
        case (nil, nil):
            return nil
        case let (b?, t?) where abs(t - b) < tolerance:
            return nil
        default:
            break
        }

        let label = L10n.string(labelKey, language: language, bundle: bundle)
        let unit = L10n.string(unitKey, language: language, bundle: bundle)
        let noneText = L10n.string("common.none", language: language, bundle: bundle)
        let locale = L10n.locale(for: language)

        if let b = baseline, let t = target {
            let delta = t - b
            let signedDelta = formatDecimal(
                delta,
                maxFractionDigits: maxFractionDigits,
                signed: true,
                locale: locale
            )
            let baselineDisplay = "\(formatDecimal(b, maxFractionDigits: maxFractionDigits, signed: false, locale: locale)) \(unit)"
            let targetDisplay = "\(formatDecimal(t, maxFractionDigits: maxFractionDigits, signed: false, locale: locale)) \(unit)"
            let summary = L10n.format(
                "track.diff.format.delta_unit",
                language: language,
                bundle: bundle,
                label,
                signedDelta,
                unit
            )
            return SetupDiffItem(
                id: id,
                label: label,
                formattedSummary: summary,
                baselineDisplay: baselineDisplay,
                targetDisplay: targetDisplay
            )
        }

        let baselineDisplay = baseline.map {
            "\(formatDecimal($0, maxFractionDigits: maxFractionDigits, signed: false, locale: locale)) \(unit)"
        } ?? noneText
        let targetDisplay = target.map {
            "\(formatDecimal($0, maxFractionDigits: maxFractionDigits, signed: false, locale: locale)) \(unit)"
        } ?? noneText
        let summary = L10n.format(
            "track.diff.format.value_transition",
            language: language,
            bundle: bundle,
            label,
            baselineDisplay,
            targetDisplay
        )
        return SetupDiffItem(
            id: id,
            label: label,
            formattedSummary: summary,
            baselineDisplay: baselineDisplay,
            targetDisplay: targetDisplay
        )
    }

    private static func diffSprocketsField(
        baselineFront: Int?,
        baselineRear: Int?,
        targetFront: Int?,
        targetRear: Int?,
        language: AppLanguage?,
        bundle: Bundle
    ) -> SetupDiffItem? {
        guard baselineFront != targetFront || baselineRear != targetRear else {
            return nil
        }

        let label = L10n.string("track.diff.sprockets", language: language, bundle: bundle)
        let noneText = L10n.string("common.none", language: language, bundle: bundle)

        let baselineDisplay = formatSprockets(front: baselineFront, rear: baselineRear, noneText: noneText)
        let targetDisplay = formatSprockets(front: targetFront, rear: targetRear, noneText: noneText)
        let summary = L10n.format(
            "track.diff.format.value_transition",
            language: language,
            bundle: bundle,
            label,
            baselineDisplay,
            targetDisplay
        )

        return SetupDiffItem(
            id: "sprockets",
            label: label,
            formattedSummary: summary,
            baselineDisplay: baselineDisplay,
            targetDisplay: targetDisplay
        )
    }

    private static func formatSprockets(front: Int?, rear: Int?, noneText: String) -> String {
        switch (front, rear) {
        case (nil, nil):
            return noneText
        case let (f?, r?):
            return "\(f)/\(r)"
        case let (f?, nil):
            return "\(f)/—"
        case let (nil, r?):
            return "—/\(r)"
        }
    }

    private static func diffStringField(
        id: String,
        labelKey: String,
        baseline: String?,
        target: String?,
        language: AppLanguage?,
        bundle: Bundle
    ) -> SetupDiffItem? {
        let normalizedBaseline = normalizedNonEmpty(baseline)
        let normalizedTarget = normalizedNonEmpty(target)
        guard normalizedBaseline != normalizedTarget else {
            return nil
        }

        let label = L10n.string(labelKey, language: language, bundle: bundle)
        let noneText = L10n.string("common.none", language: language, bundle: bundle)
        let baselineDisplay = normalizedBaseline ?? noneText
        let targetDisplay = normalizedTarget ?? noneText
        let summary = L10n.format(
            "track.diff.format.value_transition",
            language: language,
            bundle: bundle,
            label,
            baselineDisplay,
            targetDisplay
        )

        return SetupDiffItem(
            id: id,
            label: label,
            formattedSummary: summary,
            baselineDisplay: baselineDisplay,
            targetDisplay: targetDisplay
        )
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func formatDecimal(
        _ value: Double,
        maxFractionDigits: Int,
        signed: Bool,
        locale: Locale
    ) -> String {
        let scale = pow(10.0, Double(maxFractionDigits))
        var rounded = (value * scale).rounded() / scale
        if abs(rounded) < 1e-9 {
            rounded = 0
        }

        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maxFractionDigits

        let magnitudeText = formatter.string(from: NSNumber(value: abs(rounded))) ?? "\(abs(rounded))"
        if rounded > 0 {
            return signed ? "+\(magnitudeText)" : magnitudeText
        }
        if rounded < 0 {
            return "-\(magnitudeText)"
        }
        return magnitudeText
    }
}

// MARK: - SwiftData @Model Adapters

extension TrackEngine.SetupSnapshot {
    /// Creates an immutable `SetupSnapshot` from a SwiftData `VehicleSetup` model.
    init(setup: VehicleSetup) {
        self.init(
            forkCompressionClicks: setup.forkCompressionClicks,
            forkReboundClicks: setup.forkReboundClicks,
            forkPreloadTurns: setup.forkPreloadTurns,
            forkHeightMm: setup.forkHeightMm,
            shockCompressionClicks: setup.shockCompressionClicks,
            shockReboundClicks: setup.shockReboundClicks,
            shockPreloadTurns: setup.shockPreloadTurns,
            targetColdFrontBar: setup.targetColdFrontBar,
            targetColdRearBar: setup.targetColdRearBar,
            targetHotFrontBar: setup.targetHotFrontBar,
            targetHotRearBar: setup.targetHotRearBar,
            frontSprocketTeeth: setup.frontSprocketTeeth,
            rearSprocketTeeth: setup.rearSprocketTeeth,
            engineMap: setup.engineMap,
            tractionControlLevel: setup.tractionControlLevel,
            engineBrakeLevel: setup.engineBrakeLevel,
            antiWheelieLevel: setup.antiWheelieLevel
        )
    }
}

extension TrackEngine {
    /// Applies a track day's real counter delta and component wear-multiplier bonus idempotently.
    /// Re-invoking on an already applied `TrackDay` (`multiplierApplied == true`) is a no-op.
    static func applyTrackDay(_ trackDay: TrackDay, to vehicle: Vehicle) {
        guard vehicle.trackUsageMode != .roadOnly else { return }
        guard !trackDay.multiplierApplied else { return }

        if trackDay.trackUsageAmount > 0 {
            vehicle.currentCounter += trackDay.trackUsageAmount
            let odometerLog = OdometerLog(
                vehicle: vehicle,
                value: vehicle.currentCounter,
                recordedAt: trackDay.date,
                source: .trackDay,
                note: trackDay.circuitName
            )
            vehicle.odometerLogs.append(odometerLog)

            for component in vehicle.components {
                let extraWear = extraTrackWear(
                    trackUsageAmount: trackDay.trackUsageAmount,
                    multiplier: component.trackWearMultiplier,
                    isActive: component.isActive,
                    isPaused: component.isPaused,
                    trackUsageMode: vehicle.trackUsageMode
                )
                if extraWear > 0 {
                    component.trackWearBonusUsage += extraWear
                }
            }
        }

        trackDay.multiplierApplied = true
    }

    /// Increments `currentHeatCycles` by 1 on all active, unpaused tire or heat-cycle-tracked components
    /// when `countedAsHeatCycle` is `true`.
    static func applyHeatCycleIfNeeded(
        countedAsHeatCycle: Bool,
        to components: [MaintenanceComponent]
    ) {
        guard countedAsHeatCycle else { return }

        for component in components where shouldCountHeatCycle(
            category: component.category,
            maxHeatCycles: component.maxHeatCycles,
            isActive: component.isActive,
            isPaused: component.isPaused
        ) {
            component.currentHeatCycles += 1
        }
    }

    /// Convenience adapter computing Setup Diff directly from `VehicleSetup` models.
    static func computeSetupDiff(
        target: VehicleSetup,
        baseline: VehicleSetup,
        pressureUnit: PressureUnitPreference = .bar,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> [SetupDiffItem] {
        computeSetupDiff(
            target: SetupSnapshot(setup: target),
            baseline: SetupSnapshot(setup: baseline),
            pressureUnit: pressureUnit,
            language: language,
            bundle: bundle
        )
    }
}
