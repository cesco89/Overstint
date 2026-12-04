import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("AnalyticsEngine")
struct AnalyticsEngineTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int, hour: Int = 0) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day,
            hour: hour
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

    @Test("Period filtering (3M, 6M, 1Y, All) excludes out-of-window entries and resolves recurring bureaucracy anchors")
    func periodFilteringAndBureaucracyAnchors() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)

        let recentOrdinaryDate = try Self.makeDate(year: 2026, month: 5, day: 10)
        let fiveMonthsAgoRepairDate = try Self.makeDate(year: 2026, month: 1, day: 20)
        let tenMonthsAgoOrdinaryDate = try Self.makeDate(year: 2025, month: 8, day: 15)
        let twoYearsAgoOrdinaryDate = try Self.makeDate(year: 2024, month: 4, day: 1)

        // Annual insurance expires Dec 2026 -> anchor = Dec 2025 (inside 1Y and 6M? 6M from 2026-06-15 is 2025-12-15, so Dec 20 is in 6M!)
        let insuranceExpiry = try Self.makeDate(year: 2026, month: 12, day: 20)
        // Past inspection settled in Apr 2026 -> anchor = Apr 2026 (inside 3M)
        let inspectionExpiry = try Self.makeDate(year: 2026, month: 4, day: 30)
        // Track day 4 months ago (inside 6M, outside 3M)
        let trackDate = try Self.makeDate(year: 2026, month: 2, day: 18)

        let vehicle = AnalyticsVehicleInput(
            name: "Aprilia RS 660",
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 12_000,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: recentOrdinaryDate,
                    counterAtService: 11_500,
                    performedBy: .workshop,
                    partsCost: 120,
                    laborCost: 80
                ),
                AnalyticsServiceLogInput(
                    category: .unexpectedRepair,
                    date: fiveMonthsAgoRepairDate,
                    counterAtService: 10_200,
                    performedBy: .workshop,
                    partsCost: 200,
                    laborCost: 100
                ),
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: tenMonthsAgoOrdinaryDate,
                    counterAtService: 8_500,
                    performedBy: .workshop,
                    partsCost: 150,
                    laborCost: 50
                ),
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: twoYearsAgoOrdinaryDate,
                    counterAtService: 5_000,
                    performedBy: .workshop,
                    partsCost: 90,
                    laborCost: 60
                )
            ],
            deadlines: [
                AnalyticsDeadlineInput(
                    kind: .assicurazione,
                    expiryDate: insuranceExpiry,
                    recurrenceMonths: 12,
                    estimatedCost: 500
                ),
                AnalyticsDeadlineInput(
                    kind: .revisione,
                    expiryDate: inspectionExpiry,
                    recurrenceMonths: 24,
                    estimatedCost: 79
                )
            ],
            trackDays: [
                AnalyticsTrackDayInput(
                    date: trackDate,
                    trackUsageAmount: 120,
                    registrationCost: 220,
                    logisticsCost: 80
                )
            ]
        )

        let threeMonths = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .threeMonths,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(threeMonths.kpis.ordinarySpend == 200)
        #expect(threeMonths.kpis.unexpectedRepairSpend == 0)
        #expect(threeMonths.kpis.bureaucracySpend == 79)
        #expect(threeMonths.kpis.trackSeasonSpend == 0)
        #expect(threeMonths.kpis.totalSpend == 279)
        #expect(threeMonths.kpis.serviceLogCount == 1)
        #expect(threeMonths.kpis.trackDayCount == 0)

        let sixMonths = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .sixMonths,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(sixMonths.kpis.ordinarySpend == 200)
        #expect(sixMonths.kpis.unexpectedRepairSpend == 300)
        #expect(sixMonths.kpis.bureaucracySpend == 579)
        #expect(sixMonths.kpis.trackSeasonSpend == 300)
        #expect(sixMonths.kpis.totalSpend == 1_379)
        #expect(sixMonths.kpis.serviceLogCount == 2)
        #expect(sixMonths.kpis.unexpectedRepairCount == 1)
        #expect(sixMonths.kpis.trackDayCount == 1)

        let oneYear = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .oneYear,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(oneYear.kpis.ordinarySpend == 400)
        #expect(oneYear.kpis.unexpectedRepairSpend == 300)
        #expect(oneYear.kpis.bureaucracySpend == 579)
        #expect(oneYear.kpis.trackSeasonSpend == 300)
        #expect(oneYear.kpis.totalSpend == 1_579)
        #expect(oneYear.kpis.serviceLogCount == 3)

        let allTime = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(allTime.kpis.ordinarySpend == 550)
        #expect(allTime.kpis.unexpectedRepairSpend == 300)
        #expect(allTime.kpis.bureaucracySpend == 579)
        #expect(allTime.kpis.trackSeasonSpend == 300)
        #expect(allTime.kpis.totalSpend == 1_729)
        #expect(allTime.kpis.serviceLogCount == 4)
    }

    @Test("Track-only road deadlines are excluded while custom/warranty deadlines remain eligible")
    func trackOnlyRoadDeadlineExclusion() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let expiry = try Self.makeDate(year: 2026, month: 5, day: 1)

        let trackBike = AnalyticsVehicleInput(
            name: "Track R6",
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            currentCounter: 42,
            deadlines: [
                AnalyticsDeadlineInput(kind: .revisione, expiryDate: expiry, estimatedCost: 80),
                AnalyticsDeadlineInput(kind: .assicurazione, expiryDate: expiry, estimatedCost: 450),
                AnalyticsDeadlineInput(kind: .bollo, expiryDate: expiry, estimatedCost: 120),
                AnalyticsDeadlineInput(kind: .custom, expiryDate: expiry, estimatedCost: 95)
            ]
        )

        let report = AnalyticsEngine.evaluate(
            vehicles: [trackBike],
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(report.kpis.bureaucracySpend == 95)
        #expect(report.kpis.totalSpend == 95)
        #expect(report.kpis.hasTrackData == true)
    }

    @Test("Vehicle filter, Track Season toggle, monthly series, and category slice percentages behave consistently")
    func vehicleFilterAndTrackSeasonToggle() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let marchDate = try Self.makeDate(year: 2026, month: 3, day: 10)
        let mayDate = try Self.makeDate(year: 2026, month: 5, day: 12)
        let mayTrackDate = try Self.makeDate(year: 2026, month: 5, day: 20)

        let carID = UUID()
        let motoID = UUID()

        let car = AnalyticsVehicleInput(
            id: carID,
            name: "Daily Golf",
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 62_000,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: marchDate,
                    counterAtService: 60_000,
                    performedBy: .workshop,
                    partsCost: 200,
                    laborCost: 100
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 60_000, recordedAt: marchDate),
                AnalyticsOdometerSample(value: 62_000, recordedAt: mayDate)
            ]
        )

        let moto = AnalyticsVehicleInput(
            id: motoID,
            name: "Panigale V2",
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 9_000,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: mayDate,
                    counterAtService: 8_000,
                    performedBy: .workshop,
                    partsCost: 150,
                    laborCost: 50
                )
            ],
            trackDays: [
                AnalyticsTrackDayInput(
                    date: mayTrackDate,
                    trackUsageAmount: 150,
                    registrationCost: 300,
                    logisticsCost: 100
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 8_000, recordedAt: marchDate),
                AnalyticsOdometerSample(value: 9_000, recordedAt: mayDate)
            ]
        )

        let allWithTrack = AnalyticsEngine.evaluate(
            vehicles: [car, moto],
            selectedVehicleID: nil,
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        // Total spend = 300 + 200 + 400 = 900; total delta = 2000 + 1000 = 3000 km -> 0.30/km
        #expect(allWithTrack.kpis.totalSpend == 900)
        #expect(allWithTrack.kpis.trackSeasonSpend == 400)
        #expect(allWithTrack.kpis.trackDayCount == 1)
        #expect(allWithTrack.kpis.hasTrackData == true)
        #expect(allWithTrack.kpis.costPerUnit == 0.3)
        #expect(allWithTrack.kpis.costPerUnitUnit == .kilometers)
        #expect(allWithTrack.monthlyTotals.count == 2)
        #expect(allWithTrack.monthlyTotals.first?.totalAmount == 300)
        #expect(allWithTrack.monthlyTotals.last?.totalAmount == 600)

        let pctSum = allWithTrack.categorySlices.reduce(0.0) { $0 + $1.percentage }
        #expect(abs(pctSum - 100.0) < 0.001)
        let sliceCategories = allWithTrack.categorySlices.map { $0.category }
        #expect(sliceCategories.contains(.trackSeason))

        let allWithoutTrack = AnalyticsEngine.evaluate(
            vehicles: [car, moto],
            selectedVehicleID: nil,
            period: .all,
            includeTrackSeason: false,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        // Total spend drops from 900 to 500; costPerUnit drops to 500 / 3000
        #expect(allWithoutTrack.kpis.totalSpend == 500)
        #expect(allWithoutTrack.kpis.trackSeasonSpend == 0)
        #expect(allWithoutTrack.kpis.trackDayCount == 0)
        #expect(allWithoutTrack.kpis.hasTrackData == true)
        let expectedNoTrackCPU = 500.0 / 3_000.0
        #expect(abs((allWithoutTrack.kpis.costPerUnit ?? 0) - expectedNoTrackCPU) < 0.0001)
        #expect(allWithoutTrack.monthlyTotals.last?.totalAmount == 200)
        let noTrackCategories = allWithoutTrack.categorySlices.map { $0.category }
        #expect(!noTrackCategories.contains(.trackSeason))

        let carOnly = AnalyticsEngine.evaluate(
            vehicles: [car, moto],
            selectedVehicleID: carID,
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(carOnly.kpis.totalSpend == 300)
        #expect(carOnly.kpis.hasTrackData == false)
        #expect(carOnly.kpis.costPerUnit == 0.15)
        #expect(carOnly.monthlyTotals.count == 1)
    }

    @Test("Real cost per unit handles mixed units, zero delta, and pre-window baselines")
    func costPerUnitEdgeCases() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let janDate = try Self.makeDate(year: 2026, month: 1, day: 10)
        let mayDate = try Self.makeDate(year: 2026, month: 5, day: 10)

        let kmVehicle = AnalyticsVehicleInput(
            name: "Street Car",
            usageUnit: .kilometers,
            currentCounter: 14_000,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: mayDate,
                    counterAtService: 14_000,
                    performedBy: .workshop,
                    partsCost: 100,
                    laborCost: 100
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 10_000, recordedAt: janDate),
                AnalyticsOdometerSample(value: 14_000, recordedAt: mayDate)
            ]
        )

        // Windowed 3M (Mar 15 .. Jun 15) picks up Jan 10 (10_000) as pre-window baseline -> 4_000 km delta
        let threeMonthReport = AnalyticsEngine.evaluate(
            vehicles: [kmVehicle],
            period: .threeMonths,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(threeMonthReport.kpis.costPerUnitUsageDelta == 4_000)
        #expect(threeMonthReport.kpis.costPerUnit == 200.0 / 4_000.0)
        #expect(threeMonthReport.kpis.costPerUnitUnit == .kilometers)

        // Mixed units (.kilometers + .hours) must disable costPerUnit (nil)
        let hourKart = AnalyticsVehicleInput(
            name: "Rotax Kart",
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            currentCounter: 25,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: mayDate,
                    counterAtService: 25,
                    performedBy: .diy,
                    partsCost: 80,
                    laborCost: 0
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 15, recordedAt: janDate),
                AnalyticsOdometerSample(value: 25, recordedAt: mayDate)
            ]
        )

        let mixedReport = AnalyticsEngine.evaluate(
            vehicles: [kmVehicle, hourKart],
            period: .all,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(mixedReport.kpis.totalSpend == 280)
        #expect(mixedReport.kpis.costPerUnit == nil)
        #expect(mixedReport.kpis.costPerUnitUnit == nil)

        // Zero usage delta returns nil costPerUnit without division-by-zero
        let staticVehicle = AnalyticsVehicleInput(
            name: "Static Showbike",
            usageUnit: .kilometers,
            currentCounter: 1_200,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: mayDate,
                    counterAtService: 1_200,
                    performedBy: .workshop,
                    partsCost: 50,
                    laborCost: 50
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 1_200, recordedAt: janDate),
                AnalyticsOdometerSample(value: 1_200, recordedAt: mayDate)
            ]
        )
        let zeroDeltaReport = AnalyticsEngine.evaluate(
            vehicles: [staticVehicle],
            period: .all,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(zeroDeltaReport.kpis.costPerUnitUsageDelta == 0)
        #expect(zeroDeltaReport.kpis.costPerUnit == nil)

        // Zero spend returns empty categorySlices and empty monthly series
        let emptyVehicle = AnalyticsVehicleInput(name: "Empty", usageUnit: .kilometers)
        let zeroSpendReport = AnalyticsEngine.evaluate(
            vehicles: [emptyVehicle],
            period: .all,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(zeroSpendReport.kpis.totalSpend == 0)
        #expect(zeroSpendReport.categorySlices.isEmpty)
        #expect(zeroSpendReport.monthlySeries.isEmpty)
        #expect(zeroSpendReport.monthlyTotals.isEmpty)
    }

    @Test("DIY workshop labor savings and warranty covered savings follow deterministic rules")
    func diyAndWarrantySavingsMath() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let logDate = try Self.makeDate(year: 2026, month: 5, day: 1)

        let vehicle = AnalyticsVehicleInput(
            name: "Miata ND",
            usageUnit: .kilometers,
            currentCounter: 30_000,
            serviceLogs: [
                // DIY with small parts (30) and labor == 0 -> minimum 40 savings
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: logDate,
                    performedBy: .diy,
                    partsCost: 30,
                    laborCost: 0
                ),
                // DIY unexpected repair with 200 parts and labor == 0 -> 100 savings (50%)
                AnalyticsServiceLogInput(
                    category: .unexpectedRepair,
                    date: logDate,
                    performedBy: .diy,
                    partsCost: 200,
                    laborCost: 0
                ),
                // DIY with non-zero labor -> 0 DIY savings
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: logDate,
                    performedBy: .diy,
                    partsCost: 100,
                    laborCost: 45
                ),
                // Warranty claim with 0 out-of-pocket and 650 covered estimate -> 650 warranty savings
                AnalyticsServiceLogInput(
                    category: .warranty,
                    date: logDate,
                    performedBy: .authorizedDealer,
                    partsCost: 0,
                    laborCost: 0,
                    totalCost: 0,
                    coveredValueEstimate: 650
                ),
                // Warranty claim with 50 deductible -> adds 50 to ordinary spend + 400 covered savings
                AnalyticsServiceLogInput(
                    category: .warranty,
                    date: logDate,
                    performedBy: .diy,
                    partsCost: 50,
                    laborCost: 0,
                    totalCost: 50,
                    coveredValueEstimate: 400
                )
            ]
        )

        let report = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .all,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(report.kpis.diyEstimatedSavings == 140)
        #expect(report.kpis.warrantyCoveredSavings == 1_050)
        #expect(report.kpis.totalEstimatedSavings == 1_190)
        #expect(report.kpis.warrantyClaimCount == 2)
        // Spend: 30 + 200 + 145 + 0 + 50 = 425 (ordinary = 30 + 145 + 50 = 225, unexpected = 200)
        #expect(report.kpis.ordinarySpend == 225)
        #expect(report.kpis.unexpectedRepairSpend == 200)
        #expect(report.kpis.totalSpend == 425)
    }

    @MainActor
    @Test("SwiftData ModelContainer evaluate(vehicles:) roundtrips costs, odometer delta, and overdue components")
    func swiftDataRoundtripEvaluation() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let janDate = try Self.makeDate(year: 2026, month: 1, day: 1)
        let aprDate = try Self.makeDate(year: 2026, month: 4, day: 10)
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)

        let vehicle = Vehicle(
            name: "Ducati Monster",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 16_000
        )
        context.insert(vehicle)

        let odo1 = OdometerLog(vehicle: vehicle, value: 12_000, recordedAt: janDate)
        let odo2 = OdometerLog(vehicle: vehicle, value: 16_000, recordedAt: aprDate)
        context.insert(odo1)
        context.insert(odo2)
        vehicle.odometerLogs = [odo1, odo2]

        let overduePads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 3_000,
            lastResetCounter: 12_000,
            lastResetDate: janDate,
            isActive: true
        )
        context.insert(overduePads)
        vehicle.components = [overduePads]

        let log = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Oil & Filter",
            date: aprDate,
            counterAtService: 16_000,
            performedBy: .diy,
            partsCost: 90,
            laborCost: 0
        )
        context.insert(log)
        vehicle.serviceLogs = [log]

        let deadline = DocumentDeadline(
            vehicle: vehicle,
            kind: .bollo,
            title: "Road Tax",
            expiryDate: aprDate,
            recurrenceMonths: 12,
            estimatedCost: 110
        )
        context.insert(deadline)
        vehicle.deadlines = [deadline]

        let trackDay = TrackDay(
            vehicle: vehicle,
            circuitName: "Misano",
            date: aprDate,
            trackUsageAmount: 180,
            registrationCost: 240,
            logisticsCost: 60
        )
        context.insert(trackDay)
        vehicle.trackDays = [trackDay]

        try context.save()

        let snapshotInput = AnalyticsVehicleInput(
            vehicle: vehicle,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let expectedOverdue = ["Front Brake Pads"]
        #expect(snapshotInput.overdueComponentNames == expectedOverdue)

        let report = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            selectedVehicleID: vehicle.id,
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        // Spend = 90 + 110 + 300 = 500; delta = 16_000 - 12_000 = 4_000 km -> 0.125/km
        #expect(report.kpis.totalSpend == 500)
        #expect(report.kpis.ordinarySpend == 90)
        #expect(report.kpis.bureaucracySpend == 110)
        #expect(report.kpis.trackSeasonSpend == 300)
        #expect(report.kpis.diyEstimatedSavings == 45)
        #expect(report.kpis.costPerUnit == 0.125)
        #expect(report.kpis.costPerUnitUnit == .kilometers)
        #expect(report.kpis.trackDayCount == 1)
    }

    @MainActor
    @Test("SwiftData Vehicle + TrackEngine.applyTrackDay feeds AnalyticsEngine Track Season KPIs and series")
    func swiftDataTrackDayIntegration() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let janDate = try Self.makeDate(year: 2026, month: 1, day: 10)
        let febDate = try Self.makeDate(year: 2026, month: 2, day: 14)
        let mayDate = try Self.makeDate(year: 2026, month: 5, day: 22)
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)

        let vehicle = Vehicle(
            name: "Aprilia RSV4 Factory",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 12_000
        )
        context.insert(vehicle)

        let rearTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Pirelli SC1 Rear",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 2_000,
            lastResetCounter: 12_000,
            lastResetDate: janDate,
            trackWearMultiplier: 4.0,
            maxHeatCycles: 12,
            isActive: true
        )
        context.insert(rearTire)
        vehicle.components = [rearTire]

        let initialOdometer = OdometerLog(
            vehicle: vehicle,
            value: 12_000,
            recordedAt: janDate,
            source: .manual,
            note: "Season baseline"
        )
        context.insert(initialOdometer)
        vehicle.odometerLogs = [initialOdometer]

        let serviceLog = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Pre-season Service",
            date: febDate,
            counterAtService: 12_000,
            performedBy: .workshop,
            partsCost: 120,
            laborCost: 80
        )
        context.insert(serviceLog)
        vehicle.serviceLogs = [serviceLog]

        let trackDay = TrackDay(
            vehicle: vehicle,
            circuitName: "Imola",
            date: mayDate,
            trackUsageAmount: 140,
            registrationCost: 260,
            logisticsCost: 90
        )
        context.insert(trackDay)
        vehicle.trackDays = [trackDay]

        TrackEngine.applyTrackDay(trackDay, to: vehicle)
        TrackEngine.applyHeatCycleIfNeeded(countedAsHeatCycle: true, to: vehicle.components)
        try context.save()

        #expect(trackDay.multiplierApplied == true)
        #expect(abs(vehicle.currentCounter - 12_140) < 1e-9)
        #expect(abs(rearTire.trackWearBonusUsage - 420) < 1e-9)
        #expect(rearTire.currentHeatCycles == 1)
        #expect(vehicle.odometerLogs.count == 2)
        #expect(vehicle.odometerLogs.contains { $0.source == .trackDay && abs($0.value - 12_140) < 1e-9 })

        let includedReport = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(includedReport.kpis.hasTrackData == true)
        #expect(includedReport.kpis.trackSeasonSpend == 350)
        #expect(includedReport.kpis.trackDayCount == 1)
        #expect(includedReport.kpis.ordinarySpend == 200)
        #expect(includedReport.kpis.totalSpend == 550)
        #expect(includedReport.kpis.costPerUnitUsageDelta == 140)
        #expect(includedReport.kpis.costPerUnitUnit == .kilometers)
        let expectedCostPerUnit = 550.0 / 140.0
        #expect(abs((includedReport.kpis.costPerUnit ?? 0) - expectedCostPerUnit) < 0.0001)

        let includedCategories = includedReport.categorySlices.map { $0.category }
        #expect(includedCategories.contains(.trackSeason))
        #expect(includedCategories.contains(.ordinary))

        let mayMonthStart = try Self.makeDate(year: 2026, month: 5, day: 1)
        let febMonthStart = try Self.makeDate(year: 2026, month: 2, day: 1)
        let trackPoint = includedReport.monthlySeries.first {
            $0.monthStart == mayMonthStart && $0.category == .trackSeason
        }
        let ordinaryPoint = includedReport.monthlySeries.first {
            $0.monthStart == febMonthStart && $0.category == .ordinary
        }
        #expect(trackPoint?.amount == 350)
        #expect(ordinaryPoint?.amount == 200)
        #expect(includedReport.monthlyTotals.count == 2)

        let excludedReport = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            period: .all,
            includeTrackSeason: false,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(excludedReport.kpis.hasTrackData == true)
        #expect(excludedReport.kpis.trackSeasonSpend == 0)
        #expect(excludedReport.kpis.trackDayCount == 0)
        #expect(excludedReport.kpis.totalSpend == 200)
        #expect(excludedReport.kpis.costPerUnitUsageDelta == 140)
        let excludedCategories = excludedReport.categorySlices.map { $0.category }
        #expect(!excludedCategories.contains(.trackSeason))
        #expect(!excludedReport.monthlySeries.contains { $0.category == .trackSeason })
    }

    @Test("Insurance and Road Tax costs count toward bureaucracy and total spend across periods")
    func insuranceAndRoadTaxCostsAppearAcrossPeriods() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 12, day: 5)
        let futureInsurance = try Self.makeDate(year: 2028, month: 2, day: 14)
        let futureRoadTax = try Self.makeDate(year: 2027, month: 11, day: 30)

        let vehicle = AnalyticsVehicleInput(
            name: "Super Duke",
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 10_000,
            deadlines: [
                AnalyticsDeadlineInput(
                    kind: .assicurazione,
                    expiryDate: futureInsurance,
                    recurrenceMonths: nil,
                    estimatedCost: 650
                ),
                AnalyticsDeadlineInput(
                    kind: .bollo,
                    expiryDate: futureRoadTax,
                    recurrenceMonths: 12,
                    estimatedCost: 140
                )
            ]
        )

        for period in [AnalyticsPeriod.threeMonths, .sixMonths, .oneYear, .all] {
            let report = AnalyticsEngine.evaluate(
                vehicles: [vehicle],
                period: period,
                referenceDate: referenceDate,
                calendar: Self.utcCalendar
            )
            #expect(report.kpis.bureaucracySpend == 790)
            #expect(report.kpis.totalSpend == 790)
        }
    }
}
