import Foundation
import SwiftData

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
        self.notifyDaysBefore = notifyDaysBefore
        self.notes = notes
    }
}
