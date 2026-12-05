import Foundation
import SwiftData

/// Historical snapshot of a previously attached deadline document (insurance, road tax, or inspection)
/// preserved when the user renews/replaces the current certificate.
struct ArchivedDeadlineDocument: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var documentPath: String
    var expiryDate: Date
    var cost: Double?
    var archivedAt: Date

    init(
        id: UUID = UUID(),
        documentPath: String,
        expiryDate: Date,
        cost: Double? = nil,
        archivedAt: Date = .now
    ) {
        self.id = id
        self.documentPath = documentPath
        self.expiryDate = expiryDate
        self.cost = cost
        self.archivedAt = archivedAt
    }
}

/// Administrative, legal, or warranty deadline associated with a vehicle.
@Model final class DocumentDeadline {
    var id: UUID
    var vehicle: Vehicle?
    var kind: DeadlineKind
    var title: String
    var expiryDate: Date
    var counterLimit: Double?
    var recurrenceMonths: Int?
    var estimatedCost: Double?

    // Insurance policy suspension tracking
    var isSuspended: Bool = false
    var suspendedAt: Date?
    var totalSuspendedDays: Int = 0

    var policyOrContractNumber: String?
    var providerName: String?
    var documentAttachmentPath: String? = nil
    var archivedDocuments: [ArchivedDeadlineDocument] = []
    var notifyDaysBefore: [Int] = [30, 7]
    var notes: String?

    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        kind: DeadlineKind,
        title: String,
        expiryDate: Date,
        counterLimit: Double? = nil,
        recurrenceMonths: Int? = nil,
        estimatedCost: Double? = nil,
        isSuspended: Bool = false,
        suspendedAt: Date? = nil,
        totalSuspendedDays: Int = 0,
        policyOrContractNumber: String? = nil,
        providerName: String? = nil,
        documentAttachmentPath: String? = nil,
        archivedDocuments: [ArchivedDeadlineDocument] = [],
        notifyDaysBefore: [Int] = [30, 7],
        notes: String? = nil
    ) {
        self.id = id
        self.vehicle = vehicle
        self.kind = kind
        self.title = title
        self.expiryDate = expiryDate
        self.counterLimit = counterLimit
        self.recurrenceMonths = recurrenceMonths
        self.estimatedCost = estimatedCost
        self.isSuspended = isSuspended
        self.suspendedAt = suspendedAt
        self.totalSuspendedDays = totalSuspendedDays
        self.policyOrContractNumber = policyOrContractNumber
        self.providerName = providerName
        self.documentAttachmentPath = documentAttachmentPath
        self.archivedDocuments = archivedDocuments
        self.notifyDaysBefore = notifyDaysBefore
        self.notes = notes
    }

    /// Archives the current attached document (along with its expiry date and cost)
    /// before replacing it with a newly uploaded renewal document.
    func archiveCurrentDocumentIfPresent() {
        guard let currentPath = documentAttachmentPath, !currentPath.isEmpty else { return }
        let entry = ArchivedDeadlineDocument(
            documentPath: currentPath,
            expiryDate: expiryDate,
            cost: estimatedCost,
            archivedAt: .now
        )
        archivedDocuments.insert(entry, at: 0)
    }
}
