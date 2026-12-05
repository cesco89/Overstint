import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("DeadlineUniqueness")
struct DeadlineUniquenessTests {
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

    @Test("only inspection, insurance and road tax are single-entry")
    func singleEntryKinds() {
        #expect(DeadlineUniqueness.isSingleEntry(.revisione))
        #expect(DeadlineUniqueness.isSingleEntry(.assicurazione))
        #expect(DeadlineUniqueness.isSingleEntry(.bollo))
        #expect(!DeadlineUniqueness.isSingleEntry(.warrantyManufacturer))
        #expect(!DeadlineUniqueness.isSingleEntry(.warrantyExtended))
        #expect(!DeadlineUniqueness.isSingleEntry(.custom))
    }

    @Test("existingEntry picks the latest expiry, honours the exclusion, ignores multi-entry kinds")
    func existingEntryRule() throws {
        let date2024 = try Self.makeDate(year: 2024, month: 10, day: 31)
        let date2026 = try Self.makeDate(year: 2026, month: 10, day: 31)
        let date2027 = try Self.makeDate(year: 2027, month: 1, day: 31)
        let older = DocumentDeadline(kind: .revisione, title: "Inspection A", expiryDate: date2024)
        let newer = DocumentDeadline(kind: .revisione, title: "Inspection B", expiryDate: date2026)
        let warranty = DocumentDeadline(kind: .warrantyManufacturer, title: "Warranty", expiryDate: date2027)
        let all = [older, newer, warranty]

        #expect(DeadlineUniqueness.existingEntry(of: .revisione, in: all)?.id == newer.id)
        #expect(DeadlineUniqueness.existingEntry(of: .revisione, in: all, excludingID: newer.id)?.id == older.id)
        #expect(DeadlineUniqueness.existingEntry(of: .bollo, in: all) == nil)
        #expect(DeadlineUniqueness.existingEntry(of: .warrantyManufacturer, in: all) == nil)

        let sameDay = try Self.makeDate(year: 2026, month: 9, day: 30)
        let withoutDocument = DocumentDeadline(kind: .bollo, title: "Road Tax A", expiryDate: sameDay)
        let withDocument = DocumentDeadline(kind: .bollo, title: "Road Tax B", expiryDate: sameDay, documentAttachmentPath: "documents/synthetic-road-tax.pdf")
        #expect(DeadlineUniqueness.existingEntry(of: .bollo, in: [withoutDocument, withDocument])?.id == withDocument.id)
    }

    @MainActor
    @Test("merge keeps the latest entry, moves documents and costs, leaves warranties and custom alone, is idempotent")
    func mergeDuplicates() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Synthetic Car")
        context.insert(vehicle)

        let inspection2022 = try Self.makeDate(year: 2022, month: 10, day: 31)
        let inspection2024 = try Self.makeDate(year: 2024, month: 10, day: 31)
        let inspection2026 = try Self.makeDate(year: 2026, month: 10, day: 31)
        let roadTax2025 = try Self.makeDate(year: 2025, month: 9, day: 30)
        let roadTax2026 = try Self.makeDate(year: 2026, month: 9, day: 30)
        let insuranceDate = try Self.makeDate(year: 2027, month: 3, day: 31)
        let warrantyDateA = try Self.makeDate(year: 2027, month: 1, day: 31)
        let warrantyDateB = try Self.makeDate(year: 2028, month: 1, day: 31)
        let customDateA = try Self.makeDate(year: 2027, month: 5, day: 31)
        let customDateB = try Self.makeDate(year: 2027, month: 6, day: 30)

