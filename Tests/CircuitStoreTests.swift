import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("CircuitStore")
@MainActor
struct CircuitStoreTests {
    private static func makeContainer() throws -> ModelContainer {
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
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return container
    }

    private static func resolved(_ id: String, in context: ModelContext) throws -> ResolvedCircuit {
        let records = try CircuitStore.fetchRecords(in: context)
        let all = CircuitStore.resolvedCircuits(records: records)
        return try #require(CircuitDirectory.circuit(id: id, in: all))
    }

    private static func baseDraft(_ id: String, in context: ModelContext) throws -> CircuitDraft {
        CircuitStore.draft(for: try resolved(id, in: context), language: .it)
    }

    private static func userDraft(name: String = "Pista Test", website: String = "", lengths: [Double] = [1200, 900]) -> CircuitDraft {
        CircuitDraft(
            name: name,
            locality: "Ceprano",
            province: "FR",
            regionKey: "region.it.lazio",
            website: website,
            layouts: lengths.enumerated().map { index, length in
                CircuitLayoutDraft(id: UUID().uuidString, name: "Layout \(index + 1)", lengthMeters: length, isPreset: false)
            }
        )
    }

    private static func layoutCount(in context: ModelContext) throws -> Int {
        try context.fetch(FetchDescriptor<UserCircuitLayout>()).count
    }

    @Test("Editing Vallelunga Club stores only the change")
    func editingStoresOnlyChange() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        var draft = try Self.baseDraft("vallelunga", in: context)
        let index = try #require(draft.layouts.firstIndex { $0.id == "club" })
        draft.layouts[index].lengthMeters = 1750
        try CircuitStore.saveEdits(presetID: "vallelunga", draft: draft, in: context)
        try context.save()

        let records = try CircuitStore.fetchRecords(in: context)
        #expect(records.count == 1)
        let record = try #require(records.first)
        #expect(record.presetID == "vallelunga")
        #expect(record.name == nil)
        #expect(record.layouts.count == 1)
        #expect(record.layouts.first?.layoutID == "club")
        #expect(record.layouts.first?.lengthMeters == 1750)

