import Foundation
import PDFKit
import SwiftData
import Testing
import UIKit
@testable import Overstint

@Suite("PDFLogbookExporter")
struct PDFLogbookExporterTests {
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
            day: day,
            hour: 12
        )
        return try #require(utcCalendar.date(from: components))
    }

    private static func makeCutoutPNGData(width: Int = 240, height: Int = 160) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 1.0
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.pngData { context in
            UIColor.systemRed.setFill()
            context.fill(CGRect(x: 24, y: 24, width: width - 48, height: height - 48))
        }
    }

    private static func normalizedPDFText(_ raw: String?) -> String {
        guard let raw else { return "" }
        return raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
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

    @MainActor
    private static func buildSeededSwiftDataSnapshot(
        mediaStore: LocalMediaStore,
        pngData: Data,
        exportedAt: Date
    ) async throws -> VehicleLogbookSnapshot {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let cutoutPath = try await mediaStore.saveProcessedPNG(pngData, fileName: "hero-cutout")
        let regDate = try makeDate(year: 2024, month: 4, day: 10)
        let oldResetDate = try makeDate(year: 2025, month: 1, day: 1)
        let recentResetDate = try makeDate(year: 2026, month: 3, day: 1)

        let vehicle = Vehicle(
            name: "Aprilia RS 660",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            brand: "Aprilia",
            model: "RS 660",
            year: 2024,
            licensePlate: "EF456GH",
            vin: "ZD4KS0000999888",
            registrationDate: regDate,
            usageUnit: .kilometers,
            currentCounter: 8_500,
            accentHexColor: "#5E5CE6",
            visualStyle: .cutoutPhoto,
            heroImagePath: cutoutPath,
            technicalNotes: "2.3 bar front / 2.2 bar rear"
        )
        context.insert(vehicle)

        // 4 active unpaused components: 3 on-time (.ok), 1 overdue -> 75% on-time rate.
        let oil = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 6_000,
            lastResetDate: recentResetDate
        )
        let chain = MaintenanceComponent(
            vehicle: vehicle,
            name: "Drive Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 4_000,
            lastResetDate: recentResetDate
        )
        let brakeFluid = MaintenanceComponent(
            vehicle: vehicle,
            name: "Brake Fluid",
            category: .brakeFluid,
            triggerMode: .timeOnly,
            timeIntervalMonths: 12,
            lastResetCounter: 6_000,
            lastResetDate: recentResetDate
        )
        let overduePads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 5_000,
            lastResetCounter: 2_000,
            lastResetDate: oldResetDate
        )
        // Paused and inactive overdue components must be excluded from on-time rate denominator.
        let pausedTires = MaintenanceComponent(
            vehicle: vehicle,
            name: "Winter Tires",
            category: .tireSetWinter,
            triggerMode: .usageOnly,
            usageInterval: 1_000,
            lastResetCounter: 1_000,
            lastResetDate: oldResetDate,
            isPaused: true
        )
        let inactiveBattery = MaintenanceComponent(
            vehicle: vehicle,
            name: "Archived Battery",
            category: .battery,
            triggerMode: .usageOnly,
            usageInterval: 1_000,
            lastResetCounter: 1_000,
            lastResetDate: oldResetDate,
            isActive: false
        )

        let components = [oil, chain, brakeFluid, overduePads, pausedTires, inactiveBattery]
        for component in components {
            context.insert(component)
        }
        vehicle.components = components

        let logMid = OdometerLog(
            vehicle: vehicle,
            value: 5_000,
            recordedAt: try makeDate(year: 2025, month: 6, day: 15),
            source: .serviceLog,
            note: "Mid-season reading"
        )
        let logEarly = OdometerLog(
            vehicle: vehicle,
            value: 1_200,
            recordedAt: try makeDate(year: 2024, month: 6, day: 1),
            source: .manual,
            note: "Break-in complete"
        )
        let logLatest = OdometerLog(
            vehicle: vehicle,
            value: 8_500,
            recordedAt: try makeDate(year: 2026, month: 5, day: 1),
            source: .trackDay,
            note: "Mugello track day"
        )
        for odo in [logMid, logEarly, logLatest] {
            context.insert(odo)
        }
        vehicle.odometerLogs = [logMid, logEarly, logLatest]

        let oilService = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "6,000 km Oil & Filter",
            date: try makeDate(year: 2026, month: 3, day: 1),
            counterAtService: 6_000,
            performedBy: .workshop,
            workshopName: "Noale Racing",
            partsCost: 110,
            laborCost: 90,
            resetComponentIDs: [oil.id],
            notes: "Used Motul 300V 10W-50"
        )
        let warrantyService = ServiceLog(
            vehicle: vehicle,
            category: .warranty,
            title: "Stator Recall Replacement",
            date: try makeDate(year: 2025, month: 9, day: 12),
            counterAtService: 5_400,
            performedBy: .authorizedDealer,
            workshopName: "Aprilia Flagship",
            partsCost: 0,
            laborCost: 0,
            totalCost: 0,
            warrantyType: .officialRecall,
            claimNumber: "APR-RC-2025",
            coveredValueEstimate: 640
        )
        for service in [oilService, warrantyService] {
            context.insert(service)
        }
        vehicle.serviceLogs = [oilService, warrantyService]

        try context.save()

        return await VehicleLogbookSnapshot.buildSnapshot(
            for: vehicle,
            language: .en,
            currencyCode: "EUR",
            mediaStore: mediaStore,
            exportedAt: exportedAt,
            calendar: utcCalendar
        )
    }

    private static func makeSampleSnapshot(
        language: AppLanguage,
        currencyCode: String,
        cutoutImageData: Data? = nil
    ) throws -> VehicleLogbookSnapshot {
        let exportedAt = try makeDate(year: 2026, month: 6, day: 10)
        let regDate = try makeDate(year: 2024, month: 3, day: 15)

        let odometerEntries: [PDFOdometerEntry] = [
            PDFOdometerEntry(
                date: try makeDate(year: 2024, month: 5, day: 1),
                value: 2_500,
                source: .manual,
                note: "First service milestone"
            ),
            PDFOdometerEntry(
                date: try makeDate(year: 2024, month: 10, day: 12),
                value: 5_800,
                source: .serviceLog,
                note: "Autumn inspection"
            ),
            PDFOdometerEntry(
                date: try makeDate(year: 2025, month: 4, day: 20),
                value: 9_100,
                source: .trackDay,
                note: "Misano paddock session"
            ),
            PDFOdometerEntry(
                date: try makeDate(year: 2025, month: 11, day: 3),
                value: 11_900,
                source: .manual
            ),
            PDFOdometerEntry(
                date: try makeDate(year: 2026, month: 5, day: 28),
                value: 14_250,
                source: .serviceLog,
                note: "Pre-sale check"
            )
        ]

        let warrantyIntervention = PDFWarrantyIntervention(
            title: "Dashboard TFT Replacement",
            date: try makeDate(year: 2025, month: 8, day: 14),
            counterAtService: 10_400,
            warrantyType: .officialRecall,
            claimNumber: "CLM-2026-009",
            coveredValueEstimate: 1_150
        )

        let serviceRecords: [PDFServiceRecord] = [
            PDFServiceRecord(
                category: .ordinary,
                title: "Annual Desmo Oil Service",
                date: try makeDate(year: 2026, month: 5, day: 28),
                counterAtService: 14_250,
                performedBy: .workshop,
                workshopName: "Desmo Garage",
                partsCost: 140,
                laborCost: 180,
                totalCost: 320,
                resetComponentNames: ["Engine Oil & Filter"],
                notes: "Full synthetic oil and filter replacement"
            ),
            PDFServiceRecord(
                category: .unexpectedRepair,
                title: "Clutch Slave Cylinder Leak",
                date: try makeDate(year: 2026, month: 2, day: 10),
                counterAtService: 12_800,
                performedBy: .workshop,
                workshopName: "MotorSport Service",
                partsCost: 95,
                laborCost: 130,
                totalCost: 225,
                symptomDescription: "Soft lever after track session",
                downtimeDays: 3,
                notes: "Replaced seal kit and bled hydraulic line"
            ),
            PDFServiceRecord(
                category: .warranty,
                title: "Dashboard TFT Replacement",
                date: try makeDate(year: 2025, month: 8, day: 14),
                counterAtService: 10_400,
                performedBy: .authorizedDealer,
                workshopName: "Ducati Bologna",
                partsCost: 0,
                laborCost: 0,
                totalCost: 0,
                warrantyType: .officialRecall,
                claimNumber: "CLM-2026-009",
                coveredValueEstimate: 1_150,
                notes: "Covered 100% under factory recall bulletin"
            ),
            PDFServiceRecord(
                category: .ordinary,
                title: "Brake Pads & Fluid Flush",
                date: try makeDate(year: 2024, month: 10, day: 12),
                counterAtService: 6_200,
                performedBy: .diy,
                partsCost: 110,
                laborCost: 0,
                totalCost: 110,
                resetComponentNames: ["Front Brake Pads", "Brake Fluid"],
                notes: "RBF 600 DOT4 flush"
            )
        ]

        return VehicleLogbookSnapshot(
            vehicleName: "Ducati Panigale V2",
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            brand: "Ducati",
            model: "Panigale V2",
            year: 2024,
            licensePlate: "AB123CD",
            vin: "ZDMAA0000123456",
            registrationDate: regDate,
            usageUnit: .kilometers,
            currentCounter: 14_250,
            accentHexColor: "#FF3B30",
            technicalNotes: "2.3 bar front / 2.1 bar rear cold",
            cutoutImageData: cutoutImageData,
            onTimeMaintenanceRate: 0.75,
            activeComponentCount: 4,
            overdueComponentCount: 1,
            odometerHistory: odometerEntries,
            warrantyInterventions: [warrantyIntervention],
            serviceRecords: serviceRecords,
            language: language,
            currencyCode: currencyCode,
            exportedAt: exportedAt
        )
    }

    @Test("English Resale Dossier cover and logbook render selectable PDFKit text and cutout image")
    func englishResaleDossierAndLogbook() throws {
        let cutoutData = Self.makeCutoutPNGData()
        let usdWithCutout = try Self.makeSampleSnapshot(
            language: .en,
            currencyCode: "USD",
            cutoutImageData: cutoutData
        )
        let usdWithoutCutout = try Self.makeSampleSnapshot(
            language: .en,
            currencyCode: "USD",
            cutoutImageData: nil
        )

        let pdfWithCutout = PDFLogbookExporter.renderPDF(snapshot: usdWithCutout)
        let pdfWithoutCutout = PDFLogbookExporter.renderPDF(snapshot: usdWithoutCutout)

        #expect(!pdfWithCutout.isEmpty)
        #expect(!pdfWithoutCutout.isEmpty)
        #expect(pdfWithCutout.count > pdfWithoutCutout.count)

        let doc = try #require(PDFDocument(data: pdfWithCutout))
        let fallbackDoc = try #require(PDFDocument(data: pdfWithoutCutout))
        #expect(doc.pageCount >= 2)
        #expect(fallbackDoc.pageCount >= 2)

        let page0Text = Self.normalizedPDFText(doc.page(at: 0)?.string)
        let fullText = Self.normalizedPDFText(doc.string)
        let enLocale = L10n.displayLocale(for: .en)

        #expect(page0Text.contains("Resale Dossier"))
        #expect(page0Text.contains("Ducati Panigale V2"))
        #expect(page0Text.contains("AB123CD"))
        #expect(page0Text.contains("ZDMAA0000123456"))
        #expect(page0Text.contains("75%"))
        #expect(page0Text.contains("CLM-2026-009"))
        #expect(page0Text.contains(OverstintFormatters.counter(2_500, unit: .kilometers, language: .en)))
        #expect(page0Text.contains(OverstintFormatters.counter(14_250, unit: .kilometers, language: .en)))

        #expect(fullText.contains("Annual Desmo Oil Service"))
        #expect(fullText.contains("Clutch Slave Cylinder Leak"))
        #expect(fullText.contains("Dashboard TFT Replacement"))
        #expect(fullText.contains("Brake Pads & Fluid Flush"))
        #expect(fullText.contains("Soft lever after track session"))
        #expect(fullText.contains("Engine Oil & Filter"))

        let expectedSpendUSD = OverstintFormatters.currency(655, currencyCode: "USD", locale: enLocale)
        let expectedServiceCostUSD = OverstintFormatters.currency(320, currencyCode: "USD", locale: enLocale)
        let expectedWarrantyValueUSD = OverstintFormatters.currency(1_150, currencyCode: "USD", locale: enLocale)
        #expect(page0Text.contains(expectedSpendUSD))
        #expect(page0Text.contains(expectedWarrantyValueUSD))
        #expect(fullText.contains(expectedServiceCostUSD))

        let eurSnapshot = try Self.makeSampleSnapshot(language: .en, currencyCode: "EUR", cutoutImageData: nil)
        let eurPDF = PDFLogbookExporter.renderPDF(snapshot: eurSnapshot)
        let eurDoc = try #require(PDFDocument(data: eurPDF))
        let eurFullText = Self.normalizedPDFText(eurDoc.string)
        let expectedSpendEUR = OverstintFormatters.currency(655, currencyCode: "EUR", locale: enLocale)
        #expect(eurFullText.contains(expectedSpendEUR))
    }

    @Test("Italian localization renders localized Resale Dossier headings and ServiceCategory labels")
    func italianLocalization() throws {
        let itSnapshot = try Self.makeSampleSnapshot(
            language: .it,
            currencyCode: "EUR",
            cutoutImageData: Self.makeCutoutPNGData()
        )
        let pdfData = PDFLogbookExporter.renderPDF(snapshot: itSnapshot)
        let doc = try #require(PDFDocument(data: pdfData))
        #expect(doc.pageCount >= 2)

        let page0Text = Self.normalizedPDFText(doc.page(at: 0)?.string)
        let fullText = Self.normalizedPDFText(doc.string)

        #expect(page0Text.contains("Dossier di Rivendita"))
        #expect(page0Text.contains("Ducati Panigale V2"))
        #expect(page0Text.contains("AB123CD"))
        #expect(page0Text.contains("75%"))

        let itOdometerHeading = L10n.string("pdf.dossier.odometer_title", language: .it, bundle: .main)
        let itWarrantyHeading = L10n.string("pdf.dossier.warranty_title", language: .it, bundle: .main)
        let itLogbookHeading = L10n.string("pdf.logbook.title", language: .it, bundle: .main)
        #expect(page0Text.contains(Self.normalizedPDFText(itOdometerHeading)))
        #expect(page0Text.contains(Self.normalizedPDFText(itWarrantyHeading)))
        #expect(fullText.contains(Self.normalizedPDFText(itLogbookHeading)))

        let itOrdinary = L10n.string(ServiceCategory.ordinary.localizationKey, language: .it, bundle: .main)
        let itRepair = L10n.string(ServiceCategory.unexpectedRepair.localizationKey, language: .it, bundle: .main)
        let itWarranty = L10n.string(ServiceCategory.warranty.localizationKey, language: .it, bundle: .main)
        #expect(itOrdinary == "Tagliando Ordinario")
        #expect(itRepair == "Guasto / Riparazione")
        #expect(itWarranty == "Intervento in Garanzia")
        #expect(fullText.contains(itOrdinary))
        #expect(fullText.contains(itRepair))
        #expect(fullText.contains(itWarranty))
    }

    @Test("Multi-page pagination renders 35 long-note logs across 3+ pages and repeats headers")
    func multiPagePagination() throws {
        let exportedAt = try Self.makeDate(year: 2026, month: 6, day: 10)
        var records: [PDFServiceRecord] = []
        records.reserveCapacity(35)

        for index in 1...35 {
            let day = ((index - 1) % 28) + 1
            let month = ((index - 1) / 28) + 1
            let date = try Self.makeDate(year: 2026, month: month, day: day)
            let formattedNumber = String(format: "%02d", index)
            records.append(
                PDFServiceRecord(
                    category: index.isMultiple(of: 5) ? .unexpectedRepair : .ordinary,
                    title: "Service Log #\(formattedNumber)",
                    date: date,
                    counterAtService: Double(index * 1_000),
                    performedBy: .workshop,
                    workshopName: "Apex Motorsport",
                    partsCost: 80,
                    laborCost: 120,
                    totalCost: 200,
                    resetComponentNames: ["Engine Oil & Filter", "Brake Fluid"],
                    symptomDescription: index.isMultiple(of: 5) ? "Minor rattle under braking load" : nil,
                    downtimeDays: index.isMultiple(of: 5) ? 2 : nil,
                    notes: "Inspection note #\(formattedNumber): verified torque specs, fluid levels, pad thickness, and thermal wear across front and rear assemblies."
                )
            )
        }

        let snapshot = VehicleLogbookSnapshot(
            vehicleName: "Porsche 911 GT3",
            vehicleType: .car,
            trackUsageMode: .mixedRoadAndTrack,
            brand: "Porsche",
            model: "911 GT3",
            year: 2023,
            licensePlate: "GT3992",
            usageUnit: .kilometers,
            currentCounter: 35_000,
            onTimeMaintenanceRate: 1.0,
            activeComponentCount: 5,
            overdueComponentCount: 0,
            serviceRecords: records,
            language: .en,
            currencyCode: "EUR",
            exportedAt: exportedAt
        )

        let pdfData = PDFLogbookExporter.renderPDF(snapshot: snapshot)
        let doc = try #require(PDFDocument(data: pdfData))
        #expect(doc.pageCount >= 3)

        let fullText = Self.normalizedPDFText(doc.string)
        for index in 1...35 {
            let formattedNumber = String(format: "%02d", index)
            #expect(fullText.contains("Service Log #\(formattedNumber)"))
            #expect(fullText.contains("Inspection note #\(formattedNumber):"))
        }

        let dateHeader = Self.normalizedPDFText(L10n.string("pdf.logbook.col.date", language: .en, bundle: .main))
        let detailsHeader = Self.normalizedPDFText(L10n.string("pdf.logbook.col.details", language: .en, bundle: .main))
        let costHeader = Self.normalizedPDFText(L10n.string("pdf.logbook.col.cost", language: .en, bundle: .main))
        let continuedHeader = Self.normalizedPDFText(L10n.string("pdf.logbook.continued", language: .en, bundle: .main))

        let page1Text = Self.normalizedPDFText(doc.page(at: 1)?.string)
        let page2Text = Self.normalizedPDFText(doc.page(at: 2)?.string)
        #expect(page1Text.contains(dateHeader))
        #expect(page1Text.contains(detailsHeader))
        #expect(page1Text.contains(costHeader))
        #expect(page2Text.contains(continuedHeader))
        #expect(page2Text.contains(dateHeader))
        #expect(page2Text.contains(detailsHeader))
        #expect(page2Text.contains(costHeader))

        for pageIndex in 0..<doc.pageCount {
            let pageText = Self.normalizedPDFText(doc.page(at: pageIndex)?.string)
            let expectedFooter = Self.normalizedPDFText(
                L10n.format("pdf.footer.page", language: .en, bundle: .main, Int64(pageIndex + 1))
            )
            #expect(pageText.contains(expectedFooter))
        }
    }

    @Test("Empty logbook renders 2 pages, temporary file export writes readable PDF, and buildSnapshot extracts SwiftData")
    func emptyLogbookTempFileAndSwiftDataBuildSnapshot() async throws {
        let exportedAt = try Self.makeDate(year: 2026, month: 6, day: 10)
        let emptySnapshot = VehicleLogbookSnapshot(
            vehicleName: "RS 660 / Track #1",
            vehicleType: .motorcycle,
            trackUsageMode: .trackOnly,
            brand: "Aprilia",
            model: "RS 660",
            year: 2025,
            usageUnit: .hours,
            currentCounter: 24,
            language: .en,
            currencyCode: "EUR",
            exportedAt: exportedAt
        )

        let emptyPDF = PDFLogbookExporter.renderPDF(snapshot: emptySnapshot)
        let emptyDoc = try #require(PDFDocument(data: emptyPDF))
        #expect(emptyDoc.pageCount == 2)

        let emptyPage0 = Self.normalizedPDFText(emptyDoc.page(at: 0)?.string)
        let emptyPage1 = Self.normalizedPDFText(emptyDoc.page(at: 1)?.string)
        #expect(emptyPage0.contains(Self.normalizedPDFText(L10n.string("pdf.dossier.no_odometer", language: .en, bundle: .main))))
        #expect(emptyPage0.contains(Self.normalizedPDFText(L10n.string("pdf.dossier.no_warranty", language: .en, bundle: .main))))
        #expect(emptyPage1.contains(Self.normalizedPDFText(L10n.string("pdf.logbook.empty", language: .en, bundle: .main))))

        let exportedURL = try PDFLogbookExporter.exportTemporaryFile(snapshot: emptySnapshot)
        defer { try? FileManager.default.removeItem(at: exportedURL) }

        #expect(exportedURL.lastPathComponent == "Overstint-RS-660-Track-1-Logbook.pdf")
        #expect(FileManager.default.fileExists(atPath: exportedURL.path))
        let diskData = try Data(contentsOf: exportedURL)
        #expect(!diskData.isEmpty)
        let diskDoc = try #require(PDFDocument(data: diskData))
        #expect(diskDoc.pageCount == 2)

        // Verify @MainActor SwiftData + LocalMediaStore extraction and off-main-actor rendering.
        let tempMediaDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintPDFTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempMediaDir) }

        let mediaStore = LocalMediaStore(baseDirectory: tempMediaDir)
        let pngData = Self.makeCutoutPNGData(width: 180, height: 120)
        let builtSnapshot = try await Self.buildSeededSwiftDataSnapshot(
            mediaStore: mediaStore,
            pngData: pngData,
            exportedAt: exportedAt
        )

        #expect(builtSnapshot.cutoutImageData == pngData)
        #expect(builtSnapshot.activeComponentCount == 4)
        #expect(builtSnapshot.overdueComponentCount == 1)
        #expect(builtSnapshot.onTimeMaintenanceRate == 0.75)
        #expect(builtSnapshot.odometerHistory.map(\.value) == [1_200, 5_000, 8_500])
        #expect(builtSnapshot.totalServiceRecords == 2)
        #expect(builtSnapshot.totalDocumentedSpend == 200)
        #expect(builtSnapshot.totalWarrantyCoveredValue == 640)
        #expect(builtSnapshot.warrantyInterventions.count == 1)
        #expect(builtSnapshot.serviceRecords.first?.resetComponentNames == ["Engine Oil"])

        let offMainActorData = await Task.detached {
            PDFLogbookExporter.renderPDF(snapshot: builtSnapshot)
        }.value
        let renderedDoc = try #require(PDFDocument(data: offMainActorData))
        #expect(renderedDoc.pageCount >= 2)
        let renderedPage0 = Self.normalizedPDFText(renderedDoc.page(at: 0)?.string)
        let renderedFull = Self.normalizedPDFText(renderedDoc.string)
        #expect(renderedPage0.contains("Aprilia RS 660"))
        #expect(renderedPage0.contains("EF456GH"))
        #expect(renderedPage0.contains("75%"))
        #expect(renderedPage0.contains("APR-RC-2025"))
        #expect(renderedFull.contains("6,000 km Oil & Filter"))
        #expect(renderedFull.contains("Engine Oil"))
    }

    @MainActor
    private static func buildRecords(
        category: ServiceCategory,
        resetNames: [String],
        checkedNames: [String]
    ) async throws -> [PDFServiceRecord] {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(
            name: "Synthetic Roadster",
            type: .motorcycle,
            trackUsageMode: .roadOnly,
            brand: "Test",
            model: "Roadster",
            year: 2024,
            usageUnit: .kilometers,
            currentCounter: 10_000
        )
        context.insert(vehicle)

        let pads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 0,
            lastResetDate: try makeDate(year: 2025, month: 1, day: 1)
        )
        let chain = MaintenanceComponent(
            vehicle: vehicle,
            name: "Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 0,
            lastResetDate: try makeDate(year: 2025, month: 1, day: 1)
        )
        for component in [pads, chain] {
            context.insert(component)
        }
        vehicle.components = [pads, chain]

        let byName = ["Front Pads": pads.id, "Chain": chain.id]
        let draft = ServiceLogDraft(
            category: category,
            title: "Synthetic entry",
            date: try makeDate(year: 2026, month: 5, day: 1),
            counterAtService: 10_000,
            resetComponentIDs: resetNames.compactMap { byName[$0] },
            checkedComponentIDs: checkedNames.compactMap { byName[$0] }
        )
        _ = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        let tempMediaDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintPDFTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempMediaDir) }

        let snapshot = await VehicleLogbookSnapshot.buildSnapshot(
            for: vehicle,
            language: .en,
            currencyCode: "EUR",
            mediaStore: LocalMediaStore(baseDirectory: tempMediaDir),
            exportedAt: try makeDate(year: 2026, month: 6, day: 1),
            calendar: utcCalendar
        )
        return snapshot.serviceRecords
    }

    @Test("Repair entry separates replaced and checked component names")
    func repairSeparatesReplacedAndChecked() async throws {
        let records = try await Self.buildRecords(
            category: .unexpectedRepair,
            resetNames: ["Front Pads"],
            checkedNames: ["Chain"]
        )
        #expect(records.count == 1)
        #expect(records.first?.resetComponentNames == ["Front Pads"])
        #expect(records.first?.checkedComponentNames == ["Chain"])
    }

    @Test("Ordinary entry with a replaced component has no checked names")
    func ordinaryHasNoCheckedNames() async throws {
        let records = try await Self.buildRecords(
            category: .ordinary,
            resetNames: ["Front Pads"],
            checkedNames: []
        )
        #expect(records.first?.resetComponentNames == ["Front Pads"])
        #expect(records.first?.checkedComponentNames.isEmpty == true)
    }
}
