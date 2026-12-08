import Foundation
import SwiftData
import Testing
import UIKit
@testable import Overstint

@Suite("BackupRoundtrip")
struct BackupRoundtripTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 10,
        minute: Int = 0,
        second: Int = 0
    ) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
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
            MediaAttachment.self,
            UserCircuit.self,
            UserCircuitLayout.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private static func makeIsolatedMediaStore() -> (store: LocalMediaStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintBackupMediaTests-\(UUID().uuidString)", isDirectory: true)
        return (LocalMediaStore(baseDirectory: directory), directory)
    }

    private static func makeSamplePNGData(color: UIColor) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1.0
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.pngData { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private static func makeCorruptedArchiveReplacingOccurrences(
        in archive: Data,
        target: Data,
        replacement: Data
    ) -> Data {
        precondition(target.count == replacement.count)
        var mutated = archive
        var searchStart = mutated.startIndex
        while let range = mutated.range(of: target, in: searchStart..<mutated.endIndex) {
            mutated.replaceSubrange(range, with: replacement)
            searchStart = range.upperBound
        }
        return mutated
    }

    // MARK: - ZipArchive Tests

    @Test("ZipArchive roundtrips mixed DEFLATE, STORE, empty payloads, and UTF-8 entry paths")
    func zipArchiveMixedRoundtrip() throws {
        let repeatedJSON = Data(
            String(repeating: #"{"vehicle":"Panigale V2","unit":"km"}"#, count: 32).utf8
        )
        let binaryData = Data((0..<256).map { UInt8(($0 * 73) & 0xFF) })
        let emptyData = Data()
        let utf8Path = "media/Veicolo €1.png"
        let fixedDate = try Self.makeDate(year: 2026, month: 4, day: 15, hour: 14, minute: 30)

        #expect(ZipArchive.crc32(Data()) == 0)
        #expect(ZipArchive.crc32(Data("123456789".utf8)) == 0xCBF4_3926)

        let entries = [
            ZipEntry(
                path: "database.json",
                data: repeatedJSON,
                preferCompression: true,
                modifiedAt: fixedDate
            ),
            ZipEntry(
                path: utf8Path,
                data: binaryData,
                preferCompression: false,
                modifiedAt: fixedDate
            ),
            ZipEntry(
                path: "empty.bin",
                data: emptyData,
                preferCompression: true,
                modifiedAt: fixedDate
            )
        ]

        let encoded = try ZipArchive.encode(entries: entries)
        // Compressible JSON should make the archive smaller than raw payload sum.
        #expect(encoded.count < repeatedJSON.count + binaryData.count)

        let decoded = try ZipArchive.decode(data: encoded)
        #expect(decoded.count == 3)
        #expect(decoded["database.json"] == repeatedJSON)
        #expect(decoded[utf8Path] == binaryData)
        #expect(decoded["empty.bin"] == emptyData)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintZipTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let archiveURL = tempDir.appendingPathComponent("roundtrip.zip", isDirectory: false)
        try ZipArchive.writeArchive(entries: entries, to: archiveURL)
        let diskDecoded = try ZipArchive.readArchive(from: archiveURL)
        #expect(diskDecoded == decoded)
    }

    @Test("ZipArchive rejects CRC corruption, unsupported compression methods, size bounds, and Zip-Slip paths")
    func zipArchiveRejectsCorruptionAndTraversal() throws {
        // 1. CRC corruption
        let payload = Data([10, 20, 30, 40, 50, 60, 70, 80])
        let validStoreZip = try ZipArchive.encode(
            entries: [ZipEntry(path: "payload.bin", data: payload, preferCompression: false)]
        )
        let payloadRange = try #require(validStoreZip.range(of: payload))
        var crcCorrupted = validStoreZip
        crcCorrupted[payloadRange.lowerBound] ^= 0xFF

        do {
            _ = try ZipArchive.decode(data: crcCorrupted)
            Issue.record("Expected crcMismatch error")
        } catch let error as ZipArchiveError {
            guard case .crcMismatch = error else {
                Issue.record("Unexpected ZipArchiveError: \(error)")
                return
            }
        }

        // 2. Unsupported compression method
        let cdSignature = Data([0x50, 0x4B, 0x01, 0x02])
        let cdRange = try #require(validStoreZip.range(of: cdSignature))
        var unsupportedMethodZip = validStoreZip
        unsupportedMethodZip[8] = 99
        unsupportedMethodZip[9] = 0
        unsupportedMethodZip[cdRange.lowerBound + 10] = 99
        unsupportedMethodZip[cdRange.lowerBound + 11] = 0

        #expect(throws: ZipArchiveError.unsupportedCompressionMethod(99)) {
            _ = try ZipArchive.decode(data: unsupportedMethodZip)
        }

        // 3. Size limit guard
        #expect(throws: ZipArchiveError.sizeLimitExceeded) {
            _ = try ZipArchive.decode(data: validStoreZip, maxEntryUncompressedBytes: 4)
        }

        // 4. Zip-Slip path rejection on both encode and decode
        let unsafePaths = [
            "../escape.txt",
            "/abs/path",
            "bad\\path",
            "media/../../escape.txt",
            "folder/",
            ""
        ]
        for unsafePath in unsafePaths {
            #expect(throws: ZipArchiveError.unsafeEntryPath(unsafePath)) {
                _ = try ZipArchive.encode(entries: [ZipEntry(path: unsafePath, data: Data([1]))])
            }
        }

        let placeholderName = "safe_name_001"
        let placeholderArchive = try ZipArchive.encode(
            entries: [ZipEntry(path: placeholderName, data: Data([1, 2, 3]), preferCompression: false)]
        )
        let maliciousDecodePaths = [
            "../escape.txt",
            "/abs/path/x.t",
            "bad\\path/x.tx"
        ]
        for maliciousPath in maliciousDecodePaths {
            let tampered = Self.makeCorruptedArchiveReplacingOccurrences(
                in: placeholderArchive,
                target: Data(placeholderName.utf8),
                replacement: Data(maliciousPath.utf8)
            )
            #expect(throws: ZipArchiveError.unsafeEntryPath(maliciousPath)) {
                _ = try ZipArchive.decode(data: tampered)
            }
        }
    }

    // MARK: - LocalMediaStore Backup Helpers Tests

    @Test("LocalMediaStore saveRawData, listAllRelativePaths, and removeAll preserve bytes and clear caches")
    func localMediaStoreBackupHelpers() async throws {
        let (store, tempDir) = Self.makeIsolatedMediaStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let initialPaths = try await store.listAllRelativePaths()
        #expect(initialPaths.isEmpty)

        let pngOne = Self.makeSamplePNGData(color: .systemRed)
        let pngTwo = Self.makeSamplePNGData(color: .systemGreen)
        let rawBytes = Data([0x00, 0xFF, 0x42, 0x99, 0x13, 0x37])

        try await store.saveRawData(pngOne, relativePath: "vehicles/hero.png")
        try await store.saveRawData(pngTwo, relativePath: "cutouts/silhouette.png")
        try await store.saveRawData(rawBytes, relativePath: "invoices/2026/receipt.bin")

        // Create a hidden OS file directly on disk; listAllRelativePaths must skip it.
        let hiddenFileURL = tempDir.appendingPathComponent(".DS_Store", isDirectory: false)
        try Data([0x01, 0x02]).write(to: hiddenFileURL)

        let listedPaths = try await store.listAllRelativePaths()
        #expect(listedPaths == [
            "cutouts/silhouette.png",
            "invoices/2026/receipt.bin",
            "vehicles/hero.png"
        ])

        let loadedRaw = try await store.loadData(relativePath: "invoices/2026/receipt.bin")
        #expect(loadedRaw == rawBytes)

        // Warm NSCache, then overwrite with pngTwo via saveRawData to verify cache eviction.
        let cachedFirst = await store.loadImage(relativePath: "vehicles/hero.png")
        #expect(cachedFirst != nil)

        try await store.saveRawData(pngTwo, relativePath: "vehicles/hero.png")
        let loadedOverwritten = try await store.loadData(relativePath: "vehicles/hero.png")
        #expect(loadedOverwritten == pngTwo)
        let reloadedImage = await store.loadImage(relativePath: "vehicles/hero.png")
        #expect(reloadedImage != nil)

        // Reject traversal paths in saveRawData.
        await #expect(throws: LocalMediaStoreError.invalidRelativePath) {
            try await store.saveRawData(rawBytes, relativePath: "../escape.bin")
        }
        await #expect(throws: LocalMediaStoreError.invalidRelativePath) {
            try await store.saveRawData(rawBytes, relativePath: "bad\\path.bin")
        }

        try await store.removeAll()
        let pathsAfterRemoveAll = try await store.listAllRelativePaths()
        #expect(pathsAfterRemoveAll.isEmpty)
        let imageAfterRemoveAll = await store.loadImage(relativePath: "vehicles/hero.png")
        #expect(imageAfterRemoveAll == nil)
    }

    // MARK: - Full 11-Model + Media + Preferences BackupManager Roundtrip

    @MainActor
    @Test("BackupManager performs lossless 11-model, media, and preferences export -> preview -> wipe -> restore")
    func fullElevenModelMediaAndPreferencesRoundtrip() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let backupTempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintBackupArchiveTests-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "com.local.overstint.tests.backup.\(UUID().uuidString)"

        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            try? FileManager.default.removeItem(at: backupTempDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        // Fixed whole-second dates for exact ISO-8601 roundtrip equality.
        let vehicleCreatedAt = try Self.makeDate(year: 2025, month: 3, day: 10)
        let registrationDate = try Self.makeDate(year: 2024, month: 5, day: 20)
        let purchaseDate = try Self.makeDate(year: 2024, month: 4, day: 20)
        let storageClosedStart = try Self.makeDate(year: 2025, month: 11, day: 1)
        let storageClosedEnd = try Self.makeDate(year: 2026, month: 2, day: 15)
        let storageOpenStart = try Self.makeDate(year: 2026, month: 11, day: 10)
        let odoDate1 = try Self.makeDate(year: 2025, month: 6, day: 1)
        let odoDate2 = try Self.makeDate(year: 2026, month: 4, day: 10)
        let resetDate = try Self.makeDate(year: 2026, month: 3, day: 15)
        let deadlineExpiry = try Self.makeDate(year: 2027, month: 5, day: 20)
        let suspendedAt = try Self.makeDate(year: 2026, month: 1, day: 5)
        let serviceDate1 = try Self.makeDate(year: 2026, month: 3, day: 15)
        let serviceDate2 = try Self.makeDate(year: 2026, month: 5, day: 2)
        let trackDayDate = try Self.makeDate(year: 2026, month: 6, day: 14)
        let sessionDate = try Self.makeDate(year: 2026, month: 6, day: 14, hour: 11, minute: 15)
        let setupUpdatedAt = try Self.makeDate(year: 2026, month: 6, day: 13)
        let attachmentDate = try Self.makeDate(year: 2026, month: 6, day: 14, hour: 12)
        let exportDate = try Self.makeDate(year: 2026, month: 7, day: 1, hour: 9, minute: 30)

        let roadSetupID = UUID()
        let mugelloSetupID = UUID()
        let oilComponentID = UUID()
        let tireComponentID = UUID()

        // 1. Vehicle
        let vehicle = Vehicle(
            id: UUID(),
            name: "Ducati Panigale V2",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            brand: "Ducati",
            model: "Panigale V2",
            year: 2024,
            licensePlate: "AB123CD",
            vin: "ZDM1234567890TEST",
            registrationDate: registrationDate,
            purchaseDate: purchaseDate,
            usageUnit: .kilometers,
            currentCounter: 14_250.5,
            accentHexColor: "#FF3B30",
            visualStyle: .cutoutPhoto,
            silhouetteCategory: .sportMoto,
            heroImagePath: "cutouts/panigale.png",
            activeSetupID: mugelloSetupID,
            technicalNotes: "Torque rear axle 230 Nm",
            isInSeasonalStorage: true,
            seasonalStorageStartedAt: storageOpenStart,
            seasonalStorageIntervals: [
                SeasonalStorageInterval(startDate: storageClosedStart, endDate: storageClosedEnd),
                SeasonalStorageInterval(startDate: storageOpenStart, endDate: nil)
            ],
            createdAt: vehicleCreatedAt
        )
        context.insert(vehicle)

        // 2. OdometerLogs
        let odo1 = OdometerLog(
            vehicle: vehicle,
            value: 10_000,
            recordedAt: odoDate1,
            source: .manual,
            note: "Initial reading"
        )
        let odo2 = OdometerLog(
            vehicle: vehicle,
            value: 14_250.5,
            recordedAt: odoDate2,
            source: .serviceLog,
            note: "After annual service"
        )
        context.insert(odo1)
        context.insert(odo2)
        vehicle.odometerLogs = [odo1, odo2]

        // 3. MaintenanceComponents
        let oilComponent = MaintenanceComponent(
            id: oilComponentID,
            vehicle: vehicle,
            name: "Engine Oil & Filter",
            category: .serviceTagliando,
            triggerMode: .bothFirstWins,
            usageInterval: 6_000,
            timeIntervalMonths: 12,
            lastResetCounter: 12_000,
            lastResetDate: resetDate,
            isPaused: false,
            accumulatedUsageBeforePause: 0,
            trackWearMultiplier: 2.5,
            trackWearBonusUsage: 420,
            warningThresholdPct: 0.85,
            partNumber: "44440038A",
            technicalSpec: "Shell Advance 15W-50",
            purchaseURL: "https://example.invalid/oil",
            isActive: true
        )
        let slickTire = MaintenanceComponent(
            id: tireComponentID,
            vehicle: vehicle,
            name: "Pirelli SC1 Rear",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 2_500,
            lastResetCounter: 13_500,
            lastResetDate: resetDate,
            isPaused: true,
            accumulatedUsageBeforePause: 350,
            trackWearMultiplier: 3.0,
            trackWearBonusUsage: 180,
            maxHeatCycles: 12,
            currentHeatCycles: 4,
            tireCompound: "SC1 Soft",
            usesTireWarmers: true,
            dominantWearSide: .right,
            warningThresholdPct: 0.8,
            isActive: true
        )
        context.insert(oilComponent)
        context.insert(slickTire)
        vehicle.components = [oilComponent, slickTire]

        // 4. DocumentDeadlines (including suspended insurance)
        let insurance = DocumentDeadline(
            vehicle: vehicle,
            kind: .assicurazione,
            title: "Allianz Moto Policy",
            expiryDate: deadlineExpiry,
            counterLimit: 25_000,
            recurrenceMonths: 12,
            estimatedCost: 680.50,
            isSuspended: true,
            suspendedAt: suspendedAt,
            totalSuspendedDays: 65,
            policyOrContractNumber: "POL-998877",
            providerName: "Allianz",
            notifyDaysBefore: [45, 15, 7],
            notes: "Winter pause active"
        )
        context.insert(insurance)
        vehicle.deadlines = [insurance]

        // 5. VehicleSetups
        let roadSetup = VehicleSetup(
            id: roadSetupID,
            vehicle: vehicle,
            name: "Road Baseline",
            isRoadBaseline: true,
            forkCompressionClicks: 14,
            forkReboundClicks: 12,
            forkPreloadTurns: 5.0,
            forkHeightMm: 4.5,
            shockCompressionClicks: 16,
            shockReboundClicks: 14,
            shockPreloadTurns: 6.0,
            targetColdFrontBar: 2.3,
            targetColdRearBar: 2.5,
            frontSprocketTeeth: 15,
            rearSprocketTeeth: 43,
            engineMap: "Street",
            tractionControlLevel: "4",
            engineBrakeLevel: "2",
            antiWheelieLevel: "3",
            notes: "Factory road spec",
            updatedAt: setupUpdatedAt
        )
        let mugelloSetup = VehicleSetup(
            id: mugelloSetupID,
            vehicle: vehicle,
            name: "Mugello Dry",
            circuitName: "Mugello",
            isRoadBaseline: false,
            forkCompressionClicks: 8,
            forkReboundClicks: 9,
            forkPreloadTurns: 7.5,
            forkHeightMm: 6.0,
            shockCompressionClicks: 10,
            shockReboundClicks: 11,
            shockPreloadTurns: 8.0,
            targetColdFrontBar: 2.1,
            targetColdRearBar: 1.5,
            targetHotFrontBar: 2.35,
            targetHotRearBar: 1.7,
            frontSprocketTeeth: 15,
            rearSprocketTeeth: 45,
            engineMap: "Race A",
            tractionControlLevel: "2",
            engineBrakeLevel: "1",
            antiWheelieLevel: "1",
            notes: "Stiffer front for San Donato",
            updatedAt: setupUpdatedAt
        )
        context.insert(roadSetup)
        context.insert(mugelloSetup)
        vehicle.setups = [roadSetup, mugelloSetup]

        // 6. ServiceLogs (ordinary + warranty)
        let ordinaryService = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Annual Service & Oil",
            date: serviceDate1,
            counterAtService: 12_000,
            performedBy: .authorizedDealer,
            workshopName: "Ducati Firenze",
            partsCost: 145.0,
            laborCost: 120.0,
            totalCost: 265.0,
            resetComponentIDs: [oilComponentID],
            resetComponentUsages: [11_500],
            resetComponentWearFractions: [0.92],
            notes: "Stamped booklet"
        )
        let warrantyService = ServiceLog(
            vehicle: vehicle,
            category: .warranty,
            title: "Water Pump Seal Recall",
            date: serviceDate2,
            counterAtService: 13_900,
            performedBy: .authorizedDealer,
            workshopName: "Ducati Bologna",
            partsCost: 0,
            laborCost: 0,
            totalCost: 0,
            warrantyType: .officialRecall,
            claimNumber: "CLM-2026-441",
            coveredValueEstimate: 480.0,
            notes: "Replaced under official recall"
        )
        let repairService = ServiceLog(
            vehicle: vehicle,
            category: .unexpectedRepair,
            title: "Radiator Hose Clamp",
            date: serviceDate2,
            counterAtService: 14_100,
            performedBy: .diy,
            partsCost: 18.5,
            laborCost: 0,
            totalCost: 18.5,
            checkedComponentIDs: [tireComponentID],
            checkedComponentUsages: [16_000],
            checkedComponentWearFractions: [0.8],
            symptomDescription: "Small coolant weep when cold",
            downtimeDays: 2,
            notes: "Replaced OEM clamp"
        )
        context.insert(ordinaryService)
        context.insert(warrantyService)
        context.insert(repairService)
        vehicle.serviceLogs = [ordinaryService, warrantyService, repairService]

        // 7 & 8. TrackDay + TrackSession
        let trackDay = TrackDay(
            vehicle: vehicle,
            circuitName: "Mugello",
            date: trackDayDate,
            trackUsageAmount: 185.0,
            ambientTempC: 27.5,
            trackTempC: 42.0,
            weatherCondition: .sunny,
            appliedSetupID: mugelloSetupID,
            registrationCost: 290.0,
            logisticsCost: 140.0,
            multiplierApplied: true,
            notes: "Dry all day"
        )
        let trackSession = TrackSession(
            trackDay: trackDay,
            sessionNumber: 2,
            recordedAt: sessionDate,
            frontPressureHotBar: 2.35,
            rearPressureHotBar: 1.72,
            frontPressureReturnBar: 2.32,
            rearPressureReturnBar: 1.69,
            manualBestLapSeconds: 118.42,
            countedAsHeatCycle: true,
            riderFeedback: "Great rear grip out of Correntaio",
            setupDeltaNotes: "+1 click fork compression"
        )
        context.insert(trackDay)
        context.insert(trackSession)
        trackDay.sessions = [trackSession]
        vehicle.trackDays = [trackDay]

        // 9 & 10. TrackChecklist + ChecklistItems
        let preTrackChecklist = TrackChecklist(
            vehicle: vehicle,
            title: "Track Ready",
            phase: .preTrack
        )
        let item1 = ChecklistItem(
            checklist: preTrackChecklist,
            title: "Front axle pinch bolts",
            torqueSpecNm: "19 Nm",
            isChecked: true,
            sortOrder: 0
        )
        let item2 = ChecklistItem(
            checklist: preTrackChecklist,
            title: "Rear wheel nut",
            torqueSpecNm: "230 Nm",
            isChecked: false,
            sortOrder: 1
        )
        context.insert(preTrackChecklist)
        context.insert(item1)
        context.insert(item2)
        preTrackChecklist.items = [item1, item2]
        vehicle.checklists = [preTrackChecklist]

        // 11. MediaAttachments (preserving vehicle == nil on serviceLog and trackSession attachments!)
        let heroMediaBytes = Self.makeSamplePNGData(color: .systemRed)
        let vehiclePhotoBytes = Self.makeSamplePNGData(color: .systemBlue)
        let invoiceBytes = Data("INVOICE-PDF-OR-IMAGE-BYTES".utf8)
        let sessionBytes = Data("PADDOCK-TIRE-PHOTO-BYTES".utf8)

        try await mediaStore.saveRawData(heroMediaBytes, relativePath: "cutouts/panigale.png")
        try await mediaStore.saveRawData(vehiclePhotoBytes, relativePath: "vehicles/side.png")
        try await mediaStore.saveRawData(invoiceBytes, relativePath: "invoices/service1.bin")
        try await mediaStore.saveRawData(sessionBytes, relativePath: "paddock/tire.bin")

        let vehicleAttachment = MediaAttachment(
            relativePath: "vehicles/side.png",
            caption: "Studio side shot",
            createdAt: attachmentDate,
            vehicle: vehicle,
            serviceLog: nil,
            trackSession: nil
        )
        let serviceAttachment = MediaAttachment(
            relativePath: "invoices/service1.bin",
            caption: "Dealer invoice",
            createdAt: attachmentDate,
            vehicle: nil,
            serviceLog: ordinaryService,
            trackSession: nil
        )
        let sessionAttachment = MediaAttachment(
            relativePath: "paddock/tire.bin",
            caption: "Rear tire wear",
            createdAt: attachmentDate,
            vehicle: nil,
            serviceLog: nil,
            trackSession: trackSession
        )
        context.insert(vehicleAttachment)
        context.insert(serviceAttachment)
        context.insert(sessionAttachment)
        vehicle.attachments = [vehicleAttachment]
        ordinaryService.attachments = [serviceAttachment]
        trackSession.attachments = [sessionAttachment]
        try context.save()

        // Isolated preferences
        let expectedPreferences = BackupPreferencesDTO(
            currencyCodeOverride: "CHF",
            pressureUnitOverride: TrackEngine.PressureUnitPreference.psi.rawValue,
            temperatureUnitOverride: TemperatureUnitPreference.fahrenheit.rawValue,
            notificationsEnabled: false,
            odometerReminderEnabled: true,
            odometerReminderIntervalDays: 14,
            notificationHour: 18
        )
        expectedPreferences.apply(defaultsSuiteName: suiteName)

        // Export .zip
        let archiveURL = backupTempDir.appendingPathComponent("Overstint-Test-Backup.zip")
        let exportedURL = try await BackupManager.exportBackupArchive(
            from: context,
            to: archiveURL,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName,
            appVersion: "1.2.3",
            now: exportDate
        )
        #expect(exportedURL == archiveURL)

        // Preview validation (both URL and in-memory Data entry points)
        let preview = try BackupManager.previewBackup(at: archiveURL)
        let dataPreview = try BackupManager.previewBackup(data: try Data(contentsOf: archiveURL))
        #expect(dataPreview == preview)
        let expectedTotalMediaBytes = heroMediaBytes.count
            + vehiclePhotoBytes.count
            + invoiceBytes.count
            + sessionBytes.count
        #expect(
            preview == BackupPreview(
                schemaVersion: 1,
                appVersion: "1.2.3",
                exportedAt: exportDate,
                vehicleCount: 1,
                odometerLogCount: 2,
                componentCount: 2,
                deadlineCount: 1,
                serviceLogCount: 3,
                trackDayCount: 1,
                trackSessionCount: 1,
                setupCount: 2,
                checklistCount: 1,
                checklistItemCount: 2,
                mediaAttachmentCount: 3,
                mediaFileCount: 4,
                totalMediaBytes: expectedTotalMediaBytes
            )
        )

        // Wipe database, LocalMediaStore, and UserDefaults completely
        try BackupManager.deleteAllModels(in: context)
        #expect(try context.fetch(FetchDescriptor<Vehicle>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<MediaAttachment>()).isEmpty)

        try await mediaStore.removeAll()
        #expect(try await mediaStore.listAllRelativePaths().isEmpty)

        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        #expect(BackupPreferencesDTO.capture(defaultsSuiteName: suiteName).currencyCodeOverride == nil)

        // Restore from .zip
        let restorePreview = try await BackupManager.restoreBackup(
            from: archiveURL,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )
        #expect(restorePreview == preview)

        // Verify all 11 models, UUIDs, fields, and relationships
        let restoredVehicles = try context.fetch(FetchDescriptor<Vehicle>())
        #expect(restoredVehicles.count == 1)
        let restoredVehicle = try #require(restoredVehicles.first)
        #expect(restoredVehicle.id == vehicle.id)
        #expect(restoredVehicle.name == "Ducati Panigale V2")
        #expect(restoredVehicle.type == .motorcycle)
        #expect(restoredVehicle.trackUsageMode == .mixedRoadAndTrack)
        #expect(restoredVehicle.licensePlate == "AB123CD")
        #expect(restoredVehicle.vin == "ZDM1234567890TEST")
        #expect(restoredVehicle.registrationDate == registrationDate)
        #expect(restoredVehicle.purchaseDate == purchaseDate)
        #expect(Vehicle(name: "Default", type: .car).purchaseDate == nil)
        #expect(restoredVehicle.currentCounter == 14_250.5)
        #expect(restoredVehicle.heroImagePath == "cutouts/panigale.png")
        #expect(restoredVehicle.activeSetupID == mugelloSetupID)
        #expect(restoredVehicle.isInSeasonalStorage == true)
        #expect(restoredVehicle.seasonalStorageStartedAt == storageOpenStart)
        #expect(restoredVehicle.seasonalStorageIntervals.count == 2)
        #expect(restoredVehicle.createdAt == vehicleCreatedAt)

        #expect(restoredVehicle.odometerLogs.count == 2)
        #expect(restoredVehicle.components.count == 2)
        let restoredSlick = try #require(restoredVehicle.components.first { $0.id == tireComponentID })
        #expect(restoredSlick.isPaused == true)
        #expect(restoredSlick.accumulatedUsageBeforePause == 350)
        #expect(restoredSlick.maxHeatCycles == 12)
        #expect(restoredSlick.currentHeatCycles == 4)
        #expect(restoredSlick.dominantWearSide == .right)

        #expect(restoredVehicle.deadlines.count == 1)
        let restoredInsurance = try #require(restoredVehicle.deadlines.first)
        #expect(restoredInsurance.isSuspended == true)
        #expect(restoredInsurance.suspendedAt == suspendedAt)
        #expect(restoredInsurance.totalSuspendedDays == 65)
        #expect(restoredInsurance.notifyDaysBefore == [45, 15, 7])

        #expect(restoredVehicle.serviceLogs.count == 3)
        let restoredOrdinary = try #require(restoredVehicle.serviceLogs.first { $0.id == ordinaryService.id })
        #expect(restoredOrdinary.resetComponentIDs == [oilComponentID])
        #expect(restoredOrdinary.resetComponentUsages == [11_500])
        #expect(restoredOrdinary.resetComponentWearFractions == [0.92])
        #expect(restoredOrdinary.totalCost == 265.0)
        #expect(restoredOrdinary.attachments.map(\.id) == [serviceAttachment.id])
        let restoredWarranty = try #require(restoredVehicle.serviceLogs.first { $0.id == warrantyService.id })
        #expect(restoredWarranty.warrantyType == .officialRecall)
        #expect(restoredWarranty.claimNumber == "CLM-2026-441")
        #expect(restoredWarranty.coveredValueEstimate == 480.0)
        #expect(restoredWarranty.totalCost == 0)
        let restoredRepair = try #require(restoredVehicle.serviceLogs.first { $0.id == repairService.id })
        #expect(restoredRepair.symptomDescription == "Small coolant weep when cold")
        #expect(restoredRepair.downtimeDays == 2)
        #expect(restoredRepair.checkedComponentIDs == [tireComponentID])
        #expect(restoredRepair.checkedComponentUsages == [16_000])
        #expect(restoredRepair.checkedComponentWearFractions == [0.8])
        #expect(restoredRepair.resetComponentIDs.isEmpty)
        #expect(restoredOrdinary.checkedComponentIDs.isEmpty)
        #expect(BackupManager.currentSchemaVersion == 1)
        #expect(restoredRepair.totalCost == 18.5)

        #expect(restoredVehicle.trackDays.count == 1)
        let restoredTrackDay = try #require(restoredVehicle.trackDays.first)
        #expect(restoredTrackDay.id == trackDay.id)
        #expect(restoredTrackDay.appliedSetupID == mugelloSetupID)
        #expect(restoredTrackDay.sessions.count == 1)
        let restoredSession = try #require(restoredTrackDay.sessions.first)
        #expect(restoredSession.id == trackSession.id)
        #expect(restoredSession.manualBestLapSeconds == 118.42)
        #expect(restoredSession.attachments.map(\.id) == [sessionAttachment.id])

        #expect(restoredVehicle.setups.count == 2)
        #expect(restoredVehicle.checklists.count == 1)
        let restoredChecklist = try #require(restoredVehicle.checklists.first)
        let sortedItems = restoredChecklist.items.sorted { $0.sortOrder < $1.sortOrder }
        #expect(sortedItems.count == 2)
        #expect(sortedItems[0].torqueSpecNm == "19 Nm")
        #expect(sortedItems[0].isChecked == true)
        #expect(sortedItems[1].torqueSpecNm == "230 Nm")
        #expect(sortedItems[1].isChecked == false)

        // Verify MediaAttachment ownership invariant: serviceLog & trackSession attachments have vehicle == nil.
        let allRestoredAttachments = try context.fetch(FetchDescriptor<MediaAttachment>())
        #expect(allRestoredAttachments.count == 3)
        let restoredVehicleAtt = try #require(allRestoredAttachments.first { $0.id == vehicleAttachment.id })
        let restoredServiceAtt = try #require(allRestoredAttachments.first { $0.id == serviceAttachment.id })
        let restoredSessionAtt = try #require(allRestoredAttachments.first { $0.id == sessionAttachment.id })
        #expect(restoredVehicleAtt.vehicle?.id == vehicle.id)
        #expect(restoredServiceAtt.vehicle == nil)
        #expect(restoredServiceAtt.serviceLog?.id == ordinaryService.id)
        #expect(restoredSessionAtt.vehicle == nil)
        #expect(restoredSessionAtt.trackSession?.id == trackSession.id)

        // Verify restored media bytes on disk
        #expect(try await mediaStore.loadData(relativePath: "cutouts/panigale.png") == heroMediaBytes)
        #expect(try await mediaStore.loadData(relativePath: "vehicles/side.png") == vehiclePhotoBytes)
        #expect(try await mediaStore.loadData(relativePath: "invoices/service1.bin") == invoiceBytes)
        #expect(try await mediaStore.loadData(relativePath: "paddock/tire.bin") == sessionBytes)

        // Verify restored preferences
        #expect(BackupPreferencesDTO.capture(defaultsSuiteName: suiteName) == expectedPreferences)

        // Verify restoreBackup cleanly replaces populated 11-model SwiftData state (no batch-delete inverse error)
        let overwritePreview = try await BackupManager.restoreBackup(
            from: archiveURL,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )
        #expect(overwritePreview == preview)
        #expect(try context.fetch(FetchDescriptor<Vehicle>()).count == 1)
        #expect(try context.fetch(FetchDescriptor<MediaAttachment>()).count == 3)
    }

    @MainActor
    @Test("BackupManager rejects corrupt archives, missing database.json, and unsupported versions without mutating state")
    func restoreValidationFailureLeavesExistingStateUntouched() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let suiteName = "com.local.overstint.tests.backup.failure.\(UUID().uuidString)"

        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let existingVehicle = Vehicle(name: "Existing Bike", type: .motorcycle, currentCounter: 5_000)
        context.insert(existingVehicle)
        try context.save()

        let existingBytes = Data("EXISTING-MEDIA".utf8)
        try await mediaStore.saveRawData(existingBytes, relativePath: "vehicles/existing.bin")

        let existingPrefs = BackupPreferencesDTO(
            currencyCodeOverride: "EUR",
            pressureUnitOverride: nil,
            temperatureUnitOverride: nil,
            notificationsEnabled: true,
            odometerReminderEnabled: false,
            odometerReminderIntervalDays: 30,
            notificationHour: 9
        )
        existingPrefs.apply(defaultsSuiteName: suiteName)

        // 1. Corrupt .zip
        await #expect(throws: ZipArchiveError.invalidArchive) {
            _ = try await BackupManager.restoreBackup(
                data: Data("not-a-zip".utf8),
                into: context,
                mediaStore: mediaStore,
                defaultsSuiteName: suiteName
            )
        }

        // 2. Missing database.json
        let missingDBZip = try ZipArchive.encode(
            entries: [ZipEntry(path: "media/x.bin", data: Data([1, 2, 3]), preferCompression: false)]
        )
        await #expect(throws: BackupManagerError.missingDatabaseJSON) {
            _ = try await BackupManager.restoreBackup(
                data: missingDBZip,
                into: context,
                mediaStore: mediaStore,
                defaultsSuiteName: suiteName
            )
        }

        // 3. Corrupt database.json
        let corruptDBZip = try ZipArchive.encode(
            entries: [ZipEntry(path: "database.json", data: Data("{bad json".utf8), preferCompression: true)]
        )
        await #expect(throws: BackupManagerError.corruptDatabaseJSON) {
            _ = try await BackupManager.restoreBackup(
                data: corruptDBZip,
                into: context,
                mediaStore: mediaStore,
                defaultsSuiteName: suiteName
            )
        }

        // 4. Unsupported schemaVersion = 99
        let unsupportedDatabase = BackupDatabaseDTO(
            schemaVersion: 99,
            appVersion: "9.9.9",
            exportedAt: try Self.makeDate(year: 2026, month: 8, day: 1),
            preferences: nil,
            vehicles: [],
            mediaAttachments: []
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let unsupportedDBZip = try ZipArchive.encode(
            entries: [
                ZipEntry(
                    path: "database.json",
                    data: try encoder.encode(unsupportedDatabase),
                    preferCompression: true
                )
            ]
        )
        await #expect(throws: BackupManagerError.unsupportedSchemaVersion(99)) {
            _ = try await BackupManager.restoreBackup(
                data: unsupportedDBZip,
                into: context,
                mediaStore: mediaStore,
                defaultsSuiteName: suiteName
            )
        }

        // 5. Unsafe heroImagePath inside database.json
        let unsafeVehicleDTO = VehicleBackupDTO(
            id: UUID(),
            name: "Bad Path Car",
            type: .car,
            trackUsageMode: .roadOnly,
            brand: "",
            model: "",
            year: 2026,
            licensePlate: nil,
            vin: nil,
            registrationDate: nil,
            usageUnit: .kilometers,
            currentCounter: 0,
            accentHexColor: "#0A84FF",
            visualStyle: .silhouette,
            silhouetteCategory: .sedan,
            heroImagePath: "../escape.png",
            activeSetupID: nil,
            technicalNotes: "",
            isInSeasonalStorage: false,
            seasonalStorageStartedAt: nil,
            seasonalStorageIntervals: [],
            createdAt: try Self.makeDate(year: 2026, month: 8, day: 1),
            odometerLogs: [],
            components: [],
            deadlines: [],
            serviceLogs: [],
            trackDays: [],
            setups: [],
            checklists: []
        )
        let unsafeDB = BackupDatabaseDTO(
            schemaVersion: 1,
            appVersion: "1.0.0",
            exportedAt: try Self.makeDate(year: 2026, month: 8, day: 1),
            preferences: nil,
            vehicles: [unsafeVehicleDTO],
            mediaAttachments: []
        )
        let unsafePathZip = try ZipArchive.encode(
            entries: [
                ZipEntry(
                    path: "database.json",
                    data: try encoder.encode(unsafeDB),
                    preferCompression: true
                )
            ]
        )
        await #expect(throws: BackupManagerError.unsafeMediaPath("../escape.png")) {
            _ = try await BackupManager.restoreBackup(
                data: unsafePathZip,
                into: context,
                mediaStore: mediaStore,
                defaultsSuiteName: suiteName
            )
        }

        // Verify original SwiftData rows, media files, and preferences are intact!
        let remainingVehicles = try context.fetch(FetchDescriptor<Vehicle>())
        #expect(remainingVehicles.count == 1)
        #expect(remainingVehicles.first?.id == existingVehicle.id)
        #expect(remainingVehicles.first?.name == "Existing Bike")

        #expect(try await mediaStore.loadData(relativePath: "vehicles/existing.bin") == existingBytes)
        #expect(BackupPreferencesDTO.capture(defaultsSuiteName: suiteName) == existingPrefs)
    }

    @MainActor
    @Test("TrackEngine-applied TrackDay, heat cycles, and track_sessions media round-trip cleanly")
    func trackSessionMediaAndAppliedWearRoundtrip() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let backupTempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintTrackBackupTests-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "com.local.overstint.tests.backup.track.\(UUID().uuidString)"

        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            try? FileManager.default.removeItem(at: backupTempDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let resetDate = try Self.makeDate(year: 2026, month: 4, day: 1)
        let trackDayDate = try Self.makeDate(year: 2026, month: 6, day: 20)
        let sessionDate = try Self.makeDate(year: 2026, month: 6, day: 20, hour: 11, minute: 30)
        let attachmentDate = try Self.makeDate(year: 2026, month: 6, day: 20, hour: 12, minute: 0)
        let exportDate = try Self.makeDate(year: 2026, month: 6, day: 21, hour: 9, minute: 0)

        let vehicle = Vehicle(
            name: "Aprilia RSV4",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 8_500
        )
        context.insert(vehicle)

        let rearTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Pirelli SC1 Rear",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 2_000,
            lastResetCounter: 8_000,
            lastResetDate: resetDate,
            trackWearMultiplier: 3.5,
            maxHeatCycles: 10,
            isActive: true
        )
        context.insert(rearTire)
        vehicle.components = [rearTire]

        let trackDay = TrackDay(
            vehicle: vehicle,
            circuitName: "Imola",
            date: trackDayDate,
            trackUsageAmount: 160,
            ambientTempC: 26.0,
            trackTempC: 41.0,
            weatherCondition: .sunny,
            registrationCost: 280,
            logisticsCost: 110
        )
        context.insert(trackDay)
        vehicle.trackDays = [trackDay]

        // Simulate TrackDayDetailView "Apply Track Wear"
        TrackEngine.applyTrackDay(trackDay, to: vehicle)
        #expect(trackDay.multiplierApplied == true)
        #expect(abs(rearTire.trackWearBonusUsage - 400) < 1e-9)
        #expect(abs(vehicle.currentCounter - 8_660) < 1e-9)

        // Simulate SessionLoggerSheet logging a heat-cycled session with a tire photo under "track_sessions/"
        let session = TrackSession(
            trackDay: trackDay,
            sessionNumber: 1,
            recordedAt: sessionDate,
            frontPressureHotBar: 2.30,
            rearPressureHotBar: 1.75,
            frontPressureReturnBar: 2.26,
            rearPressureReturnBar: 1.71,
            manualBestLapSeconds: 115.64,
            countedAsHeatCycle: true,
            riderFeedback: "Strong rear drive out of Rivazza",
            setupDeltaNotes: "+1 click shock compression"
        )
        context.insert(session)
        trackDay.sessions = [session]

        TrackEngine.applyHeatCycleIfNeeded(
            countedAsHeatCycle: session.countedAsHeatCycle,
            to: vehicle.components
        )
        #expect(rearTire.currentHeatCycles == 1)

        let samplePNG = Self.makeSamplePNGData(color: .systemOrange)
        let relativePath = try await mediaStore.saveImageData(
            samplePNG,
            subdirectory: "track_sessions",
            maxPixelSize: 512
        )
        #expect(relativePath.hasPrefix("track_sessions/"))
        let expectedMediaBytes = try await mediaStore.loadData(relativePath: relativePath)

        let sessionAttachment = MediaAttachment(
            relativePath: relativePath,
            caption: "Rear tire wear post Session 1",
            createdAt: attachmentDate,
            vehicle: nil,
            serviceLog: nil,
            trackSession: session
        )
        context.insert(sessionAttachment)
        session.attachments = [sessionAttachment]
        try context.save()

        let archiveURL = backupTempDir.appendingPathComponent("Overstint-Track-Backup.zip")
        let exportedURL = try await BackupManager.exportBackupArchive(
            from: context,
            to: archiveURL,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName,
            appVersion: "1.0.0",
            now: exportDate
        )
        #expect(exportedURL == archiveURL)

        let preview = try BackupManager.previewBackup(at: archiveURL)
        #expect(preview.vehicleCount == 1)
        #expect(preview.trackDayCount == 1)
        #expect(preview.trackSessionCount == 1)
        #expect(preview.mediaAttachmentCount == 1)
        #expect(preview.mediaFileCount == 1)
        #expect(preview.totalMediaBytes == expectedMediaBytes.count)

        // Wipe database and LocalMediaStore completely before restore
        try BackupManager.deleteAllModels(in: context)
        #expect(try context.fetch(FetchDescriptor<Vehicle>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<TrackDay>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<MediaAttachment>()).isEmpty)

        try await mediaStore.removeAll()
        #expect(try await mediaStore.listAllRelativePaths().isEmpty)

        let restorePreview = try await BackupManager.restoreBackup(
            from: archiveURL,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )
        #expect(restorePreview == preview)

        let restoredVehicles = try context.fetch(FetchDescriptor<Vehicle>())
        #expect(restoredVehicles.count == 1)
        let restoredVehicle = try #require(restoredVehicles.first)
        #expect(restoredVehicle.id == vehicle.id)
        #expect(abs(restoredVehicle.currentCounter - 8_660) < 1e-9)
        #expect(restoredVehicle.attachments.isEmpty)
        #expect(restoredVehicle.odometerLogs.count == 1)
        #expect(restoredVehicle.odometerLogs.first?.source == .trackDay)

        let restoredComponent = try #require(
            restoredVehicle.components.first { $0.id == rearTire.id }
        )
        #expect(restoredComponent.trackWearBonusUsage > 0)
        #expect(abs(restoredComponent.trackWearBonusUsage - 400) < 1e-9)
        #expect(restoredComponent.currentHeatCycles == 1)

        let restoredTrackDay = try #require(restoredVehicle.trackDays.first)
        #expect(restoredTrackDay.id == trackDay.id)
        #expect(restoredTrackDay.circuitName == "Imola")
        #expect(restoredTrackDay.multiplierApplied == true)
        #expect(restoredTrackDay.registrationCost == 280)
        #expect(restoredTrackDay.logisticsCost == 110)

        let restoredSession = try #require(restoredTrackDay.sessions.first)
        #expect(restoredSession.id == session.id)
        #expect(restoredSession.countedAsHeatCycle == true)
        #expect(restoredSession.manualBestLapSeconds == 115.64)
        let expectedSessionAttachmentIDs = [sessionAttachment.id]
        #expect(restoredSession.attachments.map { $0.id } == expectedSessionAttachmentIDs)

        let restoredAttachments = try context.fetch(FetchDescriptor<MediaAttachment>())
        #expect(restoredAttachments.count == 1)
        let restoredSessionAttachment = try #require(restoredAttachments.first)
        #expect(restoredSessionAttachment.id == sessionAttachment.id)
        #expect(restoredSessionAttachment.relativePath == relativePath)
        #expect(restoredSessionAttachment.vehicle == nil)
        #expect(restoredSessionAttachment.serviceLog == nil)
        #expect(restoredSessionAttachment.trackSession?.id == session.id)

        let restoredMediaBytes = try await mediaStore.loadData(relativePath: restoredSessionAttachment.relativePath)
        #expect(restoredMediaBytes == expectedMediaBytes)
    }

    @Test("Service log backup without replacement snapshot decodes as empty")
    func serviceLogBackupWithoutReplacementSnapshotDecodesAsEmpty() throws {
        let logDate = try Self.makeDate(year: 2026, month: 3, day: 15)
        let componentID = UUID()
        let legacy = ServiceLogBackupDTO(
            id: UUID(),
            category: .ordinary,
            title: "Synthetic Service",
            date: logDate,
            counterAtService: 12_000,
            performedBy: .workshop,
            workshopName: nil,
            partsCost: 10,
            laborCost: 20,
            totalCost: 30,
            resetComponentIDs: [componentID],
            symptomDescription: nil,
            downtimeDays: nil,
            warrantyType: nil,
            claimNumber: nil,
            coveredValueEstimate: nil,
            notes: nil,
            resetComponentUsages: nil,
            resetComponentWearFractions: nil
        )
        let legacyData = try JSONEncoder().encode(legacy)
        let legacyJSON = String(decoding: legacyData, as: UTF8.self)
        #expect(!legacyJSON.contains("resetComponentUsages"))
        let decodedLegacy = try JSONDecoder().decode(ServiceLogBackupDTO.self, from: legacyData)
        #expect(decodedLegacy.resetComponentUsages == nil)
        #expect(decodedLegacy.resetComponentWearFractions == nil)
        #expect(!legacyJSON.contains("checkedComponentIDs"))
        #expect(decodedLegacy.checkedComponentIDs == nil)
        #expect(decodedLegacy.checkedComponentUsages == nil)
        #expect(decodedLegacy.checkedComponentWearFractions == nil)
        #expect((decodedLegacy.checkedComponentIDs ?? []).isEmpty)
        #expect(decodedLegacy == legacy)

        var current = legacy
        current.resetComponentUsages = [1_000]
        current.resetComponentWearFractions = [0.5]
        let currentData = try JSONEncoder().encode(current)
        let decodedCurrent = try JSONDecoder().decode(ServiceLogBackupDTO.self, from: currentData)
        #expect(decodedCurrent == current)
        #expect(decodedCurrent.resetComponentUsages == [1_000])

        var checkedCurrent = legacy
        checkedCurrent.checkedComponentIDs = [componentID]
        checkedCurrent.checkedComponentUsages = [16_000]
        checkedCurrent.checkedComponentWearFractions = [0.8]
        let checkedData = try JSONEncoder().encode(checkedCurrent)
        let decodedChecked = try JSONDecoder().decode(ServiceLogBackupDTO.self, from: checkedData)
        #expect(decodedChecked == checkedCurrent)
        #expect(decodedChecked.checkedComponentIDs == [componentID])
    }

    @MainActor
    @Test("Circuit, lap, minutes and user circuit data round-trip through a backup")
    func circuitLapAndUserCircuitRoundtrip() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let suiteName = "com.local.overstint.tests.backup.circuits.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let dayDate = try Self.makeDate(year: 2026, month: 7, day: 4)
        let exportDate = try Self.makeDate(year: 2026, month: 7, day: 5, hour: 9, minute: 0)
        let createdFirst = try Self.makeDate(year: 2026, month: 5, day: 1)
        let createdSecond = try Self.makeDate(year: 2026, month: 5, day: 2)
        let createdThird = try Self.makeDate(year: 2026, month: 5, day: 3)

        let vehicle = Vehicle(name: "Yamaha R6", type: .motorcycle, usageUnit: .kilometers, currentCounter: 1_000)
        context.insert(vehicle)
        let day = TrackDay(
            vehicle: vehicle,
            circuitName: "Misano",
            date: dayDate,
            trackUsageAmount: 120,
            circuitID: "misano",
            circuitLayoutID: "gp",
            circuitLengthMeters: 4226,
            usageManualOverride: true
        )
        context.insert(day)
        vehicle.trackDays = [day]
        let session = TrackSession(trackDay: day, sessionNumber: 1, lapCount: 8, durationMinutes: 20)
        context.insert(session)
        day.sessions = [session]

        let vallelunga = UserCircuit(
            presetID: "vallelunga", website: nil, createdAt: createdFirst, updatedAt: createdFirst
        )
        context.insert(vallelunga)
        let clubLayout = UserCircuitLayout(circuit: vallelunga, layoutID: "club", lengthMeters: 1750)
        context.insert(clubLayout)
        vallelunga.layouts = [clubLayout]

        let pergusa = UserCircuit(
            presetID: "pergusa",
            website: "https://pergusa.example.org",
            createdAt: createdSecond,
            updatedAt: createdSecond
        )
        context.insert(pergusa)

        let custom = UserCircuit(
            name: "Pista Test",
            locality: "Testville",
            province: "TS",
            regionKey: "lombardia",
            website: "http://pista-test.example.it",
            createdAt: createdThird,
            updatedAt: createdThird
        )
        context.insert(custom)
        let longLayout = UserCircuitLayout(circuit: custom, layoutID: UUID().uuidString, name: "Long", lengthMeters: 1200, sortOrder: 0)
        let shortLayout = UserCircuitLayout(circuit: custom, layoutID: UUID().uuidString, name: "Short", lengthMeters: 900, sortOrder: 1)
        context.insert(longLayout)
        context.insert(shortLayout)
        custom.layouts = [shortLayout, longLayout]
        try context.save()

        let data = try await BackupManager.exportBackupData(
            from: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName,
            appVersion: "1.0.2",
            now: exportDate
        )
        let entries = try ZipArchive.decode(data: data)
        let databaseData = try #require(entries[BackupManager.databaseEntryPath])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let exported = try decoder.decode(BackupDatabaseDTO.self, from: databaseData)
        #expect(exported.schemaVersion == 1)
        #expect(exported.userCircuits?.count == 3)

        for circuit in try context.fetch(FetchDescriptor<UserCircuit>()) {
            context.delete(circuit)
        }
        try BackupManager.deleteAllModels(in: context)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<UserCircuit>()).isEmpty)

        _ = try await BackupManager.restoreBackup(
            data: data,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )

        let restoredDay = try #require(try context.fetch(FetchDescriptor<TrackDay>()).first)
        #expect(restoredDay.circuitID == "misano")
        #expect(restoredDay.circuitLayoutID == "gp")
        #expect(restoredDay.circuitLengthMeters == 4226)
        #expect(restoredDay.usageManualOverride == true)
        let restoredSession = try #require(restoredDay.sessions.first)
        #expect(restoredSession.lapCount == 8)
        #expect(restoredSession.durationMinutes == 20)

        let restoredCircuits = try context.fetch(FetchDescriptor<UserCircuit>())
            .sorted { $0.createdAt < $1.createdAt }
        #expect(restoredCircuits.count == 3)
        let restoredVallelunga = restoredCircuits[0]
        #expect(restoredVallelunga.presetID == "vallelunga")
        #expect(restoredVallelunga.website == nil)
        #expect(restoredVallelunga.layouts.count == 1)
        #expect(restoredVallelunga.layouts.first?.layoutID == "club")
        #expect(restoredVallelunga.layouts.first?.lengthMeters == 1750)
        #expect(restoredVallelunga.layouts.first?.name == nil)
        let restoredPergusa = restoredCircuits[1]
        #expect(restoredPergusa.presetID == "pergusa")
        #expect(restoredPergusa.website == "https://pergusa.example.org")
        #expect(restoredPergusa.layouts.isEmpty)
        let restoredCustom = restoredCircuits[2]
        #expect(restoredCustom.presetID == nil)
        #expect(restoredCustom.name == "Pista Test")
        #expect(restoredCustom.locality == "Testville")
        #expect(restoredCustom.province == "TS")
        #expect(restoredCustom.regionKey == "lombardia")
        #expect(restoredCustom.website == "http://pista-test.example.it")
        let restoredLayouts = restoredCustom.layouts.sorted { $0.sortOrder < $1.sortOrder }
        #expect(restoredLayouts.map { $0.lengthMeters } == [1200, 900])
        #expect(restoredLayouts.map { $0.sortOrder } == [0, 1])
        #expect(restoredLayouts.map { $0.layoutID } == [longLayout.layoutID, shortLayout.layoutID])
    }

    @MainActor
    @Test("Track day undo data round-trips through a backup")
    func trackDayUndoDataRoundtrip() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let suiteName = "com.local.overstint.tests.backup.undo.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let dayDate = try Self.makeDate(year: 2026, month: 7, day: 4)
        let resetDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let exportDate = try Self.makeDate(year: 2026, month: 7, day: 5, hour: 9, minute: 0)
        let componentID = UUID()

        let vehicle = Vehicle(name: "Yamaha R6", type: .motorcycle, usageUnit: .kilometers, currentCounter: 1_120)
        context.insert(vehicle)
        let applyLog = OdometerLog(vehicle: vehicle, value: 1_120, recordedAt: dayDate, source: .trackDay)
        context.insert(applyLog)
        vehicle.odometerLogs = [applyLog]
        let day = TrackDay(
            vehicle: vehicle,
            circuitName: "Misano",
            date: dayDate,
            trackUsageAmount: 120,
            multiplierApplied: true,
            appliedOdometerLogID: applyLog.id,
            appliedComponentIDs: [componentID],
            appliedComponentBonuses: [300],
            appliedComponentResetDates: [resetDate]
        )
        context.insert(day)
        vehicle.trackDays = [day]
        try context.save()

        let data = try await BackupManager.exportBackupData(
            from: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName,
            appVersion: "1.0.2",
            now: exportDate
        )

        try BackupManager.deleteAllModels(in: context)
        try context.save()

        _ = try await BackupManager.restoreBackup(
            data: data,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )

        let restoredDay = try #require(try context.fetch(FetchDescriptor<TrackDay>()).first)
        #expect(restoredDay.multiplierApplied)
        let restoredLogID = try #require(restoredDay.appliedOdometerLogID)
        #expect(restoredLogID == applyLog.id)
        #expect(restoredDay.appliedComponentIDs == [componentID])
        #expect(restoredDay.appliedComponentBonuses.count == 1)
        let restoredBonus = try #require(restoredDay.appliedComponentBonuses.first)
        #expect(abs(restoredBonus - 300) < 1e-9)
        #expect(restoredDay.appliedComponentResetDates == [resetDate])
        let restoredVehicle = try #require(try context.fetch(FetchDescriptor<Vehicle>()).first)
        #expect(restoredVehicle.odometerLogs.contains { $0.id == restoredLogID })
    }

    @MainActor
    @Test("Backup without Phase 3.1 data restores and keeps existing circuits")
    func backupWithoutCircuitDataKeepsExistingCircuits() async throws {
        let dayDate = try Self.makeDate(year: 2026, month: 3, day: 1)
        let legacyDay = TrackDayBackupDTO(
            id: UUID(),
            circuitName: "Imola",
            date: dayDate,
            trackUsageAmount: 90,
            ambientTempC: nil,
            trackTempC: nil,
            weatherCondition: .sunny,
            appliedSetupID: nil,
            registrationCost: 0,
            logisticsCost: 0,
            multiplierApplied: false,
            notes: nil,
            sessions: []
        )
        let dayJSON = String(decoding: try JSONEncoder().encode(legacyDay), as: UTF8.self)
        #expect(!dayJSON.contains("circuitID"))
        #expect(!dayJSON.contains("usageManualOverride"))
        #expect(!dayJSON.contains("appliedOdometerLogID"))
        let decodedDay = try JSONDecoder().decode(TrackDayBackupDTO.self, from: Data(dayJSON.utf8))
        #expect(decodedDay.circuitID == nil)
        #expect(decodedDay.circuitLayoutID == nil)
        #expect(decodedDay.circuitLengthMeters == nil)
        #expect(decodedDay.usageManualOverride == nil)
        #expect(decodedDay.appliedOdometerLogID == nil)
        #expect(decodedDay.appliedComponentIDs == nil)

        let legacySession = TrackSessionBackupDTO(
            id: UUID(),
            sessionNumber: 1,
            recordedAt: dayDate,
            frontPressureHotBar: nil,
            rearPressureHotBar: nil,
            frontPressureReturnBar: nil,
            rearPressureReturnBar: nil,
            manualBestLapSeconds: nil,
            countedAsHeatCycle: false,
            riderFeedback: nil,
            setupDeltaNotes: nil
        )
        let sessionData = try JSONEncoder().encode(legacySession)
        #expect(!String(decoding: sessionData, as: UTF8.self).contains("lapCount"))
        let decodedSession = try JSONDecoder().decode(TrackSessionBackupDTO.self, from: sessionData)
        #expect(decodedSession.lapCount == nil)
        #expect(decodedSession.durationMinutes == nil)

        let legacyCircuit = UserCircuitBackupDTO(
            id: UUID(),
            presetID: "mugello",
            name: nil,
            locality: nil,
            province: nil,
            regionKey: nil,
            website: nil,
            createdAt: dayDate,
            updatedAt: dayDate,
            layouts: []
        )
        let circuitData = try JSONEncoder().encode(legacyCircuit)
        #expect(!String(decoding: circuitData, as: UTF8.self).contains("website"))
        let decodedCircuit = try JSONDecoder().decode(UserCircuitBackupDTO.self, from: circuitData)
        #expect(decodedCircuit.website == nil)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let suiteName = "com.local.overstint.tests.backup.legacycircuits.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        let existing = UserCircuit(name: "Already here")
        context.insert(existing)
        let vehicle = Vehicle(name: "Old Bike", type: .motorcycle, usageUnit: .kilometers, currentCounter: 500)
        context.insert(vehicle)
        let day = TrackDay(
            vehicle: vehicle,
            circuitName: "Imola",
            date: dayDate,
            trackUsageAmount: 90,
            circuitID: "imola",
            circuitLengthMeters: 4909,
            usageManualOverride: true
        )
        context.insert(day)
        vehicle.trackDays = [day]
        try context.save()

        // Build an older-app archive: same data, but without any Phase 3.1 field.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let currentData = try await BackupManager.exportBackupData(
            from: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName,
            appVersion: "1.0.1",
            now: dayDate
        )
        let currentEntries = try ZipArchive.decode(data: currentData)
        let databaseData = try #require(currentEntries[BackupManager.databaseEntryPath])
        var database = try decoder.decode(BackupDatabaseDTO.self, from: databaseData)
        database.userCircuits = nil
        for vehicleIndex in database.vehicles.indices {
            for dayIndex in database.vehicles[vehicleIndex].trackDays.indices {
                database.vehicles[vehicleIndex].trackDays[dayIndex].circuitID = nil
                database.vehicles[vehicleIndex].trackDays[dayIndex].circuitLayoutID = nil
                database.vehicles[vehicleIndex].trackDays[dayIndex].circuitLengthMeters = nil
                database.vehicles[vehicleIndex].trackDays[dayIndex].usageManualOverride = nil
            }
        }
        let archive = try ZipArchive.encode(
            entries: [ZipEntry(path: "database.json", data: try encoder.encode(database), preferCompression: true)]
        )
        let archiveJSON = String(decoding: try encoder.encode(database), as: UTF8.self)
        #expect(!archiveJSON.contains("userCircuits"))
        _ = try await BackupManager.restoreBackup(
            data: archive,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )

        let circuits = try context.fetch(FetchDescriptor<UserCircuit>())
        #expect(circuits.count == 1)
        #expect(circuits.first?.name == "Already here")
        let restoredDay = try #require(try context.fetch(FetchDescriptor<TrackDay>()).first)
        #expect(restoredDay.usageManualOverride == false)
        #expect(restoredDay.circuitLengthMeters == nil)
        #expect(restoredDay.circuitID == nil)
    }

    @MainActor
    @Test("Backup with an empty circuit list removes existing circuits")
    func backupWithEmptyCircuitListRemovesExistingCircuits() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let suiteName = "com.local.overstint.tests.backup.emptycircuits.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        let existing = UserCircuit(name: "To be removed")
        context.insert(existing)
        let layout = UserCircuitLayout(circuit: existing, layoutID: "x", lengthMeters: 1000)
        context.insert(layout)
        existing.layouts = [layout]
        try context.save()

        let exportedAt = try Self.makeDate(year: 2026, month: 3, day: 1)
        let database = BackupDatabaseDTO(
            schemaVersion: 1,
            appVersion: "1.0.2",
            exportedAt: exportedAt,
            preferences: nil,
            vehicles: [],
            mediaAttachments: [],
            userCircuits: []
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let archive = try ZipArchive.encode(
            entries: [ZipEntry(path: "database.json", data: try encoder.encode(database), preferCompression: true)]
        )
        _ = try await BackupManager.restoreBackup(
            data: archive,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )
        #expect(try context.fetch(FetchDescriptor<UserCircuit>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<UserCircuitLayout>()).isEmpty)
    }

    @MainActor
    @Test("Restoring a circuit list removes orphan layouts and keeps the restored ones (3.1 AUDIT L4)")
    func restoreSweepsOrphanCircuitLayouts() async throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (mediaStore, tempMediaDir) = Self.makeIsolatedMediaStore()
        let suiteName = "com.local.overstint.tests.backup.orphanlayouts.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: tempMediaDir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        let orphan = UserCircuitLayout(layoutID: "test-orphan", lengthMeters: 800)
        context.insert(orphan)
        let existing = UserCircuit(name: "Existing")
        context.insert(existing)
        let linked = UserCircuitLayout(circuit: existing, layoutID: "x", lengthMeters: 1000)
        context.insert(linked)
        existing.layouts = [linked]
        try context.save()

        let exportedAt = try Self.makeDate(year: 2026, month: 3, day: 1)
        let database = BackupDatabaseDTO(
            schemaVersion: 1,
            appVersion: "1.0.2",
            exportedAt: exportedAt,
            preferences: nil,
            vehicles: [],
            mediaAttachments: [],
            userCircuits: [
                UserCircuitBackupDTO(
                    id: UUID(),
                    presetID: nil,
                    name: "Pista Test",
                    locality: nil,
                    province: nil,
                    regionKey: nil,
                    website: nil,
                    createdAt: exportedAt,
                    updatedAt: exportedAt,
                    layouts: [
                        UserCircuitLayoutBackupDTO(
                            id: UUID(),
                            layoutID: "test-restored",
                            name: "Full",
                            lengthMeters: 1200,
                            sortOrder: 0
                        )
                    ]
                )
            ]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let archive = try ZipArchive.encode(
            entries: [ZipEntry(path: "database.json", data: try encoder.encode(database), preferCompression: true)]
        )
        _ = try await BackupManager.restoreBackup(
            data: archive,
            into: context,
            mediaStore: mediaStore,
            defaultsSuiteName: suiteName
        )
        #expect(try context.fetch(FetchDescriptor<UserCircuit>()).map(\.name) == ["Pista Test"])
        let layouts = try context.fetch(FetchDescriptor<UserCircuitLayout>())
        #expect(layouts.map(\.layoutID) == ["test-restored"])
        #expect(layouts.first?.lengthMeters == 1200)
    }

    @Test("Vehicle backup from before v1.0.2 without purchaseDate decodes with nil")
    func vehicleBackupWithoutPurchaseDateDecodes() throws {
        let legacy = VehicleBackupDTO(
            id: UUID(),
            name: "Synthetic Car",
            type: .car,
            trackUsageMode: .roadOnly,
            brand: "Brand",
            model: "Model",
            year: 2020,
            licensePlate: nil,
            vin: nil,
            registrationDate: nil,
            usageUnit: .kilometers,
            currentCounter: 10_000,
            accentHexColor: "#0A84FF",
            visualStyle: .silhouette,
            silhouetteCategory: .sedan,
            heroImagePath: nil,
            activeSetupID: nil,
            technicalNotes: "",
            isInSeasonalStorage: false,
            seasonalStorageStartedAt: nil,
            seasonalStorageIntervals: [],
            createdAt: try Self.makeDate(year: 2024, month: 1, day: 1),
            odometerLogs: [],
            components: [],
            deadlines: [],
            serviceLogs: [],
            trackDays: [],
            setups: [],
            checklists: [],
            purchaseDate: nil
        )
        let data = try JSONEncoder().encode(legacy)
        #expect(!String(decoding: data, as: UTF8.self).contains("purchaseDate"))
        let decoded = try JSONDecoder().decode(VehicleBackupDTO.self, from: data)
        #expect(decoded.purchaseDate == nil)
        #expect(decoded == legacy)

        var current = legacy
        current.purchaseDate = try Self.makeDate(year: 2024, month: 5, day: 10)
        let currentData = try JSONEncoder().encode(current)
        let decoded2 = try JSONDecoder().decode(VehicleBackupDTO.self, from: currentData)
        #expect(decoded2 == current)
    }
}
