import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("VehiclePurchaseDateRule")
struct VehiclePurchaseDateRuleTests {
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

    @Test("Shown only for track-only vehicles")
    func shownOnlyForTrackOnly() {
        #expect(VehiclePurchaseDateRule.isShown(for: .trackOnly))
        #expect(!VehiclePurchaseDateRule.isShown(for: .roadOnly))
        #expect(!VehiclePurchaseDateRule.isShown(for: .mixedRoadAndTrack))
    }

    @Test("Future dates are clamped, past dates and nil kept")
    func sanitizingClampsFutureDates() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let future = try Self.makeDate(year: 2027, month: 2, day: 1)
        let past = try Self.makeDate(year: 2025, month: 9, day: 6)

        #expect(VehiclePurchaseDateRule.sanitized(future, referenceDate: today, calendar: Self.utcCalendar) == today)
        #expect(VehiclePurchaseDateRule.sanitized(past, referenceDate: today, calendar: Self.utcCalendar) == past)
        #expect(VehiclePurchaseDateRule.sanitized(nil, referenceDate: today, calendar: Self.utcCalendar) == nil)
    }

    @Test("Setting the purchase date does not recalculate existing components")
    @MainActor
    func settingDoesNotRecalculateComponents() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let purchase = try Self.makeDate(year: 2025, month: 9, day: 6)
        let lastReset = try Self.makeDate(year: 2026, month: 11, day: 1)

        let vehicle = Vehicle(
            name: "Track Test Bike",
            type: .motorcycle,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            currentCounter: 120
        )
        context.insert(vehicle)
        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: "Coolant",
            category: .custom,
            triggerMode: .timeOnly,
            timeIntervalMonths: 12,
            lastResetCounter: 120,
            lastResetDate: lastReset,
            currentHeatCycles: 3
        )
        context.insert(component)
        vehicle.components = [component]

        VehiclePurchaseDateRule.set(purchase, on: vehicle, referenceDate: today, calendar: Self.utcCalendar)

        #expect(vehicle.purchaseDate == purchase)
        #expect(component.lastResetDate == lastReset)
        #expect(component.lastResetCounter == 120)
        #expect(component.currentHeatCycles == 3)

        let ageStart = ComponentWearBaseline.ageStart(
            trackUsageMode: .trackOnly,
            registrationDate: vehicle.registrationDate,
            purchaseDate: vehicle.purchaseDate
        )
        #expect(ageStart == purchase)

        let newState = ComponentWearBaseline.initialState(
            isNew: false,
            typedUsed: nil,
            typedLastServiceDate: nil,
            vehicleCounter: 120,
            usageInterval: nil,
            timeIntervalMonths: 12,
            triggerMode: .timeOnly,
            ageStart: ageStart,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(newState.lastResetDate == (try Self.makeDate(year: 2026, month: 9, day: 6)))

        VehiclePurchaseDateRule.set(nil, on: vehicle, referenceDate: today, calendar: Self.utcCalendar)

        #expect(vehicle.purchaseDate == nil)
        #expect(component.lastResetDate == lastReset)
        #expect(component.lastResetCounter == 120)
        #expect(component.currentHeatCycles == 3)
    }

    @Test("Road vehicles ignore the purchase date")
    @MainActor
    func roadVehiclesIgnorePurchaseDate() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let purchase = try Self.makeDate(year: 2025, month: 9, day: 6)
        let registration = try Self.makeDate(year: 2019, month: 3, day: 15)

        let vehicle = Vehicle(
            name: "Road Test Car",
            type: .car,
            trackUsageMode: .roadOnly,
            registrationDate: registration,
            usageUnit: .kilometers,
            currentCounter: 40_000
        )
        context.insert(vehicle)

        VehiclePurchaseDateRule.set(purchase, on: vehicle, referenceDate: today, calendar: Self.utcCalendar)
        #expect(vehicle.purchaseDate == purchase)
        #expect(
            ComponentWearBaseline.ageStart(
                trackUsageMode: .roadOnly,
                registrationDate: vehicle.registrationDate,
                purchaseDate: vehicle.purchaseDate
            ) == registration
        )

        vehicle.registrationDate = nil
        #expect(
            ComponentWearBaseline.ageStart(
                trackUsageMode: .roadOnly,
                registrationDate: vehicle.registrationDate,
                purchaseDate: vehicle.purchaseDate
            ) == nil
        )
    }
}
