import Foundation
import UIKit

/// Chronological counter reading captured inside a `VehicleLogbookSnapshot` for PDF rendering.
struct PDFOdometerEntry: Sendable, Hashable {
    let date: Date
    let value: Double
    let source: CounterLogSource
    let note: String?

    init(
        date: Date,
        value: Double,
        source: CounterLogSource = .manual,
        note: String? = nil
    ) {
        self.date = date
        self.value = value
        self.source = source
        self.note = note
    }
}

/// Warranty service intervention summarized on the Page 1 Resale Dossier cover.
struct PDFWarrantyIntervention: Sendable, Hashable {
    let title: String
    let date: Date
    let counterAtService: Double
    let warrantyType: WarrantyClaimType?
    let claimNumber: String?
    let coveredValueEstimate: Double?

    init(
        title: String,
        date: Date,
        counterAtService: Double,
        warrantyType: WarrantyClaimType? = nil,
        claimNumber: String? = nil,
        coveredValueEstimate: Double? = nil
    ) {
        self.title = title
        self.date = date
        self.counterAtService = counterAtService
        self.warrantyType = warrantyType
        self.claimNumber = claimNumber
        self.coveredValueEstimate = coveredValueEstimate
    }
}

/// Immutable service logbook record rendered on Page 2+ of the exported PDF.
struct PDFServiceRecord: Sendable, Hashable {
    let category: ServiceCategory
    let title: String
    let date: Date
    let counterAtService: Double
    let performedBy: PerformerType
    let workshopName: String?
    let partsCost: Double
    let laborCost: Double
    let totalCost: Double
    let resetComponentNames: [String]
    let checkedComponentNames: [String]
    let symptomDescription: String?
    let downtimeDays: Int?
    let warrantyType: WarrantyClaimType?
    let claimNumber: String?
    let coveredValueEstimate: Double?
    let notes: String?

    init(
        category: ServiceCategory,
        title: String,
        date: Date,
        counterAtService: Double,
        performedBy: PerformerType = .workshop,
        workshopName: String? = nil,
        partsCost: Double = 0,
        laborCost: Double = 0,
        totalCost: Double = 0,
        resetComponentNames: [String] = [],
        checkedComponentNames: [String] = [],
        symptomDescription: String? = nil,
        downtimeDays: Int? = nil,
        warrantyType: WarrantyClaimType? = nil,
        claimNumber: String? = nil,
        coveredValueEstimate: Double? = nil,
        notes: String? = nil
    ) {
        self.category = category
        self.title = title
        self.date = date
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        self.totalCost = totalCost
        self.resetComponentNames = resetComponentNames
        self.checkedComponentNames = checkedComponentNames
        self.symptomDescription = symptomDescription
        self.downtimeDays = downtimeDays
        self.warrantyType = warrantyType
        self.claimNumber = claimNumber
        self.coveredValueEstimate = coveredValueEstimate
        self.notes = notes
    }
}

/// Pure `Sendable` snapshot extracted on `@MainActor` from SwiftData models and `LocalMediaStore`
/// so multi-page PDF generation runs safely off the main actor under Swift 6 strict concurrency.
struct VehicleLogbookSnapshot: Sendable, Hashable {
    // Identity
    let vehicleName: String
    let vehicleType: VehicleType
    let trackUsageMode: TrackUsageMode
    let brand: String
    let model: String
    let year: Int
    let licensePlate: String?
    let vin: String?
    let registrationDate: Date?
    let usageUnit: UsageUnit
    let currentCounter: Double
    let accentHexColor: String
    let technicalNotes: String?

    // Media
    let cutoutImageData: Data?

    // Dossier KPIs
    let onTimeMaintenanceRate: Double
    let activeComponentCount: Int
    let overdueComponentCount: Int
    let totalServiceRecords: Int
    let totalDocumentedSpend: Double
    let totalWarrantyCoveredValue: Double

    // Historical Records
    let odometerHistory: [PDFOdometerEntry]
    let warrantyInterventions: [PDFWarrantyIntervention]
    let serviceRecords: [PDFServiceRecord]

    // Export Context
    let language: AppLanguage
    let currencyCode: String
    let exportedAt: Date

    init(
        vehicleName: String,
        vehicleType: VehicleType = .car,
        trackUsageMode: TrackUsageMode = .roadOnly,
        brand: String = "",
        model: String = "",
        year: Int = 2026,
        licensePlate: String? = nil,
        vin: String? = nil,
        registrationDate: Date? = nil,
        usageUnit: UsageUnit = .kilometers,
        currentCounter: Double = 0,
        accentHexColor: String = VehicleAccentPalette.defaultHex,
        technicalNotes: String? = nil,
        cutoutImageData: Data? = nil,
        onTimeMaintenanceRate: Double = 1.0,
        activeComponentCount: Int = 0,
        overdueComponentCount: Int = 0,
        totalServiceRecords: Int? = nil,
        totalDocumentedSpend: Double? = nil,
        totalWarrantyCoveredValue: Double? = nil,
        odometerHistory: [PDFOdometerEntry] = [],
        warrantyInterventions: [PDFWarrantyIntervention] = [],
        serviceRecords: [PDFServiceRecord] = [],
        language: AppLanguage = .en,
        currencyCode: String = "EUR",
        exportedAt: Date = .now
    ) {
        self.vehicleName = vehicleName
        self.vehicleType = vehicleType
        self.trackUsageMode = trackUsageMode
        self.brand = brand
        self.model = model
        self.year = year
        self.licensePlate = licensePlate
        self.vin = vin
        self.registrationDate = registrationDate
        self.usageUnit = usageUnit
        self.currentCounter = currentCounter
        self.accentHexColor = accentHexColor
        self.technicalNotes = technicalNotes
        self.cutoutImageData = cutoutImageData
        self.onTimeMaintenanceRate = max(0, min(1, onTimeMaintenanceRate))
        self.activeComponentCount = max(0, activeComponentCount)
        self.overdueComponentCount = max(0, overdueComponentCount)
        self.totalServiceRecords = totalServiceRecords ?? serviceRecords.count
        self.totalDocumentedSpend = totalDocumentedSpend
            ?? serviceRecords.reduce(0) { $0 + max(0, $1.totalCost) }
        self.totalWarrantyCoveredValue = totalWarrantyCoveredValue
            ?? warrantyInterventions.reduce(0) { $0 + max(0, $1.coveredValueEstimate ?? 0) }
        self.odometerHistory = odometerHistory
        self.warrantyInterventions = warrantyInterventions
        self.serviceRecords = serviceRecords
        self.language = language
        self.currencyCode = currencyCode
        self.exportedAt = exportedAt
    }