        let circuit = try Self.resolved("vallelunga", in: context)
        #expect(circuit.layouts.first { $0.id == "club" }?.lengthMeters == 1750)
        #expect(circuit.layouts.first { $0.id == "full_car" }?.lengthMeters == 4085)
        #expect(circuit.isEdited)
    }

    @Test("Saving the original values stores nothing")
    func originalValuesStoreNothing() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let draft = try Self.baseDraft("vallelunga", in: context)
        try CircuitStore.saveEdits(presetID: "vallelunga", draft: draft, in: context)
        try context.save()
        #expect(try CircuitStore.fetchRecords(in: context).isEmpty)
    }

    @Test("Restore removes the edits")
    func restoreRemovesEdits() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        var draft = try Self.baseDraft("vallelunga", in: context)
        let index = try #require(draft.layouts.firstIndex { $0.id == "club" })
        draft.layouts[index].lengthMeters = 1750
        try CircuitStore.saveEdits(presetID: "vallelunga", draft: draft, in: context)
        try context.save()

        try CircuitStore.restorePreset(presetID: "vallelunga", in: context)
        try context.save()
        #expect(try CircuitStore.fetchRecords(in: context).isEmpty)
        #expect(try Self.layoutCount(in: context) == 0)
        let circuit = try Self.resolved("vallelunga", in: context)
        #expect(circuit.layouts.first { $0.id == "club" }?.lengthMeters == 1746)
        #expect(!circuit.isEdited)
    }

    @Test("Added layout on a bundled circuit")
    func addedLayoutOnBundled() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        var draft = try Self.baseDraft("monza", in: context)
        draft.layouts.append(CircuitLayoutDraft(id: UUID().uuidString, name: "Anello", lengthMeters: 4250, isPreset: false))
        try CircuitStore.saveEdits(presetID: "monza", draft: draft, in: context)
        try context.save()

        let circuit = try Self.resolved("monza", in: context)
        #expect(circuit.layouts.count == 3)
        #expect(circuit.layouts.last?.customName == "Anello")
        #expect(circuit.layouts.last?.lengthMeters == 4250)
    }

    @Test("Create, update, delete a user circuit")
    func createUpdateDeleteUserCircuit() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let record = try CircuitStore.createUserCircuit(Self.userDraft(), in: context)
        try context.save()
        let id = CircuitDirectory.userIDPrefix + record.id.uuidString

        var circuit = try Self.resolved(id, in: context)
        #expect(circuit.layouts.count == 2)
        #expect(circuit.name == "Pista Test")
        #expect(circuit.isUserCreated)

        try CircuitStore.updateUserCircuit(recordID: record.id, draft: Self.userDraft(lengths: [1250]), in: context)
        try context.save()
        circuit = try Self.resolved(id, in: context)
        #expect(circuit.layouts.count == 1)
        #expect(circuit.layouts.first?.lengthMeters == 1250)

        try CircuitStore.deleteUserCircuit(recordID: record.id, in: context)
        try context.save()
        let all = CircuitStore.resolvedCircuits(records: try CircuitStore.fetchRecords(in: context))
        #expect(CircuitDirectory.circuit(id: id, in: all) == nil)
        #expect(try Self.layoutCount(in: context) == 0)
    }

    @Test("Website on a bundled circuit")
    func websiteOnBundledCircuit() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext

        var pergusa = try Self.baseDraft("pergusa", in: context)
        pergusa.website = "https://pergusa.example.org"
        try CircuitStore.saveEdits(presetID: "pergusa", draft: pergusa, in: context)
        try context.save()
        let records = try CircuitStore.fetchRecords(in: context)
        #expect(records.count == 1)
        #expect(records.first?.website == "https://pergusa.example.org")
        let pergusaResolved = try Self.resolved("pergusa", in: context)
        #expect(pergusaResolved.websiteURL == URL(string: "https://pergusa.example.org"))
        #expect(pergusaResolved.isEdited)

        let monzaUnchanged = try Self.baseDraft("monza", in: context)
        try CircuitStore.saveEdits(presetID: "monza", draft: monzaUnchanged, in: context)
        try context.save()
        #expect(try CircuitStore.fetchRecords(in: context).count == 1)

        var monza = monzaUnchanged
        monza.website = "http://monza.example.com"
        try CircuitStore.saveEdits(presetID: "monza", draft: monza, in: context)
        try context.save()
        #expect(try CircuitStore.fetchRecords(in: context).count == 2)
        let monzaResolved = try Self.resolved("monza", in: context)
        #expect(monzaResolved.websiteURL == URL(string: "http://monza.example.com"))
        #expect(monzaResolved.bundledWebsiteURL == URL(string: "https://www.monzanet.it"))

        try CircuitStore.restorePreset(presetID: "monza", in: context)
        try context.save()
        let restored = try Self.resolved("monza", in: context)
        #expect(restored.websiteURL == URL(string: "https://www.monzanet.it"))
    }

    @Test("Website on a user circuit")
    func websiteOnUserCircuit() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let record = try CircuitStore.createUserCircuit(
            Self.userDraft(name: "Pista Web", website: "https://pista.example.it"), in: context)
        try context.save()
        let id = CircuitDirectory.userIDPrefix + record.id.uuidString
        #expect(try Self.resolved(id, in: context).websiteURL == URL(string: "https://pista.example.it"))

        try CircuitStore.updateUserCircuit(recordID: record.id, draft: Self.userDraft(name: "Pista Web", website: ""), in: context)
        try context.save()
        #expect(record.website == nil)
        #expect(try Self.resolved(id, in: context).websiteURL == nil)
    }

    @Test("Invalid drafts are rejected")
    func invalidDraftsRejected() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext

        #expect(throws: CircuitStoreError.invalidDraft([.missingName])) {
            try CircuitStore.createUserCircuit(Self.userDraft(name: "  "), in: context)
        }

        let shortDraft = Self.userDraft(lengths: [50])
        let shortID = try #require(shortDraft.layouts.first?.id)
        #expect(throws: CircuitStoreError.invalidDraft([.invalidLength(shortID)])) {
            try CircuitStore.createUserCircuit(shortDraft, in: context)
        }

        #expect(throws: CircuitStoreError.invalidDraft([.invalidWebsite])) {
            try CircuitStore.createUserCircuit(Self.userDraft(website: "www.example.com"), in: context)
        }
        #expect(try CircuitStore.fetchRecords(in: context).isEmpty)
    }

    @Test("Deleting a circuit keeps track days")
    func deletingKeepsTrackDays() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let record = try CircuitStore.createUserCircuit(Self.userDraft(), in: context)
        let id = CircuitDirectory.userIDPrefix + record.id.uuidString
        let day = TrackDay(circuitName: "Pista Test", circuitID: id, circuitLengthMeters: 1200)
        context.insert(day)
        try context.save()

        try CircuitStore.deleteUserCircuit(recordID: record.id, in: context)
        try context.save()
        #expect(day.circuitID == id)
        #expect(day.circuitName == "Pista Test")
        #expect(day.circuitLengthMeters == 1200)
    }

    @Test("A typed circuit is added to Circuits and linked (G2)")
    func typedCircuitIsAddedToDatabase() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let selection = try CircuitStore.createFromTypedCircuit(
            name: " Autodromo del Sele ",
            lengthMeters: 2500,
            layoutName: "Circuito completo",
            in: context
        )
        try context.save()

        let circuit = try Self.resolved(selection.circuitID, in: context)
        #expect(circuit.name == "Autodromo del Sele")
        #expect(circuit.isUserCreated)
        #expect(circuit.regionKey == "region.other")
        #expect(circuit.layouts.count == 1)
        let layout = try #require(circuit.layouts.first)
        #expect(layout.id == selection.layoutID)
        #expect(layout.lengthMeters == 2500)
        #expect(layout.customName == "Circuito completo")
        #expect(selection.lengthMeters == 2500)
    }

    @Test("Circuit name lookup ignores case, spaces and accents")
    func containsCircuitByName() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let bundled = CircuitStore.resolvedCircuits(records: [])
        #expect(CircuitDirectory.containsCircuit(named: "mugello", in: bundled))
        #expect(CircuitDirectory.containsCircuit(named: "  MONZA ", in: bundled))
        #expect(CircuitDirectory.containsCircuit(named: "Autodromo Nazionale Monza", in: bundled))
        #expect(!CircuitDirectory.containsCircuit(named: "Autodromo del Sele", in: bundled))
        #expect(!CircuitDirectory.containsCircuit(named: "", in: bundled))

        _ = try CircuitStore.createFromTypedCircuit(
            name: " Autodromo del Sele ",
            lengthMeters: 2500,
            layoutName: "Circuito completo",
            in: context
        )
        try context.save()
        let all = CircuitStore.resolvedCircuits(records: try CircuitStore.fetchRecords(in: context))
        #expect(CircuitDirectory.containsCircuit(named: "autodromo del sele", in: all))
    }

    @Test("An edit of a circuit removed from the catalog can be edited and deleted (3.1 AUDIT M3)")
    func orphanOverrideEditableAndDeletable() throws {
        let container = try Self.makeContainer()
        let context = container.mainContext
        let record = try CircuitStore.createUserCircuit(Self.userDraft(), in: context)
        record.presetID = "test-removed-preset"
        try context.save()
        let id = CircuitDirectory.userIDPrefix + record.id.uuidString
        #expect(try Self.resolved(id, in: context).isUserCreated)

        try CircuitStore.updateUserCircuit(recordID: record.id, draft: Self.userDraft(name: "Pista Orfana", lengths: [1100]), in: context)
        try context.save()
        #expect(record.presetID == nil)
        let edited = try Self.resolved(id, in: context)
        #expect(edited.name == "Pista Orfana")
        #expect(edited.layouts.count == 1)

        try CircuitStore.deleteUserCircuit(recordID: record.id, in: context)
        try context.save()
        #expect(try CircuitStore.fetchRecords(in: context).isEmpty)
        #expect(try Self.layoutCount(in: context) == 0)

        var vallelunga = try Self.baseDraft("vallelunga", in: context)
        vallelunga.website = "https://example.com"
        try CircuitStore.saveEdits(presetID: "vallelunga", draft: vallelunga, in: context)
        try context.save()
        let presetEdit = try #require(try CircuitStore.fetchRecords(in: context).first)
        #expect(throws: CircuitStoreError.notFound) {
            try CircuitStore.deleteUserCircuit(recordID: presetEdit.id, in: context)
        }
    }
}
