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

    /// Pure `Sendable` projection of a `TrackSession` used for track-day summary analytics.
    public struct TrackSessionSummaryInput: Sendable, Hashable, Identifiable {
        public let id: UUID
        public let sessionNumber: Int
        public let recordedAt: Date
        public let manualBestLapSeconds: Double?
        public let countedAsHeatCycle: Bool

        /// Creates an immutable track-session summary input.
        public init(
            id: UUID = UUID(),
            sessionNumber: Int = 1,
            recordedAt: Date = .now,
            manualBestLapSeconds: Double? = nil,
            countedAsHeatCycle: Bool = false
        ) {
            self.id = id
            self.sessionNumber = sessionNumber
            self.recordedAt = recordedAt
            self.manualBestLapSeconds = manualBestLapSeconds
            self.countedAsHeatCycle = countedAsHeatCycle
        }
    }

    /// Pure `Sendable` projection of a `TrackDay` used for track-day summary analytics.
    public struct TrackDaySummaryInput: Sendable, Hashable, Identifiable {
        public let id: UUID
        public let circuitName: String
        public let date: Date
        public let trackUsageAmount: Double
        public let registrationCost: Double
        public let logisticsCost: Double
        public let multiplierApplied: Bool
        public let sessions: [TrackSessionSummaryInput]

        /// Creates an immutable track-day summary input.
        public init(
            id: UUID = UUID(),
            circuitName: String,
            date: Date = .now,
            trackUsageAmount: Double = 0,
            registrationCost: Double = 0,
            logisticsCost: Double = 0,
            multiplierApplied: Bool = false,
            sessions: [TrackSessionSummaryInput] = []
        ) {
            self.id = id
            self.circuitName = circuitName
            self.date = date
            self.trackUsageAmount = trackUsageAmount
            self.registrationCost = registrationCost
            self.logisticsCost = logisticsCost
            self.multiplierApplied = multiplierApplied
            self.sessions = sessions
        }
    }

    /// Aggregated pure `Sendable` summary across a vehicle's track days and sessions.
    public struct TrackSummaryReport: Sendable, Hashable {
        public let totalTrackDays: Int
        public let totalSessions: Int
        public let totalTrackUsage: Double
        public let totalCost: Double
        public let overallBestLapSeconds: Double?
        public let bestLapByCircuit: [String: Double]

        /// Creates an immutable track-day summary report.
        public init(
            totalTrackDays: Int = 0,
            totalSessions: Int = 0,
            totalTrackUsage: Double = 0,
            totalCost: Double = 0,
            overallBestLapSeconds: Double? = nil,
            bestLapByCircuit: [String: Double] = [:]
        ) {
            self.totalTrackDays = totalTrackDays
            self.totalSessions = totalSessions
            self.totalTrackUsage = totalTrackUsage
            self.totalCost = totalCost
            self.overallBestLapSeconds = overallBestLapSeconds
            self.bestLapByCircuit = bestLapByCircuit
        }

        /// Returns the lowest recorded lap time for `circuitName` using trimmed case-insensitive matching.
        public func bestLap(forCircuit circuitName: String) -> Double? {
            let trimmed = circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if let exact = bestLapByCircuit[trimmed] {
                return exact
            }
            let lowercased = trimmed.lowercased()
            return bestLapByCircuit.first {
                $0.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lowercased
            }?.value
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

    /// Converts a pressure reading from `unit` back to canonical `bar`.
    public static func convertPressureToBar(_ value: Double, from unit: PressureUnitPreference) -> Double {
        switch unit {
        case .bar:
            return value
        case .psi:
            return value / barToPsiFactor
        }
    }

    // MARK: - Lap Times & Track Summaries

    /// Formats a positive lap time in seconds as `m:ss.ss` (or `m:ss.SSS` when `fractionalDigits == 3`),
    /// carrying fractional rounding overflow cleanly across minute boundaries.
    public static func formatLapTime(_ seconds: Double, fractionalDigits: Int = 2) -> String {
        let digits = min(3, max(2, fractionalDigits))
        let zeroFallback = digits == 3 ? "0:00.000" : "0:00.00"
        guard seconds.isFinite, seconds > 0 else {
            return zeroFallback
        }

        let intScale = digits == 3 ? 1000 : 100
        let scale = Double(intScale)
        let scaled = (seconds * scale).rounded()
        guard scaled.isFinite, scaled >= 0, scaled < Double(Int.max) else {
            return zeroFallback
        }

        let totalTicks = Int(scaled)
        let totalWholeSeconds = totalTicks / intScale
        let minutes = totalWholeSeconds / 60
        let remSeconds = totalWholeSeconds % 60
        let fraction = totalTicks % intScale
        let formatPattern = digits == 3 ? "%d:%02d.%03d" : "%d:%02d.%02d"
        return String(
            format: formatPattern,
            locale: Locale(identifier: "en_US_POSIX"),
            minutes,
            remSeconds,
            fraction
        )
    }

    /// Parses user-entered lap times (`m:ss.SSS`, `mm:ss.ss`, `m:ss`, `h:mm:ss.ss`, comma decimals,
    /// apostrophe/prime minute separators, or plain seconds) into positive seconds.
    public static func parseLapTime(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalized = trimmed
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "'", with: ":")
            .replacingOccurrences(of: "′", with: ":")
            .replacingOccurrences(of: "’", with: ":")

        let parts = normalized
            .split(separator: ":", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let total: Double
        switch parts.count {
        case 1:
            var secToken = parts[0]
            if secToken.lowercased().hasSuffix("s") {
                secToken = String(secToken.dropLast()).trimmingCharacters(in: .whitespaces)
            }
            guard !secToken.isEmpty,
                  !secToken.hasPrefix("+"),
                  let seconds = Double(secToken),
                  seconds.isFinite else {
                return nil
            }
            total = seconds

        case 2:
            let minStr = parts[0]
            let secStr = parts[1]
            guard !minStr.hasPrefix("+"),
                  !secStr.hasPrefix("+"),
                  let minutes = Int(minStr),
                  minutes >= 0,
                  let seconds = Double(secStr),
                  seconds.isFinite,
                  seconds >= 0,
                  seconds < 60 else {
                return nil
            }
            total = Double(minutes) * 60.0 + seconds

        case 3:
            let hrStr = parts[0]
            let minStr = parts[1]
            let secStr = parts[2]
            guard !hrStr.hasPrefix("+"),
                  !minStr.hasPrefix("+"),
                  !secStr.hasPrefix("+"),
                  let hours = Int(hrStr),
                  hours >= 0,
                  let minutes = Int(minStr),
                  (0..<60).contains(minutes),
                  let seconds = Double(secStr),
                  seconds.isFinite,
                  seconds >= 0,
                  seconds < 60 else {
                return nil
            }
            total = Double(hours) * 3600.0 + Double(minutes) * 60.0 + seconds

        default:
            return nil
        }

        guard total.isFinite, total > 0 else { return nil }
        return total
    }

    /// Returns the lowest valid positive lap time recorded in `trackDay`.
    public static func bestLapSeconds(for trackDay: TrackDaySummaryInput) -> Double? {
        trackDay.sessions
            .compactMap(\.manualBestLapSeconds)
            .filter { $0.isFinite && $0 > 0 }
            .min()
    }

    /// Aggregates track-day counts, session totals, usage, total cost, overall best lap,
    /// and lowest positive lap time per circuit across pure `Sendable` track-day snapshots.
    public static func summarizeTrackDays(_ days: [TrackDaySummaryInput]) -> TrackSummaryReport {
        var totalSessions = 0
        var totalTrackUsage = 0.0
        var totalCost = 0.0
        var overallBestLapSeconds: Double?
        var canonicalCircuitByLowercased: [String: String] = [:]
        var bestLapByLowercased: [String: Double] = [:]

        for day in days {
            totalSessions += day.sessions.count

            if day.trackUsageAmount.isFinite, day.trackUsageAmount > 0 {
                totalTrackUsage += day.trackUsageAmount
            }

            let registration = day.registrationCost.isFinite ? max(0, day.registrationCost) : 0
            let logistics = day.logisticsCost.isFinite ? max(0, day.logisticsCost) : 0
            totalCost += registration + logistics

            let trimmedCircuit = day.circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedCircuit = trimmedCircuit.lowercased()
            if !normalizedCircuit.isEmpty, canonicalCircuitByLowercased[normalizedCircuit] == nil {
                canonicalCircuitByLowercased[normalizedCircuit] = trimmedCircuit
            }

            for session in day.sessions {
                guard let lap = session.manualBestLapSeconds, lap.isFinite, lap > 0 else {
                    continue
                }
                if let currentOverall = overallBestLapSeconds {
                    overallBestLapSeconds = min(currentOverall, lap)
                } else {
                    overallBestLapSeconds = lap
                }

                if !normalizedCircuit.isEmpty {
                    if let currentCircuitBest = bestLapByLowercased[normalizedCircuit] {
                        bestLapByLowercased[normalizedCircuit] = min(currentCircuitBest, lap)
                    } else {
                        bestLapByLowercased[normalizedCircuit] = lap
                    }
                }
            }
        }

        var bestLapByCircuit: [String: Double] = [:]
        for (normalizedCircuit, bestLap) in bestLapByLowercased {
            if let canonicalCircuit = canonicalCircuitByLowercased[normalizedCircuit] {
                bestLapByCircuit[canonicalCircuit] = bestLap
            }
        }

        return TrackSummaryReport(
            totalTrackDays: days.count,
            totalSessions: totalSessions,
            totalTrackUsage: totalTrackUsage,
            totalCost: totalCost,
            overallBestLapSeconds: overallBestLapSeconds,
            bestLapByCircuit: bestLapByCircuit
        )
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
        let locale = L10n.displayLocale(for: language)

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

extension TrackEngine.TrackSessionSummaryInput {
    /// Creates an immutable `TrackSessionSummaryInput` from a SwiftData `TrackSession` model.
    @MainActor
    init(session: TrackSession) {
        self.init(
            id: session.id,
            sessionNumber: session.sessionNumber,
            recordedAt: session.recordedAt,
            manualBestLapSeconds: session.manualBestLapSeconds,
            countedAsHeatCycle: session.countedAsHeatCycle
        )
    }
}

extension TrackEngine.TrackDaySummaryInput {
    /// Creates an immutable `TrackDaySummaryInput` from a SwiftData `TrackDay` model.
    @MainActor
    init(trackDay: TrackDay) {
        self.init(
            id: trackDay.id,
            circuitName: trackDay.circuitName,
            date: trackDay.date,
            trackUsageAmount: trackDay.trackUsageAmount,
            registrationCost: trackDay.registrationCost,
            logisticsCost: trackDay.logisticsCost,
            multiplierApplied: trackDay.multiplierApplied,
            sessions: trackDay.sessions.map(TrackEngine.TrackSessionSummaryInput.init(session:))
        )
    }
}

extension TrackEngine {
    /// Applies a track day's real counter delta and component wear-multiplier bonus idempotently.
    /// Re-invoking on an already applied `TrackDay` (`multiplierApplied == true`) is a no-op.
    /// Records undo data (log id, per-component bonus and last service date) used by subtractAppliedUsage.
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
            trackDay.appliedOdometerLogID = odometerLog.id

            var appliedIDs: [UUID] = []
            var appliedBonuses: [Double] = []
            var appliedResetDates: [Date] = []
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
                if !component.isPaused {
                    appliedIDs.append(component.id)
                    appliedBonuses.append(max(0, extraWear))
                    appliedResetDates.append(component.lastResetDate)
                }
            }
            trackDay.appliedComponentIDs = appliedIDs
            trackDay.appliedComponentBonuses = appliedBonuses
            trackDay.appliedComponentResetDates = appliedResetDates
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

    /// Safely decrements `currentHeatCycles` (clamped `>= 0`) on active, unpaused tire or
    /// heat-cycle-tracked components when reverting a session that counted as a heat cycle.
    static func revertHeatCycleIfNeeded(
        countedAsHeatCycle: Bool,
        from components: [MaintenanceComponent]
    ) {
        guard countedAsHeatCycle else { return }

        for component in components where shouldCountHeatCycle(
            category: component.category,
            maxHeatCycles: component.maxHeatCycles,
            isActive: component.isActive,
            isPaused: component.isPaused
        ) {
            component.currentHeatCycles = max(0, component.currentHeatCycles - 1)
        }
    }

    /// Aggregates a summary report directly from `@MainActor` SwiftData `TrackDay` models.
    @MainActor
    static func summarizeTrackDays(_ days: [TrackDay]) -> TrackSummaryReport {
        summarizeTrackDays(days.map(TrackDaySummaryInput.init(trackDay:)))
    }

    /// Returns the lowest valid positive lap time recorded in a `@MainActor` SwiftData `TrackDay`.
    @MainActor
    static func bestLapSeconds(for trackDay: TrackDay) -> Double? {
        trackDay.sessions
            .compactMap(\.manualBestLapSeconds)
            .filter { $0.isFinite && $0 > 0 }
            .min()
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

    // MARK: - Paddock Pro Helpers (Gearing, Sag, Lap Delta, Share Sheet)

    public struct GearingComparisonResult: Sendable, Equatable {
        public let ratio: Double
        public let baselineRatio: Double
        public let deltaPercent: Double
        public let frontDelta: Int
        public let rearDelta: Int
    }

    public struct SagCalculationResult: Sendable, Equatable {
        public let staticSagMm: Double
        public let riderSagMm: Double
    }

    /// Compares a target sprocket pair against a Road Baseline sprocket pair.
    /// Positive `deltaPercent` means shorter gearing (more acceleration); negative means taller gearing.
    public static func compareGearing(
        front: Int,
        rear: Int,
        baselineFront: Int,
        baselineRear: Int
    ) -> GearingComparisonResult? {
        guard front > 0, rear > 0, baselineFront > 0, baselineRear > 0 else {
            return nil
        }
        let ratio = Double(rear) / Double(front)
        let baselineRatio = Double(baselineRear) / Double(baselineFront)
        let deltaPercent = ((ratio - baselineRatio) / baselineRatio) * 100.0
        return GearingComparisonResult(
            ratio: ratio,
            baselineRatio: baselineRatio,
            deltaPercent: deltaPercent,
            frontDelta: front - baselineFront,
            rearDelta: rear - baselineRear
        )
    }

    /// Computes Static Sag (`L1 - L2`) and Rider Sag (`L1 - L3`) from suspension measurements in mm.
    public static func calculateSag(
        unloadedMm: Double,
        staticMm: Double,
        riderMm: Double
    ) -> SagCalculationResult? {
        guard unloadedMm.isFinite, staticMm.isFinite, riderMm.isFinite,
              unloadedMm > 0, staticMm >= 0, riderMm >= 0 else {
            return nil
        }
        return SagCalculationResult(
            staticSagMm: max(0, unloadedMm - staticMm),
            riderSagMm: max(0, unloadedMm - riderMm)
        )
    }

    /// Formats a lap-time delta in seconds with explicit leading sign (e.g., `"-0.42s"` or `"+1.15s"`).
    /// The number keeps the timing dot in every language (Phase 4, Q12); the unit comes from `unit.seconds_short`.
    public static func formatLapDelta(
        _ deltaSeconds: Double,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> String {
        let unit = L10n.string("unit.seconds_short", language: language, bundle: bundle)
        guard deltaSeconds.isFinite else { return "0.00" + unit }
        let sign = deltaSeconds < 0 ? "-" : "+"
        return String(format: "%@%.2f", sign, abs(deltaSeconds)) + unit
    }

    /// Formats a compact, shareable text card for a `VehicleSetup` (with optional Diff vs. Road Baseline).
    static func formatSetupShareText(
        vehicleName: String,
        setupName: String,
        circuitName: String?,
        snapshot: SetupSnapshot,
        baseline: SetupSnapshot?,
        pressureUnit: PressureUnitPreference,
        language: AppLanguage,
        locale: Locale = .current
    ) -> String {
        var lines: [String] = []
        let headerTitle = [vehicleName, setupName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
        lines.append("🏁 \(headerTitle)")
        if let circuit = circuitName?.trimmingCharacters(in: .whitespacesAndNewlines), !circuit.isEmpty {
            lines.append("📍 \(circuit)")
        }

        let pressureSymbol = L10n.string(pressureUnit.localizationKey, language: language)
        func fmtPressure(_ bar: Double?) -> String? {
            guard let bar else { return nil }
            let val = convertPressureFromBar(bar, to: pressureUnit)
            let formatted = val.formatted(.number.precision(.fractionLength(1)).locale(locale))
            return "\(formatted) \(pressureSymbol)"
        }

        var suspensionLines: [String] = []
        if let v = snapshot.forkCompressionClicks { suspensionLines.append("• \(L10n.string("track.diff.fork_compression", language: language)): \(v)") }
        if let v = snapshot.forkReboundClicks { suspensionLines.append("• \(L10n.string("track.diff.fork_rebound", language: language)): \(v)") }
        if let v = snapshot.forkPreloadTurns { suspensionLines.append("• \(L10n.string("track.diff.fork_preload", language: language)): \(v)") }
        if let v = snapshot.forkHeightMm { suspensionLines.append("• \(L10n.string("track.diff.fork_height", language: language)): \(v) mm") }
        if let v = snapshot.shockCompressionClicks { suspensionLines.append("• \(L10n.string("track.diff.shock_compression", language: language)): \(v)") }
        if let v = snapshot.shockReboundClicks { suspensionLines.append("• \(L10n.string("track.diff.shock_rebound", language: language)): \(v)") }
        if let v = snapshot.shockPreloadTurns { suspensionLines.append("• \(L10n.string("track.diff.shock_preload", language: language)): \(v)") }

        if !suspensionLines.isEmpty {
            lines.append("")
            lines.append(L10n.string("track.setup.section.suspension", language: language))
            lines.append(contentsOf: suspensionLines)
        }

        var pressureLines: [String] = []
        if let v = fmtPressure(snapshot.targetColdFrontBar) { pressureLines.append("• \(L10n.string("track.diff.cold_front_pressure", language: language)): \(v)") }
        if let v = fmtPressure(snapshot.targetColdRearBar) { pressureLines.append("• \(L10n.string("track.diff.cold_rear_pressure", language: language)): \(v)") }
        if let v = fmtPressure(snapshot.targetHotFrontBar) { pressureLines.append("• \(L10n.string("track.diff.hot_front_pressure", language: language)): \(v)") }
        if let v = fmtPressure(snapshot.targetHotRearBar) { pressureLines.append("• \(L10n.string("track.diff.hot_rear_pressure", language: language)): \(v)") }

        if !pressureLines.isEmpty {
            lines.append("")
            lines.append(L10n.format("track.setup.section.pressures_format", language: language, pressureSymbol))
            lines.append(contentsOf: pressureLines)
        }

        if let f = snapshot.frontSprocketTeeth, let r = snapshot.rearSprocketTeeth, f > 0, r > 0 {
            let ratio = (Double(r) / Double(f)).formatted(.number.precision(.fractionLength(2)).locale(locale))
            lines.append("")
            lines.append("\(L10n.string("track.diff.sprockets", language: language)): \(f)/\(r) (\(ratio))")
        }

        var elecLines: [String] = []
        if let v = normalizedNonEmpty(snapshot.engineMap) { elecLines.append("• \(L10n.string("track.diff.engine_map", language: language)): \(v)") }
        if let v = normalizedNonEmpty(snapshot.tractionControlLevel) { elecLines.append("• \(L10n.string("track.diff.traction_control", language: language)): \(v)") }
        if let v = normalizedNonEmpty(snapshot.engineBrakeLevel) { elecLines.append("• \(L10n.string("track.diff.engine_brake", language: language)): \(v)") }
        if let v = normalizedNonEmpty(snapshot.antiWheelieLevel) { elecLines.append("• \(L10n.string("track.diff.anti_wheelie", language: language)): \(v)") }
        if !elecLines.isEmpty {
            lines.append("")
            lines.append(L10n.string("track.setup.section.electronics", language: language))
            lines.append(contentsOf: elecLines)
        }

        if let baseline {
            let diffs = computeSetupDiff(
                target: snapshot,
                baseline: baseline,
                pressureUnit: pressureUnit,
                language: language
            )
            if !diffs.isEmpty {
                lines.append("")
                lines.append("Δ vs. \(L10n.string("track.setup.road_baseline", language: language)):")
                for diff in diffs {
                    lines.append("• \(diff.formattedSummary)")
                }
            }
        }

        return lines.joined(separator: "\n")
    }
}

// MARK: - Usage from Laps and Minutes (Phase 3.1)

extension TrackEngine {
    static let metersPerMile: Double = 1609.344
    static let lapCountRange: ClosedRange<Int> = 0...200
    static let sessionMinutesRange: ClosedRange<Int> = 1...600

    /// Sum of positive lap counts; nil entries count 0.
    static func totalLaps(_ lapCounts: [Int?]) -> Int {
        lapCounts.reduce(0) { $0 + max(0, $1 ?? 0) }
    }

    /// Sum of positive minutes; nil entries count 0.
    static func totalMinutes(_ minutes: [Int?]) -> Int {
        minutes.reduce(0) { $0 + max(0, $1 ?? 0) }
    }

    /// Distance in km; nil when the length is nil, not finite or <= 0. 0 laps -> 0.
    static func distanceKm(lengthMeters: Double?, totalLaps: Int) -> Double? {
        guard let lengthMeters, lengthMeters.isFinite, lengthMeters > 0 else { return nil }
        return lengthMeters / 1000.0 * Double(max(0, totalLaps))
    }

    /// Usage in the vehicle unit, or nil when it cannot be computed:
    /// .kilometers -> distanceKm; .miles -> distanceKm * 1000 / metersPerMile;
    /// .hours -> totalMinutes / 60 (0 when no session has minutes, so removed minutes are not kept); .cycles -> nil.
    static func computedTrackUsage(
        unit: UsageUnit,
        lengthMeters: Double?,
        lapCounts: [Int?],
        durationMinutes: [Int?]
    ) -> Double? {
        switch unit {
        case .kilometers:
            return distanceKm(lengthMeters: lengthMeters, totalLaps: totalLaps(lapCounts))
        case .miles:
            guard let km = distanceKm(lengthMeters: lengthMeters, totalLaps: totalLaps(lapCounts)) else { return nil }
            return km * 1000.0 / metersPerMile
        case .hours:
            return Double(totalMinutes(durationMinutes)) / 60.0
        case .cycles:
            return nil
        }
    }

    /// "8" -> 8; "" -> nil (valid, not entered); returns (value, isValid). Digits only, inside lapCountRange.
    static func parseLapCount(_ text: String) -> (value: Int?, isValid: Bool) {
        parseWholeNumber(text, range: lapCountRange)
    }

    /// Same for minutes inside sessionMinutesRange.
    static func parseSessionMinutes(_ text: String) -> (value: Int?, isValid: Bool) {
        parseWholeNumber(text, range: sessionMinutesRange)
    }

    private static func parseWholeNumber(_ text: String, range: ClosedRange<Int>) -> (value: Int?, isValid: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return (nil, true) }
        guard trimmed.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
              let value = Int(trimmed),
              range.contains(value) else { return (nil, false) }
        return (value, true)
    }

    /// Legacy protection: a non-applied day that already has hand-typed usage but no session with laps or minutes yet
    /// is switched to manual mode, so the first computed value never overwrites the typed amount. Call it BEFORE
    /// saving or deleting a session. Returns true when the day was switched.
    @MainActor
    @discardableResult
    static func protectManualUsageBeforeSessionChange(_ trackDay: TrackDay) -> Bool {
        guard !trackDay.multiplierApplied, !trackDay.usageManualOverride, trackDay.trackUsageAmount > 0 else { return false }
        let hasSessionUsage = trackDay.sessions.contains { $0.lapCount != nil || $0.durationMinutes != nil }
        guard !hasSessionUsage else { return false }
        trackDay.usageManualOverride = true
        return true
    }

    /// Initial state of the "manual usage" toggle when an existing, non-applied day is opened for editing.
    /// km/mi without a valid stored length: a stored override was forced by the missing length (the toggle is hidden then),
    /// so it is ignored; manual only when a typed value exists and no session has laps (V-L1, legacy km days).
    /// km/mi with a length: the user's choice (Q4). Hours: the user's choice, or a typed value with no session minutes (legacy, M4).
    /// Cycles: never computed.
    static func initialManualUsage(
        unit: UsageUnit,
        storedOverride: Bool,
        storedLengthMeters: Double?,
        usageAmount: Double,
        lapCounts: [Int?],
        durationMinutes: [Int?]
    ) -> Bool {
        let hasTypedValue = usageAmount > 0
        switch unit {
        case .kilometers, .miles:
            guard distanceKm(lengthMeters: storedLengthMeters, totalLaps: 0) != nil else {
                return hasTypedValue && totalLaps(lapCounts) == 0
            }
            return storedOverride
        case .hours:
            return storedOverride || (hasTypedValue && totalMinutes(durationMinutes) == 0)
        case .cycles:
            return storedOverride || hasTypedValue
        }
    }

    /// Writes the computed usage into `trackDay.trackUsageAmount` when the day is not applied, not in manual mode and a value
    /// can be computed. Returns true when the stored value changed. Never touches counters or wear (Apply does).
    /// Legacy hand-typed days are protected by protectManualUsageBeforeSessionChange, which callers run before the change.
    @MainActor
    static func refreshComputedTrackUsage(_ trackDay: TrackDay, unit: UsageUnit) -> Bool {
        guard !trackDay.multiplierApplied, !trackDay.usageManualOverride else { return false }
        guard let usage = computedTrackUsage(
            unit: unit,
            lengthMeters: trackDay.circuitLengthMeters,
            lapCounts: trackDay.sessions.map(\.lapCount),
            durationMinutes: trackDay.sessions.map(\.durationMinutes)
        ) else { return false }
        guard abs(usage - trackDay.trackUsageAmount) > 1e-12 else { return false }
        trackDay.trackUsageAmount = usage
        return true
    }
}

// MARK: - Undo of Applied Usage on Delete (Phase 3.1, G1)

extension TrackEngine {
    /// Effect of "subtract" for a track day being deleted (read-only preview for the dialog and the delete).
    struct AppliedUsageUndo: Sendable, Hashable {
        /// Removed from the vehicle counter: min(trackUsageAmount, currentCounter), never negative.
        let counterReduction: Double
        /// In the Apply snapshot, last service date unchanged: lose what Apply added.
        let subtractedComponentIDs: [UUID]
        /// In the Apply snapshot, last service date changed after Apply to a calendar day before the track day (service or correction
        /// recorded later but dated earlier): only the day's counter usage still in their wear is removed; bonus and heat cycles stay.
        let servicedBeforeDayComponentIDs: [UUID]
        /// Not paused and serviced or corrected on or after the day's date, or not in the snapshot (added later, paused at Apply): wear kept.
        let keptComponentIDs: [UUID]
    }

    /// Applied day with usage and undo data (applied with v1.0.2 or later): the delete dialog offers the choice.
    static func canSubtractAppliedUsage(_ trackDay: TrackDay) -> Bool {
        trackDay.multiplierApplied
            && trackDay.trackUsageAmount > 0
            && trackDay.appliedOdometerLogID != nil
            && trackDay.appliedComponentIDs.count == trackDay.appliedComponentBonuses.count
            && trackDay.appliedComponentIDs.count == trackDay.appliedComponentResetDates.count
    }

    /// Applied day with usage but no undo data (applied before this update or restored from an older backup).
    static func isAppliedWithoutUndoData(_ trackDay: TrackDay) -> Bool {
        trackDay.multiplierApplied && trackDay.trackUsageAmount > 0 && !canSubtractAppliedUsage(trackDay)
    }

    /// nil when `canSubtractAppliedUsage` is false. Time-only components are never listed; paused components not lived are not listed.
    /// A service on the same calendar day as the track day counts as after it (order inside the day unknown; keeping wear is the safe side).
    static func appliedUsageUndo(for trackDay: TrackDay, vehicle: Vehicle, calendar: Calendar = .current) -> AppliedUsageUndo? {
        guard canSubtractAppliedUsage(trackDay) else { return nil }
        var snapshotDates: [UUID: Date] = [:]
        for (id, date) in zip(trackDay.appliedComponentIDs, trackDay.appliedComponentResetDates) where snapshotDates[id] == nil {
            snapshotDates[id] = date
        }
        let dayStart = calendar.startOfDay(for: trackDay.date)
        var subtracted: [UUID] = []
        var servicedBefore: [UUID] = []
        var kept: [UUID] = []
        for component in vehicle.components where component.triggerMode != .timeOnly {
            if let date = snapshotDates[component.id] {
                if component.lastResetDate == date {
                    subtracted.append(component.id)
                    continue
                }
                if calendar.startOfDay(for: component.lastResetDate) < dayStart {
                    servicedBefore.append(component.id)
                    continue
                }
            }
            if !component.isPaused {
                kept.append(component.id)
            }
        }
        return AppliedUsageUndo(
            counterReduction: min(trackDay.trackUsageAmount, max(0, vehicle.currentCounter)),
            subtractedComponentIDs: subtracted,
            servicedBeforeDayComponentIDs: servicedBefore,
            keptComponentIDs: kept
        )
    }

    /// "Subtract" (user choice, never automatic): lowers the counter and the wear added by Apply (rules in 13-PLAN.md Design).
    /// Components unchanged since Apply keep their last service counter and date, so deleting that service can still restore their wear.
    /// Not when the counter was lowered by hand below their last service counter: then they are re-based to the new counter (V13-L1).
    /// Returns the Apply odometer log, already removed from `vehicle.odometerLogs`, for the caller to delete from its context;
    /// nil when the day has no undo data (then nothing changes) or when the Apply odometer log is missing (counter and wear are
    /// still lowered). Heat cycles are not touched.
    @discardableResult
    static func subtractAppliedUsage(
        of trackDay: TrackDay,
        from vehicle: Vehicle,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> OdometerLog? {
        guard let undo = appliedUsageUndo(for: trackDay, vehicle: vehicle, calendar: calendar) else { return nil }
        let oldCounter = vehicle.currentCounter
        let reduction = undo.counterReduction
        let newCounter = max(0, oldCounter - reduction)
        var bonusByID: [UUID: Double] = [:]
        for (id, bonus) in zip(trackDay.appliedComponentIDs, trackDay.appliedComponentBonuses) where bonusByID[id] == nil {
            bonusByID[id] = bonus.isFinite ? max(0, bonus) : 0
        }
        let subtractedIDs = Set(undo.subtractedComponentIDs)
        let keptIDs = Set(undo.keptComponentIDs)
        let servicedBeforeIDs = Set(undo.servicedBeforeDayComponentIDs)
        var counterAfterApply: Double?
        if let logID = trackDay.appliedOdometerLogID,
           let appliedLog = vehicle.odometerLogs.first(where: { $0.id == logID }) {
            counterAfterApply = appliedLog.value
        }
        var targets: [(component: MaintenanceComponent, used: Double, bonus: Double)] = []
        for component in vehicle.components {
            // Counter above the last service holds the whole reduction (1e-6: float noise of Apply's addition). Otherwise the counter was
            // lowered by hand below the last service: re-base, or the next road use would not be counted (V13-L1).
            let coversReduction = oldCounter - component.lastResetCounter >= reduction - 1e-6
            if subtractedIDs.contains(component.id) {
                let storedBonus = bonusByID[component.id] ?? 0
                let newBonus = max(0, component.trackWearBonusUsage - storedBonus)
                if component.isPaused {
                    // Paused after Apply: the day's counter usage is in the pause accumulator; lastResetCounter is not read while paused.
                    component.accumulatedUsageBeforePause = max(0, component.accumulatedUsageBeforePause - reduction)
                    component.trackWearBonusUsage = newBonus
                } else if component.accumulatedUsageBeforePause <= 0, coversReduction {
                    // Exact inverse of Apply: the counter part falls with the counter; last service counter and date stay (V12-L1).
                    component.trackWearBonusUsage = newBonus
                } else {
                    let used = WearEngine.evaluate(
                        component: component,
                        currentCounter: oldCounter,
                        usageUnit: vehicle.usageUnit,
                        referenceDate: referenceDate
                    ).effectiveUsage
                    targets.append((component: component, used: max(0, used - reduction - storedBonus), bonus: newBonus))
                }
            } else if servicedBeforeIDs.contains(component.id) {
                var dayUsage: Double = 0
                if let counterAfterApply {
                    dayUsage = min(reduction, max(0, counterAfterApply - component.lastResetCounter))
                }
                if !component.isPaused, component.accumulatedUsageBeforePause <= 0, dayUsage >= reduction, coversReduction {
                    // Its wear holds the whole day: the counter drop removes it; last service counter and date stay.
                    continue
                }
                let used = WearEngine.evaluate(
                    component: component,
                    currentCounter: oldCounter,
                    usageUnit: vehicle.usageUnit,
                    referenceDate: referenceDate
                ).effectiveUsage
                targets.append((component: component, used: max(0, used - dayUsage), bonus: component.trackWearBonusUsage))
            } else if keptIDs.contains(component.id) {
                let used = WearEngine.evaluate(
                    component: component,
                    currentCounter: oldCounter,
                    usageUnit: vehicle.usageUnit,
                    referenceDate: referenceDate
                ).effectiveUsage
                targets.append((component: component, used: used, bonus: component.trackWearBonusUsage))
            }
        }
        vehicle.currentCounter = newCounter
        for target in targets {
            let state = ComponentWearBaseline.state(
                used: target.used,
                lastServiceDate: target.component.lastResetDate,
                currentCounter: newCounter,
                isPaused: target.component.isPaused,
                existingTrackBonus: target.bonus,
                referenceDate: max(referenceDate, target.component.lastResetDate)
            )
            ComponentWearBaseline.apply(state, to: target.component)
        }
        guard let logID = trackDay.appliedOdometerLogID,
              let log = vehicle.odometerLogs.first(where: { $0.id == logID }) else {
            return nil
        }
        vehicle.odometerLogs.removeAll { $0.id == logID }
        return log
    }

    /// Changes made when a track day is deleted, before the caller removes it: heat cycles of its counted sessions and,
    /// only when the user chose it, the applied usage (D2). Returns the odometer log the caller must delete from its context.
    /// Heat cycles are not reverted on components serviced or corrected after Apply, nor on time-only components serviced on or
    /// after the day (their count was reset or rewritten).
    @discardableResult
    static func prepareTrackDayDeletion(
        _ trackDay: TrackDay,
        vehicle: Vehicle,
        subtractingUsage: Bool,
        calendar: Calendar = .current
    ) -> OdometerLog? {
        let countedSessions = trackDay.sessions.filter(\.countedAsHeatCycle).count
        guard canSubtractAppliedUsage(trackDay) else {
            for _ in 0..<countedSessions {
                revertHeatCycleIfNeeded(countedAsHeatCycle: true, from: vehicle.components)
            }
            return nil
        }
        guard subtractingUsage else { return nil }
        let undo = appliedUsageUndo(for: trackDay, vehicle: vehicle, calendar: calendar)
        var excludedIDs = Set(undo?.keptComponentIDs ?? [])
        excludedIDs.formUnion(undo?.servicedBeforeDayComponentIDs ?? [])
        // Time-only components are not in the undo lists: one serviced or replaced on or after the day has a fresh
        // heat cycle count, so it keeps it (V12-L3, same "on or after the day" rule as appliedUsageUndo).
        let dayStart = calendar.startOfDay(for: trackDay.date)
        for component in vehicle.components where component.triggerMode == .timeOnly
            && calendar.startOfDay(for: component.lastResetDate) >= dayStart {
            excludedIDs.insert(component.id)
        }
        let heatCycleComponents = vehicle.components.filter { !excludedIDs.contains($0.id) }
        for _ in 0..<countedSessions {
            revertHeatCycleIfNeeded(countedAsHeatCycle: true, from: heatCycleComponents)
        }
        return subtractAppliedUsage(of: trackDay, from: vehicle, calendar: calendar)
    }
}
