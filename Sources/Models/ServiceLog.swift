import Foundation
import SwiftData

/// SwiftData model representing a 3-in-1 service logbook entry
/// (ordinary maintenance, unexpected repair, or warranty claim).
@Model
final class ServiceLog {
    var id: UUID
    var vehicle: Vehicle?
    var category: ServiceCategory
    var title: String
    var date: Date
    var counterAtService: Double
    var performedBy: PerformerType
    var workshopName: String?
    var partsCost: Double
    var laborCost: Double
    var totalCost: Double

    // Ordinary maintenance
    var resetComponentIDs: [UUID] = []
    /// Per reset component, aligned by index with `resetComponentIDs`: usage since its previous service
    /// (vehicle unit) when it was replaced. Empty for services saved before v1.0.2.
    var resetComponentUsages: [Double] = []
    /// Per reset component, aligned by index with `resetComponentIDs`: dominant wear when replaced
    /// (1.0 = 100 %). Empty for services saved before v1.0.2.
    var resetComponentWearFractions: [Double] = []
    /// Components checked (not replaced) by this entry: linked to their history, wear unchanged. Empty before v1.0.2.
    var checkedComponentIDs: [UUID] = []
    /// Aligned with `checkedComponentIDs`: usage since the last replacement at the check (vehicle unit).
    var checkedComponentUsages: [Double] = []
    /// Aligned with `checkedComponentIDs`: dominant wear at the check (1.0 = 100 %).
    var checkedComponentWearFractions: [Double] = []

    // Unexpected repair
    var symptomDescription: String?
    var downtimeDays: Int?

    // Warranty claim
    var warrantyType: WarrantyClaimType?
    var claimNumber: String?
    var coveredValueEstimate: Double?

    var notes: String?

    @Relationship(deleteRule: .cascade, inverse: \MediaAttachment.serviceLog)
    var attachments: [MediaAttachment] = []

    /// Creates a service logbook entry with computed or overridden total cost.
    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        category: ServiceCategory,
        title: String,
        date: Date = .now,
        counterAtService: Double,
        performedBy: PerformerType = .workshop,
        workshopName: String? = nil,
        partsCost: Double = 0.0,
        laborCost: Double = 0.0,
        totalCost: Double? = nil,
        resetComponentIDs: [UUID] = [],
        resetComponentUsages: [Double] = [],
        resetComponentWearFractions: [Double] = [],
        checkedComponentIDs: [UUID] = [],
        checkedComponentUsages: [Double] = [],
        checkedComponentWearFractions: [Double] = [],
        symptomDescription: String? = nil,
        downtimeDays: Int? = nil,
        warrantyType: WarrantyClaimType? = nil,
        claimNumber: String? = nil,
        coveredValueEstimate: Double? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.vehicle = vehicle
        self.category = category
        self.title = title
        self.date = date
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        if let totalCost {
            self.totalCost = totalCost
        } else if category == .warranty {
            // Warranty claims default out-of-pocket user expense to 0 unless overridden.
            self.totalCost = 0.0
        } else {
            self.totalCost = partsCost + laborCost
        }
        self.resetComponentIDs = resetComponentIDs
        self.resetComponentUsages = resetComponentUsages
        self.resetComponentWearFractions = resetComponentWearFractions
        self.checkedComponentIDs = checkedComponentIDs
        self.checkedComponentUsages = checkedComponentUsages
        self.checkedComponentWearFractions = checkedComponentWearFractions
        self.symptomDescription = symptomDescription
        self.downtimeDays = downtimeDays
        self.warrantyType = warrantyType
        self.claimNumber = claimNumber
        self.coveredValueEstimate = coveredValueEstimate
        self.notes = notes
    }
}
