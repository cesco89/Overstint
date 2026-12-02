import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("ProjectionEngine")
struct ProjectionEngineTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day
        )
        return try #require(utcCalendar.date(from: components))
    }

    @MainActor
    private static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            Vehicle.self,
            OdometerLog.self,
            MaintenanceComponent.self,
            DocumentDeadline.self,
            ServiceLog.self,
            TrackDay.self,
            TrackSession.self,
            VehicleSetup.self,
            TrackChecklist.self,
            ChecklistItem.self,
            MediaAttachment.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @Test("Steady 30-day velocity computes +100 km/day and projects 30 days until due date")
    func steadyVelocityProjection() throws {
        let day0 = try Self.makeDate(year: 2026, month: 3, day: 1)
        let day30 = try Self.makeDate(year: 2026, month: 3, day: 31)
        let expectedDue = try Self.makeDate(year: 2026, month: 4, day: 30)

        let result = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 13_000, recordedAt: day30)
                ],
                remainingUsage: 3_000,
                referenceDate: day30
            ),
            calendar: Self.utcCalendar
        )

        #expect(result.sampleCountInWindow == 2)
        #expect(result.activeDaysInWindow == 30)
        #expect(result.hasReliableVelocity)
        #expect(result.dailyVelocity == 100.0)
        #expect(result.usageEstimatedDueDate == expectedDue)
        #expect(result.earliestDueDate == expectedDue)
        #expect(result.dominantEstimatedTrigger == .usage)
    }

    @Test("Insufficient sample count (0 or 1 log) suppresses velocity while propagating timeDueDate")
    func insufficientSampleCount() throws {
        let logDate = try Self.makeDate(year: 2026, month: 3, day: 1)
        let refDate = try Self.makeDate(year: 2026, month: 3, day: 31)
        let timeDue = try Self.makeDate(year: 2026, month: 9, day: 1)

        let zeroSamples = ProjectionEngine.project(
            ProjectionInput(
                samples: [],
                remainingUsage: 2_500,
                timeDueDate: timeDue,
                referenceDate: refDate
            ),
            calendar: Self.utcCalendar
        )
        #expect(zeroSamples.sampleCountInWindow == 0)
        #expect(!zeroSamples.hasReliableVelocity)
        #expect(zeroSamples.dailyVelocity == nil)
        #expect(zeroSamples.usageEstimatedDueDate == nil)
        #expect(zeroSamples.timeDueDate == timeDue)
        #expect(zeroSamples.earliestDueDate == timeDue)
        #expect(zeroSamples.dominantEstimatedTrigger == .time)

        let oneSample = ProjectionEngine.project(
            ProjectionInput(
                samples: [OdometerSample(value: 10_000, recordedAt: logDate)],
                remainingUsage: 2_500,
                timeDueDate: timeDue,
                referenceDate: refDate
            ),
            calendar: Self.utcCalendar
        )
        #expect(oneSample.sampleCountInWindow == 1)
        #expect(!oneSample.hasReliableVelocity)
        #expect(oneSample.dailyVelocity == nil)
        #expect(oneSample.usageEstimatedDueDate == nil)
        #expect(oneSample.earliestDueDate == timeDue)
        #expect(oneSample.dominantEstimatedTrigger == .time)
    }

    @Test("Active day span below 7 days (both raw and post-storage) marks velocity unreliable")
    func insufficientActiveDaysSpan() throws {
        let day0 = try Self.makeDate(year: 2026, month: 4, day: 1)
        let day4 = try Self.makeDate(year: 2026, month: 4, day: 5)

        let rawShortSpan = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 1_000, recordedAt: day0),
                    OdometerSample(value: 1_400, recordedAt: day4)
                ],
                remainingUsage: 2_000,
                referenceDate: day4
            ),
            calendar: Self.utcCalendar
        )
        #expect(rawShortSpan.activeDaysInWindow == 4)
        #expect(!rawShortSpan.hasReliableVelocity)
        #expect(rawShortSpan.dailyVelocity == nil)
        #expect(rawShortSpan.usageEstimatedDueDate == nil)

        let day20 = try Self.makeDate(year: 2026, month: 4, day: 21)
        let storageStart = try Self.makeDate(year: 2026, month: 4, day: 3)
        let storageEnd = try Self.makeDate(year: 2026, month: 4, day: 18)

        let hiddenShortSpan = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 1_000, recordedAt: day0),
                    OdometerSample(value: 2_000, recordedAt: day20)
                ],
                storageIntervals: [
                    SeasonalStorageInterval(startDate: storageStart, endDate: storageEnd)
                ],
                remainingUsage: 2_000,
                referenceDate: day20
            ),
            calendar: Self.utcCalendar
        )
        #expect(hiddenShortSpan.activeDaysInWindow == 5)
        #expect(!hiddenShortSpan.hasReliableVelocity)
        #expect(hiddenShortSpan.dailyVelocity == nil)
        #expect(hiddenShortSpan.usageEstimatedDueDate == nil)
    }

    @Test("Seasonal storage exclusion halves active days and doubles computed daily velocity")
    func seasonalStorageDoublesVelocity() throws {
        let day0 = try Self.makeDate(year: 2026, month: 1, day: 1)
        let day60 = try Self.makeDate(year: 2026, month: 3, day: 2)
        let storageStart = try Self.makeDate(year: 2026, month: 1, day: 15)
        let storageEnd = try Self.makeDate(year: 2026, month: 2, day: 14)

        let unstored = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 13_000, recordedAt: day60)
                ],
                remainingUsage: 1_500,
                referenceDate: day60
            ),
            calendar: Self.utcCalendar
        )
        let unstoredVelocity = try #require(unstored.dailyVelocity)
        #expect(unstored.activeDaysInWindow == 60)
        #expect(unstoredVelocity == 50.0)
        #expect(unstored.usageEstimatedDueDate == (try Self.makeDate(year: 2026, month: 4, day: 1)))

        let withWinterStorage = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 13_000, recordedAt: day60)
                ],
                storageIntervals: [
                    SeasonalStorageInterval(startDate: storageStart, endDate: storageEnd)
                ],
                remainingUsage: 1_500,
                referenceDate: day60
            ),
            calendar: Self.utcCalendar
        )
        let storedVelocity = try #require(withWinterStorage.dailyVelocity)
        #expect(withWinterStorage.activeDaysInWindow == 30)
        #expect(storedVelocity == unstoredVelocity * 2.0)
        #expect(withWinterStorage.usageEstimatedDueDate == (try Self.makeDate(year: 2026, month: 3, day: 17)))
    }

    @Test("Overlapping storage intervals merge without double-counting and open intervals clip at referenceDate")
    func overlappingAndOpenStorageIntervals() throws {
        let day0 = try Self.makeDate(year: 2026, month: 1, day: 1)
        let day50 = try Self.makeDate(year: 2026, month: 2, day: 20)

        let interval1Start = try Self.makeDate(year: 2026, month: 1, day: 10)
        let interval1End = try Self.makeDate(year: 2026, month: 1, day: 25)
        let interval2Start = try Self.makeDate(year: 2026, month: 1, day: 20)
        let interval2End = try Self.makeDate(year: 2026, month: 2, day: 4)
        let invalidStart = try Self.makeDate(year: 2026, month: 2, day: 10)
        let invalidEnd = try Self.makeDate(year: 2026, month: 2, day: 8)

        let merged = ProjectionEngine.mergedStorageIntervals(
            [
                SeasonalStorageInterval(startDate: interval2Start, endDate: interval2End),
                SeasonalStorageInterval(startDate: interval1Start, endDate: interval1End),
                SeasonalStorageInterval(startDate: invalidStart, endDate: invalidEnd)
            ],
            referenceDate: day50
        )
        #expect(merged.count == 1)
        #expect(merged.first?.start == interval1Start)
        #expect(merged.first?.end == interval2End)

        let overlapResult = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 12_000, recordedAt: day50)
                ],
                storageIntervals: [
                    SeasonalStorageInterval(startDate: interval1Start, endDate: interval1End),
                    SeasonalStorageInterval(startDate: interval2Start, endDate: interval2End),
                    SeasonalStorageInterval(startDate: invalidStart, endDate: invalidEnd)
                ],
                remainingUsage: 800,
                referenceDate: day50
            ),
            calendar: Self.utcCalendar
        )
        #expect(overlapResult.activeDaysInWindow == 25)
        #expect(overlapResult.dailyVelocity == 80.0)

        let openStart = try Self.makeDate(year: 2026, month: 1, day: 21)
        let openRef = try Self.makeDate(year: 2026, month: 2, day: 10)
        let timeDue = try Self.makeDate(year: 2026, month: 6, day: 1)

        let mergedOpen = ProjectionEngine.mergedStorageIntervals(
            [SeasonalStorageInterval(startDate: openStart, endDate: nil)],
            referenceDate: openRef
        )
        #expect(mergedOpen.count == 1)
        #expect(mergedOpen.first?.start == openStart)
        #expect(mergedOpen.first?.end == openRef)

        let currentlyStored = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 12_000, recordedAt: openRef)
                ],
                storageIntervals: [
                    SeasonalStorageInterval(startDate: openStart, endDate: nil)
                ],
                remainingUsage: 1_000,
                timeDueDate: timeDue,
                isVehicleInSeasonalStorage: true,
                referenceDate: openRef
            ),
            calendar: Self.utcCalendar
        )
        #expect(currentlyStored.activeDaysInWindow == 20)
        #expect(currentlyStored.dailyVelocity == 100.0)
        #expect(currentlyStored.hasReliableVelocity)
        #expect(currentlyStored.usageEstimatedDueDate == nil)
        #expect(currentlyStored.earliestDueDate == timeDue)
        #expect(currentlyStored.dominantEstimatedTrigger == .time)
    }

    @Test("Zero and negative counter progressions yield nil usageEstimatedDueDate")
    func zeroAndNegativeUsageProgression() throws {
        let day0 = try Self.makeDate(year: 2026, month: 5, day: 1)
        let day30 = try Self.makeDate(year: 2026, month: 5, day: 31)

        let flatResult = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 10_000, recordedAt: day30)
                ],
                remainingUsage: 1_000,
                referenceDate: day30
            ),
            calendar: Self.utcCalendar
        )
        #expect(!flatResult.hasReliableVelocity)
        #expect(flatResult.dailyVelocity == nil)
        #expect(flatResult.usageEstimatedDueDate == nil)

        let negativeResult = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 9_500, recordedAt: day30)
                ],
                remainingUsage: 1_000,
                referenceDate: day30
            ),
            calendar: Self.utcCalendar
        )
        #expect(!negativeResult.hasReliableVelocity)
        #expect(negativeResult.dailyVelocity == nil)
        #expect(negativeResult.usageEstimatedDueDate == nil)
    }

    @Test("Logs older than 180 days are excluded from the moving projection window")
    func excludesLogsOlderThan180Days() throws {
        let staleDate = try Self.makeDate(year: 2025, month: 12, day: 15)
        let recentStart = try Self.makeDate(year: 2026, month: 5, day: 2)
        let recentEnd = try Self.makeDate(year: 2026, month: 6, day: 1)
        let refDate = try Self.makeDate(year: 2026, month: 7, day: 1)

        let filtered = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 1_000, recordedAt: staleDate),
                    OdometerSample(value: 10_000, recordedAt: recentStart),
                    OdometerSample(value: 13_000, recordedAt: recentEnd)
                ],
                remainingUsage: 2_000,
                referenceDate: refDate
            ),
            calendar: Self.utcCalendar
        )
        #expect(filtered.sampleCountInWindow == 2)
        #expect(filtered.activeDaysInWindow == 30)
        #expect(filtered.dailyVelocity == 100.0)
        #expect(filtered.hasReliableVelocity)

        let stalePlusSingleRecent = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 1_000, recordedAt: staleDate),
                    OdometerSample(value: 13_000, recordedAt: recentEnd)
                ],
                remainingUsage: 2_000,
                referenceDate: refDate
            ),
            calendar: Self.utcCalendar
        )
        #expect(stalePlusSingleRecent.sampleCountInWindow == 1)
        #expect(!stalePlusSingleRecent.hasReliableVelocity)
        #expect(stalePlusSingleRecent.usageEstimatedDueDate == nil)
    }

    @Test("earliestDueDate picks whichever arrives sooner between usage and time, and returns nil when paused")
    func earliestDueDateSelectionAndPausedSuppression() throws {
        let day0 = try Self.makeDate(year: 2026, month: 3, day: 1)
        let day30 = try Self.makeDate(year: 2026, month: 3, day: 31)
        let usageSoonerTimeDue = try Self.makeDate(year: 2026, month: 5, day: 30)
        let expectedUsage20Days = try Self.makeDate(year: 2026, month: 4, day: 20)

        let usageWins = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 13_000, recordedAt: day30)
                ],
                remainingUsage: 2_000,
                timeDueDate: usageSoonerTimeDue,
                referenceDate: day30
            ),
            calendar: Self.utcCalendar
        )
        #expect(usageWins.usageEstimatedDueDate == expectedUsage20Days)
        #expect(usageWins.earliestDueDate == expectedUsage20Days)
        #expect(usageWins.dominantEstimatedTrigger == .usage)

        let timeSoonerDue = try Self.makeDate(year: 2026, month: 4, day: 15)
        let timeWins = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 13_000, recordedAt: day30)
                ],
                remainingUsage: 9_000,
                timeDueDate: timeSoonerDue,
                referenceDate: day30
            ),
            calendar: Self.utcCalendar
        )
        #expect(timeWins.usageEstimatedDueDate == (try Self.makeDate(year: 2026, month: 6, day: 29)))
        #expect(timeWins.earliestDueDate == timeSoonerDue)
        #expect(timeWins.dominantEstimatedTrigger == .time)

        let pausedResult = ProjectionEngine.project(
            ProjectionInput(
                samples: [
                    OdometerSample(value: 10_000, recordedAt: day0),
                    OdometerSample(value: 13_000, recordedAt: day30)
                ],
                remainingUsage: 2_000,
                timeDueDate: timeSoonerDue,
                isComponentPaused: true,
                referenceDate: day30
            ),
            calendar: Self.utcCalendar
        )
        #expect(pausedResult.usageEstimatedDueDate == nil)
        #expect(pausedResult.earliestDueDate == nil)
        #expect(pausedResult.dominantEstimatedTrigger == nil)
    }

    @MainActor
    @Test("SwiftData adapter projects vehicle logs, closed storage history, and active seasonal storage state")
    func swiftDataProjectionAdapter() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let logStart = try Self.makeDate(year: 2026, month: 1, day: 1)
        let logEnd = try Self.makeDate(year: 2026, month: 3, day: 2)
        let storageStart = try Self.makeDate(year: 2026, month: 1, day: 15)
        let storageEnd = try Self.makeDate(year: 2026, month: 2, day: 14)

        let vehicle = Vehicle(
            name: "Alfa Romeo Giulia",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 13_000,
            seasonalStorageIntervals: [
                SeasonalStorageInterval(startDate: storageStart, endDate: storageEnd)
            ]
        )
        context.insert(vehicle)

        let log1 = OdometerLog(vehicle: vehicle, value: 10_000, recordedAt: logStart, source: .manual)
        let log2 = OdometerLog(vehicle: vehicle, value: 13_000, recordedAt: logEnd, source: .manual)
        context.insert(log1)
        context.insert(log2)

        let oilService = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil Service",
            category: .serviceTagliando,
            triggerMode: .bothFirstWins,
            usageInterval: 5_000,
            timeIntervalMonths: 12,
            lastResetCounter: 10_000,
            lastResetDate: logStart
        )
        context.insert(oilService)
        try context.save()

        #expect(vehicle.odometerLogs.count == 2)

        let activeProjection = ProjectionEngine.project(
            vehicle: vehicle,
            component: oilService,
            referenceDate: logEnd,
            calendar: Self.utcCalendar
        )
        #expect(activeProjection.activeDaysInWindow == 30)
        #expect(activeProjection.dailyVelocity == 100.0)
        // Remaining 2,000 km at 100 km/day -> 20 days from Mar 2 = Mar 22 (earlier than Jan 1, 2027 time due)
        #expect(activeProjection.usageEstimatedDueDate == (try Self.makeDate(year: 2026, month: 3, day: 22)))
        #expect(activeProjection.timeDueDate == (try Self.makeDate(year: 2027, month: 1, day: 1)))
        #expect(activeProjection.earliestDueDate == (try Self.makeDate(year: 2026, month: 3, day: 22)))
        #expect(activeProjection.dominantEstimatedTrigger == .usage)

        // Put vehicle into active seasonal storage without an explicit closed endDate yet.
        vehicle.isInSeasonalStorage = true
        vehicle.seasonalStorageStartedAt = logEnd
        let storedRef = try Self.makeDate(year: 2026, month: 3, day: 10)
        try context.save()

        let storedProjection = ProjectionEngine.project(
            vehicle: vehicle,
            component: oilService,
            referenceDate: storedRef,
            calendar: Self.utcCalendar
        )
        #expect(storedProjection.usageEstimatedDueDate == nil)
        #expect(storedProjection.earliestDueDate == (try Self.makeDate(year: 2027, month: 1, day: 1)))
        #expect(storedProjection.dominantEstimatedTrigger == .time)
    }
}
