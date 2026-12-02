import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("PresetFactory")
struct PresetFactoryTests {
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

    @Test("Car road-only presets pause winter tires and omit track baseline and checklists")
    func carRoadOnlyIncludesPausedWinterTiresAndOmitsTrackArtifacts() throws {
        let bundle = PresetFactory.makePresets(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            language: .en
        )

        #expect(bundle.roadBaselineSetup == nil)
        #expect(bundle.checklists.isEmpty)

        let summerTires = try #require(bundle.components.first { $0.category == .tireSetSummer })
        let winterTires = try #require(bundle.components.first { $0.category == .tireSetWinter })
        #expect(!summerTires.isPaused)
        #expect(winterTires.isPaused)

        for component in bundle.components {
            #expect(component.trackWearMultiplier == 1.0)
        }
    }

    @Test("Motorcycle mixed presets include multipliers, road baseline setup, and Nm checklists")
    func motorcycleMixedIncludesMultipliersBaselineAndChecklists() throws {
        let bundle = PresetFactory.makePresets(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            language: .en
        )

        let oil = try #require(bundle.components.first { $0.category == .serviceTagliando })
        let frontPads = try #require(bundle.components.first { $0.category == .brakePadsFront })
        let frontTire = try #require(bundle.components.first { $0.category == .tiresFront })
        let rearTire = try #require(bundle.components.first { $0.category == .tiresRear })

        #expect(oil.trackWearMultiplier > 1.0)
        #expect(frontPads.trackWearMultiplier > 1.0)
        #expect(frontTire.trackWearMultiplier > 1.0)
        #expect(rearTire.trackWearMultiplier > 1.0)
        #expect((frontTire.maxHeatCycles ?? 0) > 0)
        #expect((rearTire.maxHeatCycles ?? 0) > 0)

        let baseline = try #require(bundle.roadBaselineSetup)
        #expect(baseline.isRoadBaseline)
        #expect(!baseline.localizedName.isEmpty)

        let preTrack = try #require(bundle.checklists.first { $0.phase == .preTrack })
        let postTrack = try #require(bundle.checklists.first { $0.phase == .postTrack })
        let preTorques = preTrack.items.compactMap(\.torqueSpecNm)
        let postTorques = postTrack.items.compactMap(\.torqueSpecNm)
        #expect(!preTorques.isEmpty)
        #expect(!postTorques.isEmpty)
        #expect(preTorques.contains { $0.contains("Nm") })
        #expect(postTorques.contains { $0.contains("Nm") })
    }

    @Test("Track-only hour presets use hour intervals, 1.0x multipliers, heat cycles, and checklists")
    func trackOnlyWithHoursUsesHourIntervalsAndHeatCycleLimits() throws {
        let motoTrack = PresetFactory.makePresets(
            vehicleType: .motorcycle,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            language: .en
        )

        #expect(motoTrack.roadBaselineSetup?.isRoadBaseline == true)
        #expect(motoTrack.checklists.count == 2)
        for component in motoTrack.components {
            #expect(component.trackWearMultiplier == 1.0)
            if component.triggerMode != .timeOnly {
                #expect((component.usageInterval ?? 0) > 0)
            }
        }

        let motoOil = try #require(motoTrack.components.first { $0.category == .serviceTagliando })
        let motoFrontSlick = try #require(motoTrack.components.first { $0.category == .tiresFront })
        let motoRearSlick = try #require(motoTrack.components.first { $0.category == .tiresRear })
        #expect(motoOil.usageInterval == 15)
        #expect(motoFrontSlick.usageInterval == 12)
        #expect(motoFrontSlick.maxHeatCycles == 12)
        #expect(motoFrontSlick.usesTireWarmers)
        #expect(motoRearSlick.usageInterval == 8)
        #expect(motoRearSlick.maxHeatCycles == 8)
        #expect(motoRearSlick.usesTireWarmers)

        let carTrack = PresetFactory.makePresets(
            vehicleType: .car,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            language: .en
        )
        #expect(carTrack.checklists.count == 2)
        let carSlickSet = try #require(carTrack.components.first { $0.category == .tireSetSummer })
        #expect(carSlickSet.usageInterval == 12)
        #expect(carSlickSet.maxHeatCycles == 16)
        for component in carTrack.components {
            #expect(component.trackWearMultiplier == 1.0)
        }
    }

