import Foundation

/// Immutable `Sendable` counter reading sample used by `ProjectionEngine`.
struct OdometerSample: Sendable, Hashable {
    var value: Double
    var recordedAt: Date

    init(value: Double, recordedAt: Date) {
        self.value = value
        self.recordedAt = recordedAt
    }
}

/// Pure `Sendable` input snapshot for computing moving-average wear velocity and due-date projections.
struct ProjectionInput: Sendable, Hashable {
    var samples: [OdometerSample]
    var storageIntervals: [SeasonalStorageInterval]
    var remainingUsage: Double?
    var timeDueDate: Date?
    var isComponentPaused: Bool
    var isVehicleInSeasonalStorage: Bool
    var referenceDate: Date
    var windowDays: Int
    var minimumActiveDays: Double
    var minimumSampleCount: Int

    init(
        samples: [OdometerSample],
        storageIntervals: [SeasonalStorageInterval] = [],
        remainingUsage: Double? = nil,
        timeDueDate: Date? = nil,
        isComponentPaused: Bool = false,
        isVehicleInSeasonalStorage: Bool = false,
        referenceDate: Date = .now,
        windowDays: Int = 180,
        minimumActiveDays: Double = 7.0,
        minimumSampleCount: Int = 2
    ) {
        self.samples = samples
        self.storageIntervals = storageIntervals
        self.remainingUsage = remainingUsage
        self.timeDueDate = timeDueDate
        self.isComponentPaused = isComponentPaused
        self.isVehicleInSeasonalStorage = isVehicleInSeasonalStorage
        self.referenceDate = referenceDate
        self.windowDays = windowDays
        self.minimumActiveDays = minimumActiveDays
        self.minimumSampleCount = minimumSampleCount
    }
}

/// Pure `Sendable` result produced by `ProjectionEngine.project(...)`.
struct ProjectionResult: Sendable, Hashable {
    let dailyVelocity: Double?
    let activeDaysInWindow: Double
    let sampleCountInWindow: Int
    let usageEstimatedDueDate: Date?
    let timeDueDate: Date?
    let earliestDueDate: Date?
    let dominantEstimatedTrigger: WearTriggerType?
    let hasReliableVelocity: Bool
}

/// Stateless domain engine projecting component wear due dates over a 180-day active-usage window.
enum ProjectionEngine: Sendable {
    private static let secondsPerDay: TimeInterval = 86_400.0

    /// Merges overlapping or adjacent seasonal storage intervals into sorted, disjoint intervals
    /// clamped to `referenceDate`. Open intervals (`endDate == nil`) extend to `referenceDate`, and
    /// invalid intervals where `end <= start` are discarded.
    static func mergedStorageIntervals(
        _ intervals: [SeasonalStorageInterval],
        referenceDate: Date
    ) -> [DateInterval] {
        let normalized = intervals.compactMap { interval -> DateInterval? in
            let rawEnd = interval.endDate ?? referenceDate
            let clampedEnd = min(rawEnd, referenceDate)
            guard clampedEnd > interval.startDate else {
                return nil
            }
            return DateInterval(start: interval.startDate, end: clampedEnd)
        }
        .sorted { $0.start < $1.start }

        var merged: [DateInterval] = []
        merged.reserveCapacity(normalized.count)

        for interval in normalized {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(
                    start: last.start,
                    end: max(last.end, interval.end)
                )
            } else {
                merged.append(interval)
            }
        }

