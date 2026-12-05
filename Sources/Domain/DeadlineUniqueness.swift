import Foundation
import SwiftData

/// Inspection, insurance and road tax are single-entry kinds: at most one per vehicle.
/// Warranties and custom deadlines may repeat.
enum DeadlineUniqueness {
    static let singleEntryKinds: [DeadlineKind] = [.revisione, .assicurazione, .bollo]

    static func isSingleEntry(_ kind: DeadlineKind) -> Bool {
        singleEntryKinds.contains(kind)
    }

    /// Order used to choose the entry that stays: latest expiry, then the one with a document,
    /// then the lowest id string (deterministic).
    static func isPreferred(_ lhs: DocumentDeadline, over rhs: DocumentDeadline) -> Bool {
        if lhs.expiryDate != rhs.expiryDate {
            return lhs.expiryDate > rhs.expiryDate
        }
        let lhsHasDocument = !(lhs.documentAttachmentPath ?? "").isEmpty
        let rhsHasDocument = !(rhs.documentAttachmentPath ?? "").isEmpty
        if lhsHasDocument != rhsHasDocument {
            return lhsHasDocument
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// The vehicle's entry of a single-entry `kind` (the preferred one if duplicates still exist),
    /// ignoring `excludingID`. Always nil for warranty and custom kinds.
    static func existingEntry(
        of kind: DeadlineKind,
        in deadlines: [DocumentDeadline],
        excludingID: UUID? = nil
    ) -> DocumentDeadline? {
        guard isSingleEntry(kind) else { return nil }
        return deadlines
            .filter { $0.kind == kind && $0.id != excludingID }
            .sorted { isPreferred($0, over: $1) }
            .first
    }

    /// Moves what is worth keeping from `duplicate` onto `survivor`. Does not delete `duplicate`
    /// and never touches files: moved documents stay referenced by `survivor`.
    static func absorb(
        _ duplicate: DocumentDeadline,
        into survivor: DocumentDeadline,
        mergeNote: (DocumentDeadline) -> String
    ) {
        var knownPaths = Set(survivor.archivedDocuments.map(\.documentPath))
        if let current = survivor.documentAttachmentPath, !current.isEmpty {
            knownPaths.insert(current)
        }

        if let path = duplicate.documentAttachmentPath, !path.isEmpty {
            if !knownPaths.contains(path) {
                survivor.archivedDocuments.append(
                    ArchivedDeadlineDocument(
                        documentPath: path,
                        expiryDate: duplicate.expiryDate,
                        cost: duplicate.estimatedCost
                    )
                )
                knownPaths.insert(path)
            }
        } else if let cost = duplicate.estimatedCost, cost.isFinite, cost > 0 {
            appendNote(mergeNote(duplicate), to: survivor)
        }

        for archived in duplicate.archivedDocuments
        where !archived.documentPath.isEmpty && !knownPaths.contains(archived.documentPath) {
            survivor.archivedDocuments.append(archived)
            knownPaths.insert(archived.documentPath)
        }
        survivor.archivedDocuments.sort { $0.expiryDate > $1.expiryDate }

        if let notes = duplicate.notes {
            appendNote(notes, to: survivor)
        }
        if (survivor.providerName ?? "").isEmpty, let provider = duplicate.providerName, !provider.isEmpty {
            survivor.providerName = provider
        }
        if (survivor.policyOrContractNumber ?? "").isEmpty,
           let number = duplicate.policyOrContractNumber, !number.isEmpty {
            survivor.policyOrContractNumber = number
        }
    }

    /// Merges duplicate single-entry deadlines of `vehicle`: the preferred entry stays, the others are
    /// absorbed and deleted one instance at a time. Returns the number of deleted entries. Does not save.
    @MainActor
    @discardableResult
    static func mergeDuplicates(
        in vehicle: Vehicle,
        context: ModelContext,
        mergeNote: (DocumentDeadline) -> String
    ) -> Int {
        var removed = 0
        for kind in singleEntryKinds {
            let entries = vehicle.deadlines
                .filter { $0.kind == kind }
                .sorted { isPreferred($0, over: $1) }
            guard entries.count > 1, let survivor = entries.first else { continue }
            for duplicate in entries.dropFirst() {
                absorb(duplicate, into: survivor, mergeNote: mergeNote)
                vehicle.deadlines.removeAll { $0.id == duplicate.id }
                context.delete(duplicate)
                removed += 1
            }
        }
        return removed
    }

    /// Merges duplicates of every vehicle and saves only when something changed (rollback on failure).
    /// Idempotent: a second run finds nothing and returns 0.
    @MainActor
    @discardableResult
    static func mergeAllDuplicates(
        in context: ModelContext,
        mergeNote: (DocumentDeadline) -> String
    ) throws -> Int {
        let vehicles = try context.fetch(FetchDescriptor<Vehicle>())
        var removed = 0
        for vehicle in vehicles {
            removed += mergeDuplicates(in: vehicle, context: context, mergeNote: mergeNote)
        }
        guard removed > 0 else { return 0 }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return removed
    }

    private static func appendNote(_ line: String, to deadline: DocumentDeadline) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let existing = deadline.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if existing.isEmpty {
            deadline.notes = trimmed
        } else if !existing.contains(trimmed) {
            deadline.notes = existing + "\n" + trimmed
        }
    }
}