    @Test("Scooter presets adapt across road, mixed, and track-only modes")
    func scooterPresetsAdaptAcrossModes() throws {
        let road = PresetFactory.makePresets(
            vehicleType: .scooter,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            language: .en
        )
        #expect(road.roadBaselineSetup == nil)
        #expect(road.checklists.isEmpty)
        let roadBelt = try #require(road.components.first { $0.category == .timingBelt })
        #expect(roadBelt.trackWearMultiplier == 1.0)

        let mixed = PresetFactory.makePresets(
            vehicleType: .scooter,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            language: .en
        )
        #expect(mixed.roadBaselineSetup != nil)
        #expect(mixed.checklists.count == 2)
        let mixedFrontTire = try #require(mixed.components.first { $0.category == .tiresFront })
        #expect(mixedFrontTire.trackWearMultiplier > 1.0)
        #expect((mixedFrontTire.maxHeatCycles ?? 0) > 0)

        let trackOnly = PresetFactory.makePresets(
            vehicleType: .scooter,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            language: .en
        )
        #expect(trackOnly.roadBaselineSetup != nil)
        #expect(trackOnly.checklists.count == 2)
        for component in trackOnly.components {
            #expect(component.trackWearMultiplier == 1.0)
        }
    }

    @Test("Unit scaling for miles vs kilometers produces valid positive intervals")
    func unitScalingMilesVsKilometers() throws {
        let pairs: [(VehicleType, TrackUsageMode)] = [
            (.car, .roadOnly),
            (.motorcycle, .mixedRoadAndTrack),
            (.scooter, .roadOnly)
        ]

        for (vehicleType, mode) in pairs {
            let kmBundle = PresetFactory.makePresets(
                vehicleType: vehicleType,
                trackUsageMode: mode,
                usageUnit: .kilometers,
                language: .en
            )
            let miBundle = PresetFactory.makePresets(
                vehicleType: vehicleType,
                trackUsageMode: mode,
                usageUnit: .miles,
                language: .en
            )

            #expect(kmBundle.components.count == miBundle.components.count)

            for (kmComp, miComp) in zip(kmBundle.components, miBundle.components) {
                #expect(kmComp.category == miComp.category)
                if kmComp.triggerMode == .timeOnly {
                    #expect(kmComp.usageInterval == nil)
                    #expect(miComp.usageInterval == nil)
                    #expect((kmComp.timeIntervalMonths ?? 0) > 0)
                } else {
                    let kmInterval = try #require(kmComp.usageInterval)
                    let miInterval = try #require(miComp.usageInterval)
                    #expect(kmInterval > 0)
                    #expect(miInterval > 0)
                    #expect(miInterval < kmInterval)
                }
            }
        }

        let carKm = PresetFactory.makePresets(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            language: .en
        )
        let carMi = PresetFactory.makePresets(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .miles,
            language: .en
        )
        let kmTires = try #require(carKm.components.first { $0.category == .tireSetSummer })
        let miTires = try #require(carMi.components.first { $0.category == .tireSetSummer })
        #expect(kmTires.usageInterval == 40_000)
        #expect(miTires.usageInterval == 25_000)
    }