        let inspectionOld = DocumentDeadline(
            vehicle: vehicle,
            kind: .revisione,
            title: "Inspection 2024",
            expiryDate: inspection2024,
            estimatedCost: 79,
            providerName: "Synthetic Garage",
            documentAttachmentPath: "documents/synthetic-inspection-2024.pdf",
            archivedDocuments: [
                ArchivedDeadlineDocument(
                    documentPath: "documents/synthetic-inspection-2022.pdf",
                    expiryDate: inspection2022,
                    cost: 75
                )
            ]
        )
        let inspectionNew = DocumentDeadline(
            vehicle: vehicle,
            kind: .revisione,
            title: "Inspection 2026",
            expiryDate: inspection2026,
            documentAttachmentPath: "documents/synthetic-inspection-2026.pdf"
        )
        let roadTaxOld = DocumentDeadline(
            vehicle: vehicle,
            kind: .bollo,
            title: "Road Tax 2025",
            expiryDate: roadTax2025,
            estimatedCost: 200,
            notes: "Paid online"
        )
        let roadTaxNew = DocumentDeadline(
            vehicle: vehicle,
            kind: .bollo,
            title: "Road Tax 2026",
            expiryDate: roadTax2026,
            estimatedCost: 210
        )
        let insurance = DocumentDeadline(vehicle: vehicle, kind: .assicurazione, title: "Insurance", expiryDate: insuranceDate)
        let warrantyA = DocumentDeadline(vehicle: vehicle, kind: .warrantyManufacturer, title: "Warranty A", expiryDate: warrantyDateA)
        let warrantyB = DocumentDeadline(vehicle: vehicle, kind: .warrantyManufacturer, title: "Warranty B", expiryDate: warrantyDateB)
        let customA = DocumentDeadline(vehicle: vehicle, kind: .custom, title: "Custom A", expiryDate: customDateA)
        let customB = DocumentDeadline(vehicle: vehicle, kind: .custom, title: "Custom B", expiryDate: customDateB)
        let all = [inspectionOld, inspectionNew, roadTaxOld, roadTaxNew, insurance, warrantyA, warrantyB, customA, customB]
        for deadline in all {
            context.insert(deadline)
        }
        vehicle.deadlines = all
        try context.save()

        let removed = try DeadlineUniqueness.mergeAllDuplicates(in: context) { "MERGED \($0.title)" }
        #expect(removed == 2)
        let countAfterMerge = try context.fetch(FetchDescriptor<DocumentDeadline>()).count
        #expect(countAfterMerge == 7)

        let inspections = vehicle.deadlines.filter { $0.kind == .revisione }
        #expect(inspections.count == 1)
        let keptInspection = try #require(inspections.first)
        #expect(keptInspection.id == inspectionNew.id)
        #expect(keptInspection.documentAttachmentPath == "documents/synthetic-inspection-2026.pdf")
        #expect(keptInspection.archivedDocuments.map(\.documentPath) == [
            "documents/synthetic-inspection-2024.pdf",
            "documents/synthetic-inspection-2022.pdf"
        ])
        #expect(keptInspection.archivedDocuments.first?.cost == 79)
        #expect(keptInspection.providerName == "Synthetic Garage")

        let roadTaxes = vehicle.deadlines.filter { $0.kind == .bollo }
        #expect(roadTaxes.count == 1)
        let keptRoadTax = try #require(roadTaxes.first)
        #expect(keptRoadTax.id == roadTaxNew.id)
        #expect(keptRoadTax.estimatedCost == 210)
        #expect(keptRoadTax.archivedDocuments.isEmpty)
        #expect(keptRoadTax.notes == "MERGED Road Tax 2025\nPaid online")

        #expect(vehicle.deadlines.filter { $0.kind == .assicurazione }.count == 1)
        #expect(vehicle.deadlines.filter { $0.kind == .warrantyManufacturer }.count == 2)
        #expect(vehicle.deadlines.filter { $0.kind == .custom }.count == 2)

        let secondRun = try DeadlineUniqueness.mergeAllDuplicates(in: context) { "MERGED \($0.title)" }
        #expect(secondRun == 0)
        let countAfterSecondRun = try context.fetch(FetchDescriptor<DocumentDeadline>()).count
        #expect(countAfterSecondRun == 7)
        #expect(keptInspection.archivedDocuments.count == 2)
        #expect(keptRoadTax.notes == "MERGED Road Tax 2025\nPaid online")
    }
}