        return merged
    }

    /// Computes daily usage velocity over the trailing `windowDays` window (excluding merged seasonal
    /// storage intervals) and estimates the earliest upcoming maintenance due date.
    static func project(
        _ input: ProjectionInput,
        calendar: Calendar = .current
    ) -> ProjectionResult {
        let windowStart = calendar.date(
            byAdding: .day,
            value: -max(0, input.windowDays),
            to: input.referenceDate
        ) ?? input.referenceDate

        let windowSamples = input.samples
            .filter { $0.recordedAt >= windowStart && $0.recordedAt <= input.referenceDate }
            .sorted {
                if $0.recordedAt != $1.recordedAt {
                    return $0.recordedAt < $1.recordedAt
                }
                return $0.value < $1.value
            }

        let sampleCountInWindow = windowSamples.count
        var activeDaysInWindow = 0.0
        var dailyVelocity: Double?
        var hasReliableVelocity = false

        if sampleCountInWindow >= input.minimumSampleCount,
           let first = windowSamples.first,
           let last = windowSamples.last {
            let totalSpanDays = max(0, last.recordedAt.timeIntervalSince(first.recordedAt) / secondsPerDay)
            let storageRanges = mergedStorageIntervals(
                input.storageIntervals,
                referenceDate: input.referenceDate
            )
            let storageOverlapSeconds = storageRanges.reduce(0.0) { partial, interval in
                let overlapStart = max(first.recordedAt, interval.start)
                let overlapEnd = min(last.recordedAt, interval.end)
                return partial + max(0, overlapEnd.timeIntervalSince(overlapStart))
            }
            let storageOverlapDays = storageOverlapSeconds / secondsPerDay
            activeDaysInWindow = max(0, totalSpanDays - storageOverlapDays)

            let deltaValue = last.value - first.value
            if activeDaysInWindow >= input.minimumActiveDays && deltaValue > 0 {
                dailyVelocity = deltaValue / activeDaysInWindow
                hasReliableVelocity = true
            }
        }

        let usageEstimatedDueDate: Date?
        if !input.isComponentPaused,
           !input.isVehicleInSeasonalStorage,
           let velocity = dailyVelocity,
           velocity > 0,
           let remaining = input.remainingUsage {
            if remaining <= 0 {
                usageEstimatedDueDate = input.referenceDate
            } else {
                let secondsUntilDue = (remaining / velocity) * secondsPerDay
                usageEstimatedDueDate = secondsUntilDue.isFinite
                    ? input.referenceDate.addingTimeInterval(secondsUntilDue)
                    : nil
            }
        } else {
            usageEstimatedDueDate = nil
        }

        let earliestDueDate: Date?
        let dominantEstimatedTrigger: WearTriggerType?
        if input.isComponentPaused {
            earliestDueDate = nil
            dominantEstimatedTrigger = nil
        } else {
            switch (usageEstimatedDueDate, input.timeDueDate) {
            case let (usageDate?, timeDate?):
                if usageDate <= timeDate {
                    earliestDueDate = usageDate
                    dominantEstimatedTrigger = .usage
                } else {
                    earliestDueDate = timeDate
                    dominantEstimatedTrigger = .time
                }
            case let (usageDate?, nil):
                earliestDueDate = usageDate
                dominantEstimatedTrigger = .usage
            case let (nil, timeDate?):
                earliestDueDate = timeDate
                dominantEstimatedTrigger = .time
            case (nil, nil):
                earliestDueDate = nil
                dominantEstimatedTrigger = nil
            }
        }

        return ProjectionResult(
            dailyVelocity: dailyVelocity,
            activeDaysInWindow: activeDaysInWindow,
            sampleCountInWindow: sampleCountInWindow,
            usageEstimatedDueDate: usageEstimatedDueDate,
            timeDueDate: input.timeDueDate,
            earliestDueDate: earliestDueDate,
            dominantEstimatedTrigger: dominantEstimatedTrigger,
            hasReliableVelocity: hasReliableVelocity
        )
    }

    /// Convenience `@Model` adapter projecting due dates from a `Vehicle` and `MaintenanceComponent`.
    static func project(
        vehicle: Vehicle,
        component: MaintenanceComponent,
        evaluation: WearEvaluation? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ProjectionResult {
        let resolvedEvaluation = evaluation ?? WearEngine.evaluate(
            component: component,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit,
            referenceDate: referenceDate,
            calendar: calendar
        )

        let samples = vehicle.odometerLogs.map {
            OdometerSample(value: $0.value, recordedAt: $0.recordedAt)
        }

        var storageIntervals = vehicle.seasonalStorageIntervals
        if vehicle.isInSeasonalStorage,
           let startedAt = vehicle.seasonalStorageStartedAt {
            let hasMatchingOpenInterval = storageIntervals.contains {
                $0.endDate == nil && $0.startDate == startedAt
            }
            if !hasMatchingOpenInterval {
                storageIntervals.append(SeasonalStorageInterval(startDate: startedAt, endDate: nil))
            }
        }

        let input = ProjectionInput(
            samples: samples,
            storageIntervals: storageIntervals,
            remainingUsage: resolvedEvaluation.remainingUsage,
            timeDueDate: resolvedEvaluation.timeDueDate,
            isComponentPaused: component.isPaused,
            isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
            referenceDate: referenceDate
        )
        return project(input, calendar: calendar)
    }
}