    @Test("Bilingual presets maintain full en/it parity with distinct labels and no raw dot keys")
    func bilingualParityAndNoRawDotKeys() throws {
        for vehicleType in VehicleType.allCases {
            for mode in TrackUsageMode.allCases {
                let en = PresetFactory.makePresets(
                    vehicleType: vehicleType,
                    trackUsageMode: mode,
                    usageUnit: .kilometers,
                    language: .en
                )
                let it = PresetFactory.makePresets(
                    vehicleType: vehicleType,
                    trackUsageMode: mode,
                    usageUnit: .kilometers,
                    language: .it
                )

                #expect(en.components.count == it.components.count)
                #expect(en.checklists.count == it.checklists.count)

                for (enComp, itComp) in zip(en.components, it.components) {
                    #expect(enComp.category == itComp.category)
                    #expect(!enComp.localizedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    #expect(!itComp.localizedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    #expect(!enComp.localizedName.hasPrefix("preset."))
                    #expect(!itComp.localizedName.hasPrefix("preset."))
                    #expect(enComp.localizedName != itComp.localizedName)
                }

                if let enSetup = en.roadBaselineSetup, let itSetup = it.roadBaselineSetup {
                    #expect(!enSetup.localizedName.hasPrefix("preset."))
                    #expect(!itSetup.localizedName.hasPrefix("preset."))
                    #expect(enSetup.localizedName != itSetup.localizedName)
                } else {
                    #expect(en.roadBaselineSetup == nil && it.roadBaselineSetup == nil)
                }

                for (enChecklist, itChecklist) in zip(en.checklists, it.checklists) {
                    #expect(enChecklist.phase == itChecklist.phase)
                    #expect(enChecklist.items.count == itChecklist.items.count)
                    #expect(!enChecklist.localizedTitle.hasPrefix("preset."))
                    #expect(!itChecklist.localizedTitle.hasPrefix("preset."))
                    #expect(enChecklist.localizedTitle != itChecklist.localizedTitle)

                    for (enItem, itItem) in zip(enChecklist.items, itChecklist.items) {
                        #expect(enItem.sortOrder == itItem.sortOrder)
                        #expect(enItem.torqueSpecNm == itItem.torqueSpecNm)
                        #expect(!enItem.localizedTitle.hasPrefix("preset."))
                        #expect(!itItem.localizedTitle.hasPrefix("preset."))
                        #expect(enItem.localizedTitle != itItem.localizedTitle)
                    }
                }
            }
        }
    }

    @Test("populateVehicle persists components, baseline setup, checklists, and activeSetupID in SwiftData")
    @MainActor
    func populateVehiclePersistsPresetsInSwiftData() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let referenceDate = Date(timeIntervalSince1970: 1_780_500_000)
        let vehicle = Vehicle(
            name: "Aprilia RS 660",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 3_500
        )
        context.insert(vehicle)

        PresetFactory.populateVehicle(
            vehicle,
            language: .it,
            referenceDate: referenceDate
        )
        try context.save()

        let expectedBundle = PresetFactory.makePresets(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            language: .it
        )

        let persistedVehicles = try context.fetch(FetchDescriptor<Vehicle>())
        #expect(persistedVehicles.count == 1)
        let persistedVehicle = try #require(persistedVehicles.first)

        let persistedComponents = try context.fetch(FetchDescriptor<MaintenanceComponent>())
        let persistedSetups = try context.fetch(FetchDescriptor<VehicleSetup>())
        let persistedChecklists = try context.fetch(FetchDescriptor<TrackChecklist>())
        let persistedItems = try context.fetch(FetchDescriptor<ChecklistItem>())

        #expect(persistedComponents.count == expectedBundle.components.count)
        #expect(persistedVehicle.components.count == expectedBundle.components.count)
        for component in persistedComponents {
            #expect(component.vehicle?.id == persistedVehicle.id)
            #expect(abs(component.lastResetCounter - 3_500) < 1e-9)
            #expect(component.lastResetDate == referenceDate)
            #expect(!component.name.hasPrefix("preset."))
        }

        #expect(persistedSetups.count == 1)
        let baseline = try #require(persistedSetups.first)
        #expect(baseline.isRoadBaseline)
        #expect(baseline.name == "Base Strada")
        #expect(persistedVehicle.activeSetupID == baseline.id)

        #expect(persistedChecklists.count == 2)
        let expectedItemCount = expectedBundle.checklists.reduce(0) { $0 + $1.items.count }
        #expect(persistedItems.count == expectedItemCount)

        let preChecklist = try #require(persistedChecklists.first { $0.phase == .preTrack })
        #expect(preChecklist.title == "Pronto Pista")
        #expect(preChecklist.items.contains { $0.torqueSpecNm == "100 Nm" })
    }
}