    /// Stage 1: Extracts a `Sendable` snapshot from a SwiftData `Vehicle` on `@MainActor`,
    /// evaluating active components via `WearEngine` and loading any persisted cutout image bytes.
    @MainActor
    static func buildSnapshot(
        for vehicle: Vehicle,
        language: AppLanguage,
        currencyCode: String,
        mediaStore: LocalMediaStore = .shared,
        exportedAt: Date = .now,
        calendar: Calendar = .current
    ) async -> VehicleLogbookSnapshot {
        let trackedComponents = vehicle.components.filter { $0.isActive && !$0.isPaused }
        let evaluations = trackedComponents.map { component in
            WearEngine.evaluate(
                component: component,
                currentCounter: vehicle.currentCounter,
                usageUnit: vehicle.usageUnit,
                referenceDate: exportedAt,
                calendar: calendar
            )
        }
        let activeComponentCount = trackedComponents.count
        let overdueComponentCount = evaluations.filter { $0.status == .overdue }.count
        let onTimeCount = evaluations.filter { $0.status != .overdue }.count
        let onTimeMaintenanceRate = activeComponentCount == 0
            ? 1.0
            : Double(onTimeCount) / Double(activeComponentCount)

        let componentNamesByID = Dictionary(
            vehicle.components.map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )

        let odometerHistory = vehicle.odometerLogs
            .sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt < rhs.recordedAt
                }
                if lhs.value != rhs.value {
                    return lhs.value < rhs.value
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map { log in
                PDFOdometerEntry(
                    date: log.recordedAt,
                    value: log.value,
                    source: log.source,
                    note: normalizedNonEmpty(log.note)
                )
            }

        let sortedServiceLogs = vehicle.serviceLogs.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            if lhs.counterAtService != rhs.counterAtService {
                return lhs.counterAtService > rhs.counterAtService
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let serviceRecords = sortedServiceLogs.map { log in
            var seenComponentIDs = Set<UUID>()
            let resetComponentNames = log.resetComponentIDs.compactMap { componentID -> String? in
                guard seenComponentIDs.insert(componentID).inserted else {
                    return nil
                }
                return componentNamesByID[componentID]
            }
            var seenCheckedIDs = Set<UUID>()
            let checkedComponentNames = log.checkedComponentIDs.compactMap { componentID -> String? in
                guard seenCheckedIDs.insert(componentID).inserted else {
                    return nil
                }
                return componentNamesByID[componentID]
            }

            return PDFServiceRecord(
                category: log.category,
                title: log.title,
                date: log.date,
                counterAtService: log.counterAtService,
                performedBy: log.performedBy,
                workshopName: normalizedNonEmpty(log.workshopName),
                partsCost: log.partsCost,
                laborCost: log.laborCost,
                totalCost: log.totalCost,
                resetComponentNames: resetComponentNames,
                checkedComponentNames: checkedComponentNames,
                symptomDescription: normalizedNonEmpty(log.symptomDescription),
                downtimeDays: log.downtimeDays,
                warrantyType: log.warrantyType,
                claimNumber: normalizedNonEmpty(log.claimNumber),
                coveredValueEstimate: log.coveredValueEstimate,
                notes: normalizedNonEmpty(log.notes)
            )
        }

        let warrantyLogs = sortedServiceLogs.filter { $0.category == .warranty }
        let warrantyInterventions = warrantyLogs.map { log in
            PDFWarrantyIntervention(
                title: log.title,
                date: log.date,
                counterAtService: log.counterAtService,
                warrantyType: log.warrantyType,
                claimNumber: normalizedNonEmpty(log.claimNumber),
                coveredValueEstimate: log.coveredValueEstimate
            )
        }

        let totalDocumentedSpend = sortedServiceLogs.reduce(0.0) { $0 + max(0, $1.totalCost) }
        let totalWarrantyCoveredValue = warrantyLogs.reduce(0.0) { $0 + max(0, $1.coveredValueEstimate ?? 0) }

        var cutoutImageData: Data?
        if let heroImagePath = normalizedNonEmpty(vehicle.heroImagePath) {
            cutoutImageData = try? await mediaStore.loadData(relativePath: heroImagePath)
        }

        let resolvedCurrency = normalizedNonEmpty(currencyCode)?.uppercased()
            ?? OverstintFormatters.effectiveCurrencyCode(locale: L10n.displayLocale(for: language))

        return VehicleLogbookSnapshot(
            vehicleName: vehicle.name,
            vehicleType: vehicle.type,
            trackUsageMode: vehicle.trackUsageMode,
            brand: vehicle.brand.trimmingCharacters(in: .whitespacesAndNewlines),
            model: vehicle.model.trimmingCharacters(in: .whitespacesAndNewlines),
            year: vehicle.year,
            licensePlate: normalizedNonEmpty(vehicle.licensePlate),
            vin: normalizedNonEmpty(vehicle.vin),
            registrationDate: vehicle.registrationDate,
            usageUnit: vehicle.usageUnit,
            currentCounter: vehicle.currentCounter,
            accentHexColor: vehicle.accentHexColor,
            technicalNotes: normalizedNonEmpty(vehicle.technicalNotes),
            cutoutImageData: cutoutImageData,
            onTimeMaintenanceRate: onTimeMaintenanceRate,
            activeComponentCount: activeComponentCount,
            overdueComponentCount: overdueComponentCount,
            totalServiceRecords: serviceRecords.count,
            totalDocumentedSpend: totalDocumentedSpend,
            totalWarrantyCoveredValue: totalWarrantyCoveredValue,
            odometerHistory: odometerHistory,
            warrantyInterventions: warrantyInterventions,
            serviceRecords: serviceRecords,
            language: language,
            currencyCode: resolvedCurrency,
            exportedAt: exportedAt
        )
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}

/// Stage 2: Stateless `nonisolated` A4 PDF renderer creating a Resale Dossier cover (Page 1)
/// and paginated localized Service Logbook table (Page 2+) via `UIGraphicsPDFRenderer`.
enum PDFLogbookExporter: Sendable {
    private enum Layout {
        static let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        static let margin: CGFloat = 36.0
        static let contentWidth: CGFloat = 595.2 - (36.0 * 2.0) // 523.2pt
        static let footerDividerY: CGFloat = 796.0
        static let footerTextY: CGFloat = 802.0
        static let maxContentY: CGFloat = 782.0
        static let maxCoverOdometerRows = 12

        // Page 2+ logbook table columns (total = 523.2pt)
        static let dateX: CGFloat = 36.0
        static let dateWidth: CGFloat = 64.0
        static let counterX: CGFloat = 104.0
        static let counterWidth: CGFloat = 62.0
        static let categoryX: CGFloat = 170.0
        static let categoryWidth: CGFloat = 76.0
        static let detailsX: CGFloat = 250.0
        static let detailsWidth: CGFloat = 140.0
        static let performerX: CGFloat = 394.0
        static let performerWidth: CGFloat = 94.0
        static let costX: CGFloat = 492.0
        static let costWidth: CGFloat = 67.2
    }

    private enum Palette {
        static let textPrimary = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
        static let textSecondary = UIColor(red: 0.34, green: 0.38, blue: 0.45, alpha: 1.0)
        static let textMuted = UIColor(red: 0.48, green: 0.52, blue: 0.59, alpha: 1.0)
        static let cardFill = UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1.0)
        static let zebraFill = UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1.0)
        static let border = UIColor(red: 0.86, green: 0.88, blue: 0.92, alpha: 1.0)
        static let divider = UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 1.0)
    }

    /// Renders an A4 multi-page PDF document with selectable vector text streams.
    nonisolated static func renderPDF(
        snapshot: VehicleLogbookSnapshot,
        bundle: Bundle = .main
    ) -> Data {
        let dossierTitle = L10n.string("pdf.dossier.title", language: snapshot.language, bundle: bundle)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "\(snapshot.vehicleName) - \(dossierTitle)",
            kCGPDFContextCreator as String: "Overstint",
            kCGPDFContextAuthor as String: "Overstint"
        ]

        let accentColor = uiColor(fromHex: snapshot.accentHexColor)
        let renderer = UIGraphicsPDFRenderer(bounds: Layout.pageRect, format: format)

        // Page 1: Resale Dossier Cover
        return renderer.pdfData { context in
            context.beginPage()
            fillWhiteBackground(in: context)
            drawResaleDossierCover(
                context: context,
                snapshot: snapshot,
                accentColor: accentColor,
                bundle: bundle
            )
            drawFooter(pageNumber: 1, snapshot: snapshot, bundle: bundle)

            // Page 2+: Service Logbook Table
            drawServiceLogbookPages(
                context: context,
                snapshot: snapshot,
                accentColor: accentColor,
                bundle: bundle
            )
        }
    }

    /// Writes the rendered PDF to a deterministic sanitized filename inside `temporaryDirectory`.
    nonisolated static func exportTemporaryFile(
        snapshot: VehicleLogbookSnapshot,
        bundle: Bundle = .main
    ) throws -> URL {
        let pdfData = renderPDF(snapshot: snapshot, bundle: bundle)
        let sanitized = sanitizedFileComponent(from: snapshot.vehicleName)
        let filename = "Overstint-\(sanitized)-Logbook.pdf"
        let destinationURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try pdfData.write(to: destinationURL, options: .atomic)
        return destinationURL
    }

    // MARK: - Page 1: Resale Dossier Cover

    private nonisolated static func drawResaleDossierCover(
        context: UIGraphicsPDFRendererContext,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) {
        var cursorY = Layout.margin

        // 1. Top Accent Banner
        let bannerRect = CGRect(x: Layout.margin, y: cursorY, width: Layout.contentWidth, height: 68)
        drawRoundedCard(
            rect: bannerRect,
            cornerRadius: 12,
            fillColor: accentColor.withAlphaComponent(0.08),
            strokeColor: accentColor.withAlphaComponent(0.28)
        )

        let accentStrip = UIBezierPath(
            roundedRect: CGRect(x: bannerRect.minX, y: bannerRect.minY, width: 5, height: bannerRect.height),
            byRoundingCorners: [.topLeft, .bottomLeft],
            cornerRadii: CGSize(width: 12, height: 12)
        )
        accentColor.setFill()
        accentStrip.fill()

        let dossierHeading = L10n.string("pdf.dossier.title", language: snapshot.language, bundle: bundle)
        let generatedDateText = formattedDate(snapshot.exportedAt, language: snapshot.language, style: .abbreviated)
        let generatedOnText = L10n.format(
            "pdf.dossier.generated_on",
            language: snapshot.language,
            bundle: bundle,
            generatedDateText
        )

        drawText(
            dossierHeading,
            in: CGRect(x: bannerRect.minX + 16, y: bannerRect.minY + 10, width: 250, height: 14),
            font: .systemFont(ofSize: 9.5, weight: .bold),
            color: accentColor,
            lineBreakMode: .byTruncatingTail
        )

        drawText(
            generatedOnText,
            in: CGRect(x: bannerRect.maxX - 220, y: bannerRect.minY + 10, width: 206, height: 14),
            font: .systemFont(ofSize: 8.5, weight: .medium),
            color: Palette.textMuted,
            alignment: .right,
            lineBreakMode: .byTruncatingTail
        )

        drawText(
            snapshot.vehicleName,
            in: CGRect(x: bannerRect.minX + 16, y: bannerRect.minY + 25, width: bannerRect.width - 30, height: 24),
            font: .systemFont(ofSize: 19, weight: .bold),
            color: Palette.textPrimary,
            lineBreakMode: .byTruncatingTail
        )

        let subtitle = buildVehicleSubtitle(snapshot: snapshot, bundle: bundle)
        drawText(
            subtitle,
            in: CGRect(x: bannerRect.minX + 16, y: bannerRect.minY + 49, width: bannerRect.width - 30, height: 14),
            font: .systemFont(ofSize: 9.5, weight: .medium),
            color: Palette.textSecondary,
            lineBreakMode: .byTruncatingTail
        )

        cursorY = bannerRect.maxY + 12

        // 2. Hero Studio Cutout + Vehicle Identity & Specs
        let heroHeight: CGFloat = 146
        let cutoutRect = CGRect(x: Layout.margin, y: cursorY, width: 170, height: heroHeight)
        drawHeroCutoutCard(
            rect: cutoutRect,
            snapshot: snapshot,
            accentColor: accentColor,
            bundle: bundle
        )

        let specsX = cutoutRect.maxX + 12
        let specsRect = CGRect(
            x: specsX,
            y: cursorY,
            width: Layout.margin + Layout.contentWidth - specsX,
            height: heroHeight
        )
        drawVehicleSpecsCard(
            rect: specsRect,
            snapshot: snapshot,
            bundle: bundle
        )

        cursorY = specsRect.maxY + 12

        // 3. 4-KPI Summary Strip
        drawKPIStrip(
            y: cursorY,
            snapshot: snapshot,
            accentColor: accentColor,
            bundle: bundle
        )

        cursorY += 66 + 14

        // 4. Chronological Odometer History
        cursorY = drawOdometerSummarySection(
            context: context,
            startY: cursorY,
            snapshot: snapshot,
            accentColor: accentColor,
            bundle: bundle
        )

        cursorY += 12

        // 5. Warranty Interventions Summary
        drawWarrantySummarySection(
            startY: cursorY,
            snapshot: snapshot,
            accentColor: accentColor,
            bundle: bundle
        )
    }

    private nonisolated static func drawHeroCutoutCard(
        rect: CGRect,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) {
        drawRoundedCard(
            rect: rect,
            cornerRadius: 12,
            fillColor: accentColor.withAlphaComponent(0.06),
            strokeColor: Palette.border
        )

        if let cutoutData = snapshot.cutoutImageData,
           let image = UIImage(data: cutoutData),
           image.size.width > 0,
           image.size.height > 0 {
            let insetRect = rect.insetBy(dx: 10, dy: 10)
            let fitRect = aspectFitRect(for: image.size, inside: insetRect)
            image.draw(in: fitRect)
            return
        }

        // Clean monogram + vehicle-type badge fallback when no cutout image exists
        let circleSize: CGFloat = 62
        let circleRect = CGRect(
            x: rect.midX - circleSize / 2,
            y: rect.minY + 28,
            width: circleSize,
            height: circleSize
        )
        let circlePath = UIBezierPath(ovalIn: circleRect)
        accentColor.withAlphaComponent(0.16).setFill()
        circlePath.fill()
        accentColor.withAlphaComponent(0.45).setStroke()
        circlePath.lineWidth = 1.25
        circlePath.stroke()

        let initials = monogramInitials(for: snapshot)
        drawText(
            initials,
            in: CGRect(x: circleRect.minX, y: circleRect.midY - 13, width: circleRect.width, height: 26),
            font: .systemFont(ofSize: 21, weight: .bold),
            color: accentColor,
            alignment: .center,
            lineBreakMode: .byClipping
        )

        let typeLabel = L10n.string(snapshot.vehicleType.localizationKey, language: snapshot.language, bundle: bundle)
        drawText(
            typeLabel,
            in: CGRect(x: rect.minX + 10, y: circleRect.maxY + 12, width: rect.width - 20, height: 16),
            font: .systemFont(ofSize: 9.5, weight: .semibold),
            color: Palette.textSecondary,
            alignment: .center,
            lineBreakMode: .byTruncatingTail
        )
    }

    private nonisolated static func drawVehicleSpecsCard(
        rect: CGRect,
        snapshot: VehicleLogbookSnapshot,
        bundle: Bundle
    ) {
        drawRoundedCard(
            rect: rect,
            cornerRadius: 12,
            fillColor: Palette.cardFill,
            strokeColor: Palette.border
        )

        let specsHeading = L10n.string("pdf.dossier.specs_title", language: snapshot.language, bundle: bundle)
        drawText(
            specsHeading,
            in: CGRect(x: rect.minX + 12, y: rect.minY + 10, width: rect.width - 24, height: 13),
            font: .systemFont(ofSize: 8.5, weight: .bold),
            color: Palette.textMuted,
            lineBreakMode: .byTruncatingTail
        )

        let innerWidth = rect.width - 24
        let gutter: CGFloat = 12
        let colWidth = (innerWidth - gutter) / 2
        let leftX = rect.minX + 12
        let rightX = leftX + colWidth + gutter

        let registrationText = snapshot.registrationDate.map {
            formattedDate($0, language: snapshot.language, style: .abbreviated)
        } ?? "—"

        let counterText = OverstintFormatters.counter(
            snapshot.currentCounter,
            unit: snapshot.usageUnit,
            language: snapshot.language,
            bundle: bundle
        )

        let modeText = L10n.string(
            snapshot.trackUsageMode.localizationKey,
            language: snapshot.language,
            bundle: bundle
        )

        drawSpecItem(
            label: L10n.string("vehicle.specs.license_plate", language: snapshot.language, bundle: bundle),
            value: snapshot.licensePlate ?? "—",
            x: leftX,
            y: rect.minY + 29,
            width: colWidth
        )
        drawSpecItem(
            label: L10n.string("vehicle.specs.vin", language: snapshot.language, bundle: bundle),
            value: snapshot.vin ?? "—",
            x: rightX,
            y: rect.minY + 29,
            width: colWidth
        )

        drawSpecItem(
            label: L10n.string("vehicle.specs.registration_date", language: snapshot.language, bundle: bundle),
            value: registrationText,
            x: leftX,
            y: rect.minY + 62,
            width: colWidth
        )
        drawSpecItem(
            label: L10n.string("vehicle.specs.counter", language: snapshot.language, bundle: bundle),
            value: counterText,
            x: rightX,
            y: rect.minY + 62,
            width: colWidth
        )

        drawSpecItem(
            label: L10n.string("vehicle.specs.usage_mode", language: snapshot.language, bundle: bundle),
            value: modeText,
            x: leftX,
            y: rect.minY + 95,
            width: colWidth
        )
        drawSpecItem(
            label: L10n.string("vehicle.specs.notes", language: snapshot.language, bundle: bundle),
            value: snapshot.technicalNotes ?? "—",
            x: rightX,
            y: rect.minY + 95,
            width: colWidth,
            valueHeight: 24,
            maxLines: 2
        )
    }

    private nonisolated static func drawKPIStrip(
        y: CGFloat,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) {
        let gap: CGFloat = 8
        let cardWidth = (Layout.contentWidth - gap * 3) / 4
        let cardHeight: CGFloat = 66

        let onTimePercent = Int((max(0, min(1, snapshot.onTimeMaintenanceRate)) * 100).rounded())
        let onTimeDetail: String
        if snapshot.activeComponentCount > 0 {
            let onTimeCount = max(0, snapshot.activeComponentCount - snapshot.overdueComponentCount)
            onTimeDetail = L10n.format(
                "pdf.dossier.kpi.on_time_detail",
                language: snapshot.language,
                bundle: bundle,
                Int64(onTimeCount),
                Int64(snapshot.activeComponentCount)
            )
        } else {
            onTimeDetail = L10n.string(
                "pdf.dossier.kpi.no_active_components",
                language: snapshot.language,
                bundle: bundle
            )
        }

        let warrantyCoveredSubtitle: String? = snapshot.totalWarrantyCoveredValue > 0
            ? formattedCurrency(snapshot.totalWarrantyCoveredValue, snapshot: snapshot)
            : nil

        let items: [(value: String, label: String, subtitle: String?, tint: UIColor)] = [
            (
                value: "\(onTimePercent)%",
                label: L10n.string("pdf.dossier.kpi.on_time", language: snapshot.language, bundle: bundle),
                subtitle: onTimeDetail,
                tint: snapshot.overdueComponentCount == 0
                    ? UIColor(red: 0.12, green: 0.56, blue: 0.28, alpha: 1.0)
                    : UIColor(red: 0.80, green: 0.42, blue: 0.05, alpha: 1.0)
            ),
            (
                value: "\(snapshot.totalServiceRecords)",
                label: L10n.string("pdf.dossier.kpi.service_records", language: snapshot.language, bundle: bundle),
                subtitle: nil,
                tint: accentColor
            ),
            (
                value: "\(snapshot.warrantyInterventions.count)",
                label: L10n.string("pdf.dossier.kpi.warranty_claims", language: snapshot.language, bundle: bundle),
                subtitle: warrantyCoveredSubtitle,
                tint: UIColor(red: 0.06, green: 0.52, blue: 0.56, alpha: 1.0)
            ),
            (
                value: formattedCurrency(snapshot.totalDocumentedSpend, snapshot: snapshot),
                label: L10n.string("pdf.dossier.kpi.total_spend", language: snapshot.language, bundle: bundle),
                subtitle: nil,
                tint: Palette.textPrimary
            )
        ]

        for (index, item) in items.enumerated() {
            let x = Layout.margin + CGFloat(index) * (cardWidth + gap)
            let cardRect = CGRect(x: x, y: y, width: cardWidth, height: cardHeight)
            drawRoundedCard(
                rect: cardRect,
                cornerRadius: 10,
                fillColor: Palette.cardFill,
                strokeColor: Palette.border
            )

            drawText(
                item.label,
                in: CGRect(x: cardRect.minX + 9, y: cardRect.minY + 7, width: cardRect.width - 18, height: 16),
                font: .systemFont(ofSize: 7.2, weight: .semibold),
                color: Palette.textMuted,
                lineBreakMode: .byTruncatingTail
            )

            drawText(
                item.value,
                in: CGRect(x: cardRect.minX + 9, y: cardRect.minY + 24, width: cardRect.width - 18, height: 21),
                font: .systemFont(ofSize: 15, weight: .bold),
                color: item.tint,
                lineBreakMode: .byTruncatingTail
            )

            if let subtitle = item.subtitle {
                drawText(
                    subtitle,
                    in: CGRect(x: cardRect.minX + 9, y: cardRect.minY + 47, width: cardRect.width - 18, height: 12),
                    font: .systemFont(ofSize: 7.5, weight: .medium),
                    color: Palette.textSecondary,
                    lineBreakMode: .byTruncatingTail
                )
            }
        }
    }

    private nonisolated static func drawOdometerSummarySection(
        context: UIGraphicsPDFRendererContext,
        startY: CGFloat,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) -> CGFloat {
        var cursorY = startY
        let title = L10n.string("pdf.dossier.odometer_title", language: snapshot.language, bundle: bundle)
        drawText(
            title,
            in: CGRect(x: Layout.margin, y: cursorY, width: Layout.contentWidth, height: 16),
            font: .systemFont(ofSize: 11, weight: .bold),
            color: Palette.textPrimary
        )
        cursorY += 20

        let chronological = snapshot.odometerHistory.sorted { $0.date < $1.date }
        guard !chronological.isEmpty else {
            let emptyRect = CGRect(x: Layout.margin, y: cursorY, width: Layout.contentWidth, height: 32)
            drawRoundedCard(rect: emptyRect, cornerRadius: 8, fillColor: Palette.cardFill, strokeColor: Palette.border)
            drawText(
                L10n.string("pdf.dossier.no_odometer", language: snapshot.language, bundle: bundle),
                in: CGRect(x: emptyRect.minX + 12, y: emptyRect.minY + 9, width: emptyRect.width - 24, height: 14),
                font: .systemFont(ofSize: 9, weight: .regular),
                color: Palette.textSecondary
            )
            return emptyRect.maxY
        }

        let displayed = Array(chronological.suffix(Layout.maxCoverOdometerRows))
        let rowHeight: CGFloat = 15.5
        let headerHeight: CGFloat = 18.0
        let overflowHeight: CGFloat = chronological.count > displayed.count ? 15.0 : 0
        let tableHeight = headerHeight + CGFloat(displayed.count) * rowHeight + overflowHeight + 4

        let containerRect = CGRect(x: Layout.margin, y: cursorY, width: Layout.contentWidth, height: tableHeight)
        drawRoundedCard(rect: containerRect, cornerRadius: 8, fillColor: .white, strokeColor: Palette.border)

        let headerRect = CGRect(x: containerRect.minX, y: containerRect.minY, width: containerRect.width, height: headerHeight)
        let headerPath = UIBezierPath(
            roundedRect: headerRect,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: 8, height: 8)
        )
        accentColor.withAlphaComponent(0.10).setFill()
        headerPath.fill()

        let colDateX = containerRect.minX + 10
        let colDateW: CGFloat = 82
        let colReadingX = colDateX + colDateW + 8
        let colReadingW: CGFloat = 96
        let colSourceX = colReadingX + colReadingW + 8
        let colSourceW: CGFloat = 92
        let colNoteX = colSourceX + colSourceW + 8
        let colNoteW = containerRect.maxX - 10 - colNoteX

        drawText(
            L10n.string("service.detail.field.date", language: snapshot.language, bundle: bundle),
            in: CGRect(x: colDateX, y: headerRect.minY + 4, width: colDateW, height: 11),
            font: .systemFont(ofSize: 7.5, weight: .bold),
            color: Palette.textSecondary
        )
        drawText(
            L10n.string("pdf.odometer.col.reading", language: snapshot.language, bundle: bundle),
            in: CGRect(x: colReadingX, y: headerRect.minY + 4, width: colReadingW, height: 11),
            font: .systemFont(ofSize: 7.5, weight: .bold),
            color: Palette.textSecondary
        )
        drawText(
            L10n.string("pdf.odometer.col.source", language: snapshot.language, bundle: bundle),
            in: CGRect(x: colSourceX, y: headerRect.minY + 4, width: colSourceW, height: 11),
            font: .systemFont(ofSize: 7.5, weight: .bold),
            color: Palette.textSecondary
        )
        drawText(
            L10n.string("service.detail.section.notes", language: snapshot.language, bundle: bundle),
            in: CGRect(x: colNoteX, y: headerRect.minY + 4, width: colNoteW, height: 11),
            font: .systemFont(ofSize: 7.5, weight: .bold),
            color: Palette.textSecondary
        )

        var rowY = headerRect.maxY
        for (index, entry) in displayed.enumerated() {
            if !index.isMultiple(of: 2) {
                Palette.zebraFill.setFill()
                context.fill(CGRect(x: containerRect.minX + 1, y: rowY, width: containerRect.width - 2, height: rowHeight))
            }

            let dateText = formattedDate(entry.date, language: snapshot.language, style: .numeric)
            let readingText = OverstintFormatters.counter(
                entry.value,
                unit: snapshot.usageUnit,
                language: snapshot.language,
                bundle: bundle
            )
            let sourceText = odometerSourceText(
                entry.source,
                language: snapshot.language,
                bundle: bundle
            )
            let noteText = entry.note ?? "—"

            drawText(
                dateText,
                in: CGRect(x: colDateX, y: rowY + 2.5, width: colDateW, height: 11),
                font: .systemFont(ofSize: 8, weight: .regular),
                color: Palette.textSecondary,
                lineBreakMode: .byTruncatingTail
            )
            drawText(
                readingText,
                in: CGRect(x: colReadingX, y: rowY + 2.5, width: colReadingW, height: 11),
                font: .systemFont(ofSize: 8, weight: .semibold),
                color: Palette.textPrimary,
                lineBreakMode: .byTruncatingTail
            )
            drawText(
                sourceText,
                in: CGRect(x: colSourceX, y: rowY + 2.5, width: colSourceW, height: 11),
                font: .systemFont(ofSize: 8, weight: .regular),
                color: Palette.textSecondary,
                lineBreakMode: .byTruncatingTail
            )
            drawText(
                noteText,
                in: CGRect(x: colNoteX, y: rowY + 2.5, width: colNoteW, height: 11),
                font: .systemFont(ofSize: 8, weight: .regular),
                color: Palette.textMuted,
                lineBreakMode: .byTruncatingTail
            )

            rowY += rowHeight
        }

        if chronological.count > displayed.count {
            let overflowNote = L10n.format(
                "pdf.dossier.odometer_overflow",
                language: snapshot.language,
                bundle: bundle,
                Int64(displayed.count),
                Int64(chronological.count)
            )
            drawText(
                overflowNote,
                in: CGRect(x: containerRect.minX + 10, y: rowY + 2, width: containerRect.width - 20, height: 11),
                font: .italicSystemFont(ofSize: 7.5),
                color: Palette.textMuted,
                lineBreakMode: .byTruncatingTail
            )
        }

        return containerRect.maxY
    }

    private nonisolated static func drawWarrantySummarySection(
        startY: CGFloat,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) {
        var cursorY = startY
        let title = L10n.string("pdf.dossier.warranty_title", language: snapshot.language, bundle: bundle)
        drawText(
            title,
            in: CGRect(x: Layout.margin, y: cursorY, width: 310, height: 16),
            font: .systemFont(ofSize: 11, weight: .bold),
            color: Palette.textPrimary,
            lineBreakMode: .byTruncatingTail
        )

        if snapshot.totalWarrantyCoveredValue > 0 {
            let coveredText = L10n.format(
                "pdf.dossier.warranty_covered_total",
                language: snapshot.language,
                bundle: bundle,
                formattedCurrency(snapshot.totalWarrantyCoveredValue, snapshot: snapshot)
            )
            drawText(
                coveredText,
                in: CGRect(x: Layout.margin + 312, y: cursorY + 2, width: Layout.contentWidth - 312, height: 13),
                font: .systemFont(ofSize: 8, weight: .semibold),
                color: UIColor(red: 0.06, green: 0.52, blue: 0.56, alpha: 1.0),
                alignment: .right,
                lineBreakMode: .byTruncatingTail
            )
        }

        cursorY += 20

        let sortedWarranties = snapshot.warrantyInterventions.sorted { $0.date > $1.date }
        guard !sortedWarranties.isEmpty else {
            let emptyRect = CGRect(x: Layout.margin, y: cursorY, width: Layout.contentWidth, height: 32)
            drawRoundedCard(rect: emptyRect, cornerRadius: 8, fillColor: Palette.cardFill, strokeColor: Palette.border)
            drawText(
                L10n.string("pdf.dossier.no_warranty", language: snapshot.language, bundle: bundle),
                in: CGRect(x: emptyRect.minX + 12, y: emptyRect.minY + 9, width: emptyRect.width - 24, height: 14),
                font: .systemFont(ofSize: 9, weight: .regular),
                color: Palette.textSecondary
            )
            return
        }

        let availableHeight = Layout.maxContentY - cursorY
        let rowHeight: CGFloat = 28
        let overflowNoteSpace: CGFloat = 15
        var maxRows = max(1, Int(floor((availableHeight - 4) / rowHeight)))
        if sortedWarranties.count > maxRows {
            maxRows = max(1, Int(floor((availableHeight - overflowNoteSpace - 4) / rowHeight)))
        }

        let displayed = Array(sortedWarranties.prefix(maxRows))
        let hasOverflow = sortedWarranties.count > displayed.count
        let boxHeight = CGFloat(displayed.count) * rowHeight + (hasOverflow ? overflowNoteSpace : 0) + 4
        let boxRect = CGRect(
            x: Layout.margin,
            y: cursorY,
            width: Layout.contentWidth,
            height: min(availableHeight, boxHeight)
        )
        drawRoundedCard(rect: boxRect, cornerRadius: 8, fillColor: Palette.cardFill, strokeColor: Palette.border)

        var itemY = boxRect.minY + 2
        for (index, item) in displayed.enumerated() {
            if index > 0 {
                drawHorizontalLine(
                    fromX: boxRect.minX + 10,
                    toX: boxRect.maxX - 10,
                    y: itemY,
                    color: Palette.divider
                )
            }

            let dateText = formattedDate(item.date, language: snapshot.language, style: .numeric)
            let counterText = OverstintFormatters.counter(
                item.counterAtService,
                unit: snapshot.usageUnit,
                language: snapshot.language,
                bundle: bundle
            )

            var metaParts: [String] = ["\(dateText) • \(counterText)"]
            if let warrantyType = item.warrantyType {
                metaParts.append(L10n.string(warrantyType.localizationKey, language: snapshot.language, bundle: bundle))
            }
            if let claimNumber = item.claimNumber, !claimNumber.isEmpty {
                let claimLabel = L10n.string("service.detail.field.claim_number", language: snapshot.language, bundle: bundle)
                metaParts.append("\(claimLabel): \(claimNumber)")
            }

            let hasCoveredValue = (item.coveredValueEstimate ?? 0) > 0
            drawText(
                item.title,
                in: CGRect(
                    x: boxRect.minX + 10,
                    y: itemY + 3,
                    width: hasCoveredValue ? boxRect.width - 120 : boxRect.width - 20,
                    height: 12
                ),
                font: .systemFont(ofSize: 8.5, weight: .semibold),
                color: Palette.textPrimary,
                lineBreakMode: .byTruncatingTail
            )

            if let coveredValue = item.coveredValueEstimate, coveredValue > 0 {
                drawText(
                    formattedCurrency(coveredValue, snapshot: snapshot),
                    in: CGRect(x: boxRect.maxX - 108, y: itemY + 3, width: 98, height: 12),
                    font: .systemFont(ofSize: 8.5, weight: .bold),
                    color: accentColor,
                    alignment: .right,
                    lineBreakMode: .byTruncatingTail
                )
            }

            drawText(
                metaParts.joined(separator: " • "),
                in: CGRect(x: boxRect.minX + 10, y: itemY + 15, width: boxRect.width - 20, height: 11),
                font: .systemFont(ofSize: 7.5, weight: .regular),
                color: Palette.textSecondary,
                lineBreakMode: .byTruncatingTail
            )

            itemY += rowHeight
        }

        if hasOverflow {
            let overflowNote = L10n.format(
                "pdf.dossier.warranty_overflow",
                language: snapshot.language,
                bundle: bundle,
                Int64(displayed.count),
                Int64(sortedWarranties.count)
            )
            drawText(
                overflowNote,
                in: CGRect(x: boxRect.minX + 10, y: itemY + 2, width: boxRect.width - 20, height: 11),
                font: .italicSystemFont(ofSize: 7.5),
                color: Palette.textMuted,
                lineBreakMode: .byTruncatingTail
            )
        }
    }

    // MARK: - Page 2+: Full Service Logbook Table

    private nonisolated static func drawServiceLogbookPages(
        context: UIGraphicsPDFRendererContext,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) {
        var currentPage = 2
        context.beginPage()
        fillWhiteBackground(in: context)

        var cursorY = drawLogbookHeaderAndColumnBar(
            context: context,
            isContinuation: false,
            snapshot: snapshot,
            accentColor: accentColor,
            bundle: bundle
        )
        let tableTopY = cursorY

        let sortedRecords = snapshot.serviceRecords.sorted { $0.date > $1.date }
        guard !sortedRecords.isEmpty else {
            let emptyCard = CGRect(x: Layout.margin, y: cursorY + 12, width: Layout.contentWidth, height: 52)
            drawRoundedCard(rect: emptyCard, cornerRadius: 10, fillColor: Palette.cardFill, strokeColor: Palette.border)
            drawText(
                L10n.string("pdf.logbook.empty", language: snapshot.language, bundle: bundle),
                in: CGRect(x: emptyCard.minX + 16, y: emptyCard.minY + 18, width: emptyCard.width - 32, height: 16),
                font: .systemFont(ofSize: 10, weight: .medium),
                color: Palette.textSecondary,
                alignment: .center
            )
            drawFooter(pageNumber: currentPage, snapshot: snapshot, bundle: bundle)
            return
        }

        for (index, record) in sortedRecords.enumerated() {
            let rowContent = prepareLogbookRowContent(
                record: record,
                snapshot: snapshot,
                accentColor: accentColor,
                bundle: bundle
            )

            let measureSize = { (attributed: NSAttributedString, width: CGFloat) -> CGFloat in
                let bounds = attributed.boundingRect(
                    with: CGSize(width: width, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
                return ceil(bounds.height)
            }

            let maxCellHeight = max(
                measureSize(rowContent.dateText, Layout.dateWidth),
                measureSize(rowContent.counterText, Layout.counterWidth),
                measureSize(rowContent.categoryText, Layout.categoryWidth),
                measureSize(rowContent.detailsText, Layout.detailsWidth),
                measureSize(rowContent.performerText, Layout.performerWidth),
                measureSize(rowContent.costText, Layout.costWidth)
            )
            let rowHeight = max(26, maxCellHeight + 14)

            if cursorY > tableTopY && cursorY + rowHeight > Layout.maxContentY {
                drawFooter(pageNumber: currentPage, snapshot: snapshot, bundle: bundle)
                currentPage += 1
                context.beginPage()
                fillWhiteBackground(in: context)
                cursorY = drawLogbookHeaderAndColumnBar(
                    context: context,
                    isContinuation: true,
                    snapshot: snapshot,
                    accentColor: accentColor,
                    bundle: bundle
                )
            }

            let rowRect = CGRect(x: Layout.margin, y: cursorY, width: Layout.contentWidth, height: rowHeight)
            if !index.isMultiple(of: 2) {
                Palette.zebraFill.setFill()
                context.fill(rowRect)
            }

            let textTopY = cursorY + 7
            let drawHeight = rowHeight - 12
            let drawOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

            rowContent.dateText.draw(
                with: CGRect(x: Layout.dateX, y: textTopY, width: Layout.dateWidth, height: drawHeight),
                options: drawOptions,
                context: nil
            )
            rowContent.counterText.draw(
                with: CGRect(x: Layout.counterX, y: textTopY, width: Layout.counterWidth, height: drawHeight),
                options: drawOptions,
                context: nil
            )
            rowContent.categoryText.draw(
                with: CGRect(x: Layout.categoryX, y: textTopY, width: Layout.categoryWidth, height: drawHeight),
                options: drawOptions,
                context: nil
            )
            rowContent.detailsText.draw(
                with: CGRect(x: Layout.detailsX, y: textTopY, width: Layout.detailsWidth, height: drawHeight),
                options: drawOptions,
                context: nil
            )
            rowContent.performerText.draw(
                with: CGRect(x: Layout.performerX, y: textTopY, width: Layout.performerWidth, height: drawHeight),
                options: drawOptions,
                context: nil
            )
            rowContent.costText.draw(
                with: CGRect(x: Layout.costX, y: textTopY, width: Layout.costWidth, height: drawHeight),
                options: drawOptions,
                context: nil
            )

            drawHorizontalLine(
                fromX: Layout.margin,
                toX: Layout.margin + Layout.contentWidth,
                y: rowRect.maxY,
                color: Palette.divider
            )
            cursorY += rowHeight
        }

        drawFooter(pageNumber: currentPage, snapshot: snapshot, bundle: bundle)
    }

    private nonisolated static func drawLogbookHeaderAndColumnBar(
        context: UIGraphicsPDFRendererContext,
        isContinuation: Bool,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) -> CGFloat {
        let heading = isContinuation
            ? L10n.string("pdf.logbook.continued", language: snapshot.language, bundle: bundle)
            : L10n.string("pdf.logbook.title", language: snapshot.language, bundle: bundle)

        drawText(
            heading,
            in: CGRect(x: Layout.margin, y: Layout.margin, width: 320, height: 20),
            font: .systemFont(ofSize: 15, weight: .bold),
            color: Palette.textPrimary,
            lineBreakMode: .byTruncatingTail
        )

        let counterText = OverstintFormatters.counter(
            snapshot.currentCounter,
            unit: snapshot.usageUnit,
            language: snapshot.language,
            bundle: bundle
        )
        drawText(
            "\(snapshot.vehicleName) • \(counterText)",
            in: CGRect(x: Layout.margin + 324, y: Layout.margin + 4, width: Layout.contentWidth - 324, height: 14),
            font: .systemFont(ofSize: 8.5, weight: .medium),
            color: Palette.textMuted,
            alignment: .right,
            lineBreakMode: .byTruncatingTail
        )

        let headerY = Layout.margin + 26
        let headerHeight: CGFloat = 26
        let headerRect = CGRect(x: Layout.margin, y: headerY, width: Layout.contentWidth, height: headerHeight)
        accentColor.withAlphaComponent(0.10).setFill()
        context.fill(headerRect)
        drawHorizontalLine(
            fromX: Layout.margin,
            toX: Layout.margin + Layout.contentWidth,
            y: headerRect.maxY,
            color: accentColor.withAlphaComponent(0.40),
            lineWidth: 1.0
        )

        let colFont = UIFont.systemFont(ofSize: 7.5, weight: .bold)
        let colTextY = headerRect.minY + 4
        let colTextHeight: CGFloat = 18

        drawText(
            L10n.string("pdf.logbook.col.date", language: snapshot.language, bundle: bundle),
            in: CGRect(x: Layout.dateX, y: colTextY, width: Layout.dateWidth, height: colTextHeight),
            font: colFont,
            color: Palette.textPrimary
        )
        drawText(
            L10n.string("pdf.logbook.col.counter", language: snapshot.language, bundle: bundle),
            in: CGRect(x: Layout.counterX, y: colTextY, width: Layout.counterWidth, height: colTextHeight),
            font: colFont,
            color: Palette.textPrimary
        )
        drawText(
            L10n.string("pdf.logbook.col.category", language: snapshot.language, bundle: bundle),
            in: CGRect(x: Layout.categoryX, y: colTextY, width: Layout.categoryWidth, height: colTextHeight),
            font: colFont,
            color: Palette.textPrimary
        )
        drawText(
            L10n.string("pdf.logbook.col.details", language: snapshot.language, bundle: bundle),
            in: CGRect(x: Layout.detailsX, y: colTextY, width: Layout.detailsWidth, height: colTextHeight),
            font: colFont,
            color: Palette.textPrimary
        )
        drawText(
            L10n.string("pdf.logbook.col.performer", language: snapshot.language, bundle: bundle),
            in: CGRect(x: Layout.performerX, y: colTextY, width: Layout.performerWidth, height: colTextHeight),
            font: colFont,
            color: Palette.textPrimary
        )
        drawText(
            L10n.string("pdf.logbook.col.cost", language: snapshot.language, bundle: bundle),
            in: CGRect(x: Layout.costX, y: colTextY, width: Layout.costWidth, height: colTextHeight),
            font: colFont,
            color: Palette.textPrimary,
            alignment: .right
        )

        return headerRect.maxY
    }

    private struct LogbookRowContent {
        let dateText: NSAttributedString
        let counterText: NSAttributedString
        let categoryText: NSAttributedString
        let detailsText: NSAttributedString
        let performerText: NSAttributedString
        let costText: NSAttributedString
    }

    private nonisolated static func prepareLogbookRowContent(
        record: PDFServiceRecord,
        snapshot: VehicleLogbookSnapshot,
        accentColor: UIColor,
        bundle: Bundle
    ) -> LogbookRowContent {
        let wrapStyle = NSMutableParagraphStyle()
        wrapStyle.lineBreakMode = .byWordWrapping
        wrapStyle.lineSpacing = 1.5

        let rightWrapStyle = NSMutableParagraphStyle()
        rightWrapStyle.alignment = .right
        rightWrapStyle.lineBreakMode = .byWordWrapping

        let dateString = formattedDate(record.date, language: snapshot.language, style: .numeric)
        let dateAttr = NSAttributedString(
            string: dateString,
            attributes: [
                .font: UIFont.systemFont(ofSize: 8, weight: .regular),
                .foregroundColor: Palette.textSecondary,
                .paragraphStyle: wrapStyle
            ]
        )

        let counterString = OverstintFormatters.counter(
            record.counterAtService,
            unit: snapshot.usageUnit,
            language: snapshot.language,
            bundle: bundle
        )
        let counterAttr = NSAttributedString(
            string: counterString,
            attributes: [
                .font: UIFont.systemFont(ofSize: 8, weight: .medium),
                .foregroundColor: Palette.textPrimary,
                .paragraphStyle: wrapStyle
            ]
        )

        let categoryLabel = L10n.string(
            record.category.localizationKey,
            language: snapshot.language,
            bundle: bundle
        )
        let categoryColor: UIColor = switch record.category {
        case .ordinary: accentColor
        case .generalMaintenance: UIColor(red: 0.35, green: 0.34, blue: 0.84, alpha: 1.0)
        case .unexpectedRepair: UIColor(red: 0.80, green: 0.42, blue: 0.05, alpha: 1.0)
        case .warranty: UIColor(red: 0.06, green: 0.52, blue: 0.56, alpha: 1.0)
        }
        let categoryAttr = NSAttributedString(
            string: categoryLabel,
            attributes: [
                .font: UIFont.systemFont(ofSize: 8, weight: .semibold),
                .foregroundColor: categoryColor,
                .paragraphStyle: wrapStyle
            ]
        )

        // Details column: title + reset components + repair/warranty specifics + cost split + notes
        let details = NSMutableAttributedString(
            string: record.title,
            attributes: [
                .font: UIFont.systemFont(ofSize: 8.5, weight: .semibold),
                .foregroundColor: Palette.textPrimary,
                .paragraphStyle: wrapStyle
            ]
        )

        let detailLineAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 7.5, weight: .regular),
            .foregroundColor: Palette.textSecondary,
            .paragraphStyle: wrapStyle
        ]

        if !record.resetComponentNames.isEmpty {
            let resetHeading = L10n.string(
                "service.detail.section.components_reset",
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(resetHeading): \(record.resetComponentNames.joined(separator: ", "))",
                attributes: detailLineAttrs
            ))
        }

        if !record.checkedComponentNames.isEmpty {
            let checkedHeading = L10n.string(
                "pdf.logbook.checked_components",
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(checkedHeading): \(record.checkedComponentNames.joined(separator: ", "))",
                attributes: detailLineAttrs
            ))
        }

        if let symptom = record.symptomDescription, !symptom.isEmpty {
            let symptomLabel = L10n.string(
                "service.detail.field.symptom",
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(symptomLabel): \(symptom)",
                attributes: detailLineAttrs
            ))
        }

        if let downtimeDays = record.downtimeDays, downtimeDays > 0 {
            let downtimeLabel = L10n.string(
                "service.detail.field.downtime",
                language: snapshot.language,
                bundle: bundle
            )
            let daysText = L10n.format(
                "service.downtime_days_format",
                language: snapshot.language,
                bundle: bundle,
                Int64(downtimeDays)
            )
            details.append(NSAttributedString(
                string: "\n\(downtimeLabel): \(daysText)",
                attributes: detailLineAttrs
            ))
        }

        if let warrantyType = record.warrantyType {
            let typeLabel = L10n.string(
                "service.detail.field.warranty_type",
                language: snapshot.language,
                bundle: bundle
            )
            let typeValue = L10n.string(
                warrantyType.localizationKey,
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(typeLabel): \(typeValue)",
                attributes: detailLineAttrs
            ))
        }

        if let claimNumber = record.claimNumber, !claimNumber.isEmpty {
            let claimLabel = L10n.string(
                "service.detail.field.claim_number",
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(claimLabel): \(claimNumber)",
                attributes: detailLineAttrs
            ))
        }

        if let covered = record.coveredValueEstimate, covered > 0 {
            let coveredLabel = L10n.string(
                "service.detail.field.covered_value",
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(coveredLabel): \(formattedCurrency(covered, snapshot: snapshot))",
                attributes: detailLineAttrs
            ))
        }

        if record.partsCost > 0 || record.laborCost > 0 {
            let partsLabel = L10n.string("service.add.field.parts_cost", language: snapshot.language, bundle: bundle)
            let laborLabel = L10n.string("service.add.field.labor_cost", language: snapshot.language, bundle: bundle)
            let partsValue = formattedCurrency(record.partsCost, snapshot: snapshot)
            let laborValue = formattedCurrency(record.laborCost, snapshot: snapshot)
            details.append(NSAttributedString(
                string: "\n\(partsLabel): \(partsValue) • \(laborLabel): \(laborValue)",
                attributes: detailLineAttrs
            ))
        }

        if let notes = record.notes, !notes.isEmpty {
            let notesLabel = L10n.string(
                "service.detail.section.notes",
                language: snapshot.language,
                bundle: bundle
            )
            details.append(NSAttributedString(
                string: "\n\(notesLabel): \(notes)",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 7.5, weight: .regular),
                    .foregroundColor: Palette.textMuted,
                    .paragraphStyle: wrapStyle
                ]
            ))
        }

        let performerString = L10n.string(
            record.performedBy.localizationKey,
            language: snapshot.language,
            bundle: bundle
        )
        let performerAttr = NSMutableAttributedString(
            string: performerString,
            attributes: [
                .font: UIFont.systemFont(ofSize: 8, weight: .medium),
                .foregroundColor: Palette.textPrimary,
                .paragraphStyle: wrapStyle
            ]
        )
        if let workshopName = record.workshopName, !workshopName.isEmpty {
            performerAttr.append(NSAttributedString(
                string: "\n\(workshopName)",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 7.5, weight: .regular),
                    .foregroundColor: Palette.textSecondary,
                    .paragraphStyle: wrapStyle
                ]
            ))
        }

        let costString = formattedCurrency(record.totalCost, snapshot: snapshot)
        let costAttr = NSAttributedString(
            string: costString,
            attributes: [
                .font: UIFont.systemFont(ofSize: 8.5, weight: .semibold),
                .foregroundColor: Palette.textPrimary,
                .paragraphStyle: rightWrapStyle
            ]
        )

        return LogbookRowContent(
            dateText: dateAttr,
            counterText: counterAttr,
            categoryText: categoryAttr,
            detailsText: details,
            performerText: performerAttr,
            costText: costAttr
        )
    }

    // MARK: - Drawing & Formatting Helpers

    private nonisolated static func fillWhiteBackground(in context: UIGraphicsPDFRendererContext) {
        UIColor.white.setFill()
        context.fill(Layout.pageRect)
    }

    private nonisolated static func drawFooter(
        pageNumber: Int,
        snapshot: VehicleLogbookSnapshot,
        bundle: Bundle
    ) {
        drawHorizontalLine(
            fromX: Layout.margin,
            toX: Layout.margin + Layout.contentWidth,
            y: Layout.footerDividerY,
            color: Palette.divider
        )

        drawText(
            "Overstint",
            in: CGRect(x: Layout.margin, y: Layout.footerTextY, width: 200, height: 14),
            font: .systemFont(ofSize: 8, weight: .semibold),
            color: Palette.textMuted
        )

        let pageText = L10n.format(
            "pdf.footer.page",
            language: snapshot.language,
            bundle: bundle,
            Int64(pageNumber)
        )
        drawText(
            pageText,
            in: CGRect(x: Layout.margin + Layout.contentWidth - 150, y: Layout.footerTextY, width: 150, height: 14),
            font: .systemFont(ofSize: 8, weight: .medium),
            color: Palette.textMuted,
            alignment: .right
        )
    }

    private nonisolated static func drawSpecItem(
        label: String,
        value: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        valueHeight: CGFloat = 14,
        maxLines: Int = 1
    ) {
        drawText(
            label,
            in: CGRect(x: x, y: y, width: width, height: 11),
            font: .systemFont(ofSize: 7.5, weight: .semibold),
            color: Palette.textMuted,
            lineBreakMode: .byTruncatingTail
        )
        drawText(
            value,
            in: CGRect(x: x, y: y + 11, width: width, height: valueHeight),
            font: .systemFont(ofSize: 9, weight: .semibold),
            color: Palette.textPrimary,
            lineBreakMode: maxLines > 1 ? .byWordWrapping : .byTruncatingTail
        )
    }

    private nonisolated static func drawRoundedCard(
        rect: CGRect,
        cornerRadius: CGFloat,
        fillColor: UIColor,
        strokeColor: UIColor
    ) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
        fillColor.setFill()
        path.fill()
        strokeColor.setStroke()
        path.lineWidth = 0.75
        path.stroke()
    }

    private nonisolated static func drawHorizontalLine(
        fromX: CGFloat,
        toX: CGFloat,
        y: CGFloat,
        color: UIColor,
        lineWidth: CGFloat = 0.5
    ) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: fromX, y: y))
        path.addLine(to: CGPoint(x: toX, y: y))
        color.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }

    private nonisolated static func drawText(
        _ string: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byWordWrapping
    ) {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = lineBreakMode

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]
        NSAttributedString(string: string, attributes: attributes).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
            context: nil
        )
    }

    private nonisolated static func buildVehicleSubtitle(
        snapshot: VehicleLogbookSnapshot,
        bundle: Bundle
    ) -> String {
        let makeModel = [snapshot.brand, snapshot.model]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let typeText = L10n.string(
            snapshot.vehicleType.localizationKey,
            language: snapshot.language,
            bundle: bundle
        )

        if makeModel.isEmpty {
            return "\(snapshot.year) • \(typeText)"
        }
        return "\(makeModel) (\(snapshot.year)) • \(typeText)"
    }

    private nonisolated static func monogramInitials(for snapshot: VehicleLogbookSnapshot) -> String {
        let source = [snapshot.brand, snapshot.model, snapshot.vehicleName]
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap(\.first)
        let letters = String(source.prefix(2)).uppercased()
        return letters.isEmpty ? "V" : letters
    }

    private nonisolated static func aspectFitRect(for size: CGSize, inside bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let targetWidth = size.width * scale
        let targetHeight = size.height * scale
        return CGRect(
            x: bounds.midX - targetWidth / 2,
            y: bounds.midY - targetHeight / 2,
            width: targetWidth,
            height: targetHeight
        )
    }

    private nonisolated static func odometerSourceText(
        _ source: CounterLogSource,
        language: AppLanguage,
        bundle: Bundle
    ) -> String {
        switch source {
        case .manual:
            L10n.string("pdf.odometer.source.manual", language: language, bundle: bundle)
        case .serviceLog:
            L10n.string("pdf.odometer.source.service_log", language: language, bundle: bundle)
        case .trackDay:
            L10n.string("pdf.odometer.source.track_day", language: language, bundle: bundle)
        }
    }

    private nonisolated static func formattedCurrency(
        _ amount: Double,
        snapshot: VehicleLogbookSnapshot
    ) -> String {
        OverstintFormatters.currency(
            amount,
            currencyCode: snapshot.currencyCode,
            locale: L10n.displayLocale(for: snapshot.language)
        )
    }

    private nonisolated static func formattedDate(
        _ date: Date,
        language: AppLanguage,
        style: Date.FormatStyle.DateStyle
    ) -> String {
        date.formatted(
            Date.FormatStyle(date: style, time: .omitted)
                .locale(L10n.displayLocale(for: language))
        )
    }

    private nonisolated static func uiColor(fromHex rawHex: String) -> UIColor {
        var sanitized = rawHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if sanitized.hasPrefix("#") {
            sanitized.removeFirst()
        }

        guard sanitized.count == 6 || sanitized.count == 8,
              let value = UInt64(sanitized, radix: 16)
        else {
            return UIColor(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0, alpha: 1.0)
        }

        if sanitized.count == 6 {
            let r = CGFloat((value & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((value & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(value & 0x0000FF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        } else {
            let r = CGFloat((value & 0xFF000000) >> 24) / 255.0
            let g = CGFloat((value & 0x00FF0000) >> 16) / 255.0
            let b = CGFloat((value & 0x0000FF00) >> 8) / 255.0
            let a = CGFloat(value & 0x000000FF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: a)
        }
    }

    private nonisolated static func sanitizedFileComponent(from vehicleName: String) -> String {
        let mapped = vehicleName.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : "-"
        }
        let collapsed = String(mapped)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return collapsed.isEmpty ? "Vehicle" : collapsed
    }
}
