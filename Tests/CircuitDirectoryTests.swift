import Foundation
import Testing
@testable import Overstint

@Suite("CircuitDirectory")
struct CircuitDirectoryTests {
    private static func catalog(bLength: Int = 1746, aLength: Int = 4085,
                                alphaSite: String = "https://alpha.example.com") -> CircuitCatalog {
        CircuitCatalog(formatVersion: 1, catalogRevision: 1, circuits: [
            CatalogCircuit(
                id: "alpha", shortName: "Alpha", name: "Autodromo Alpha", locality: "Alphaville", province: "AA",
                regionKey: "region.it.lombardia",
                layouts: [
                    CatalogLayout(id: "a", labelKey: "circuit.layout.full", lengthMeters: aLength),
                    CatalogLayout(id: "b", labelKey: "circuit.layout.club", lengthMeters: bLength)
                ],
                officialSite: alphaSite, sourceURLs: ["https://example.com/alpha"]),
            CatalogCircuit(
                id: "beta", shortName: "Beta", name: "Autodromo Beta", locality: "Betaville", province: "BB",
                regionKey: "region.it.lazio",
                layouts: [CatalogLayout(id: "only", labelKey: "circuit.layout.full", lengthMeters: 2000)],
                officialSite: nil, sourceURLs: ["https://example.com/beta"])
        ])
    }

    private static func override(
        preset: String?, name: String? = nil, website: String? = nil, regionKey: String? = nil,
        layouts: [CircuitLayoutOverrideSnapshot] = []
    ) -> CircuitOverrideSnapshot {
        CircuitOverrideSnapshot(recordID: UUID(), presetID: preset, name: name, locality: nil, province: nil,
                                regionKey: regionKey, website: website, layouts: layouts)
    }

    private static func layoutOverride(_ id: String, name: String? = nil, length: Double?, order: Int = 0)
        -> CircuitLayoutOverrideSnapshot {
        CircuitLayoutOverrideSnapshot(layoutID: id, name: name, lengthMeters: length, sortOrder: order)
    }

    private static func resolved(_ id: String, catalog: CircuitCatalog = catalog(),
                                 overrides: [CircuitOverrideSnapshot] = []) -> ResolvedCircuit? {
        CircuitDirectory.circuit(id: id, in: CircuitDirectory.resolve(catalog: catalog, overrides: overrides))
    }

    @Test("Without overrides the directory equals the catalog")
    func noOverrides() {
        let catalog = CircuitCatalog.bundled
        let circuits = CircuitDirectory.resolve(catalog: catalog, overrides: [])
        #expect(circuits.count == 14)
        for circuit in circuits {
            #expect(!circuit.isEdited)
            let source = catalog.circuit(id: circuit.id)
            #expect(circuit.layouts.map(\.lengthMeters) == source?.layouts.map { Double($0.lengthMeters) })
        }
    }

    @Test("User length wins")
    func userLengthWins() throws {
        let record = Self.override(preset: "alpha", layouts: [Self.layoutOverride("b", length: 1750)])
        let alpha = try #require(Self.resolved("alpha", overrides: [record]))
        let b = try #require(alpha.layouts.first { $0.id == "b" })
        let a = try #require(alpha.layouts.first { $0.id == "a" })
        #expect(b.lengthMeters == 1750)
        #expect(b.presetLengthMeters == 1746)
        #expect(b.isEdited)
        #expect(alpha.isEdited)
        #expect(a.lengthMeters == 4085)
    }

    @Test("User length survives a catalog update")
    func userLengthSurvivesUpdate() throws {
        let record = Self.override(preset: "alpha", layouts: [Self.layoutOverride("b", length: 1750)])
        let alpha = try #require(Self.resolved("alpha", catalog: Self.catalog(bLength: 1747), overrides: [record]))
        let b = try #require(alpha.layouts.first { $0.id == "b" })
        #expect(b.lengthMeters == 1750)
        #expect(b.presetLengthMeters == 1747)
    }

    @Test("Catalog update reaches layouts the user did not edit")
    func catalogUpdateReachesUneditedLayouts() throws {
        let record = Self.override(preset: "alpha", layouts: [Self.layoutOverride("b", length: 1750)])
        let alpha = try #require(Self.resolved("alpha", catalog: Self.catalog(aLength: 4100), overrides: [record]))
        let a = try #require(alpha.layouts.first { $0.id == "a" })
        #expect(a.lengthMeters == 4100)
    }

    @Test("Name override and added layout")
    func nameOverrideAndAddedLayout() throws {
        let added = UUID().uuidString
        let ignored = UUID().uuidString
        let record = Self.override(preset: "alpha", name: "Pista Alfa", layouts: [
            Self.layoutOverride(added, name: "Anello", length: 900, order: 0),
            Self.layoutOverride(ignored, name: "Senza misura", length: nil, order: 1)
        ])
        let alpha = try #require(Self.resolved("alpha", overrides: [record]))
        #expect(alpha.displayName == "Pista Alfa")
        #expect(alpha.layouts.map(\.id) == ["a", "b", added])
        #expect(alpha.layouts.last?.customName == "Anello")
        #expect(alpha.layouts.last?.lengthMeters == 900)
    }

    @Test("Orphan overrides")
    func orphanOverrides() throws {
        let withName = Self.override(preset: "gamma", name: "Gamma Ring",
                                     layouts: [Self.layoutOverride("g", name: "Full", length: 2500)])
        let withoutName = Self.override(preset: "delta", layouts: [Self.layoutOverride("d", name: "Full", length: 2500)])
        let circuits = CircuitDirectory.resolve(catalog: Self.catalog(), overrides: [withName, withoutName])
        let gamma = try #require(circuits.first { $0.name == "Gamma Ring" })
        #expect(gamma.isUserCreated)
        #expect(circuits.count == 3)
    }

    @Test("Website: bundle, user value wins, none")
    func websiteRules() throws {
        let alpha = try #require(Self.resolved("alpha"))
        #expect(alpha.websiteURL == URL(string: "https://alpha.example.com"))
        #expect(!alpha.isEdited)

        let userSite = Self.override(preset: "alpha", website: "http://pista-alfa.example.it")
        let edited = try #require(Self.resolved("alpha", overrides: [userSite]))
        #expect(edited.websiteURL == URL(string: "http://pista-alfa.example.it"))
        #expect(edited.bundledWebsiteURL == URL(string: "https://alpha.example.com"))
        #expect(edited.isEdited)

        let updated = Self.catalog(alphaSite: "https://alpha-new.example.com")
        let kept = try #require(Self.resolved("alpha", catalog: updated, overrides: [userSite]))
        #expect(kept.websiteURL == URL(string: "http://pista-alfa.example.it"))

        let beta = try #require(Self.resolved("beta"))
        #expect(beta.websiteURL == nil)
        let betaSite = Self.override(preset: "beta", website: "https://beta.example.org")
        let betaEdited = try #require(Self.resolved("beta", overrides: [betaSite]))
        #expect(betaEdited.websiteURL == URL(string: "https://beta.example.org"))

        let invalidAlpha = Self.override(preset: "alpha", website: "not a url")
        let invalidBeta = Self.override(preset: "beta", website: "not a url")
        let fallbackAlpha = try #require(Self.resolved("alpha", overrides: [invalidAlpha, invalidBeta]))
        let fallbackBeta = try #require(Self.resolved("beta", overrides: [invalidAlpha, invalidBeta]))
        #expect(fallbackAlpha.websiteURL == URL(string: "https://alpha.example.com"))
        #expect(fallbackBeta.websiteURL == nil)
    }

    @Test("User circuit")
    func userCircuit() throws {
        let layouts = [Self.layoutOverride(UUID().uuidString, name: "Main", length: 1800)]
        let plain = Self.override(preset: nil, name: "Pista Mia", layouts: layouts)
        let withSite = Self.override(preset: nil, name: "Pista Web", website: "https://pista.example.com", layouts: layouts)
        let circuits = CircuitDirectory.resolve(catalog: Self.catalog(), overrides: [plain, withSite])
        let mine = try #require(CircuitDirectory.circuit(id: "user-\(plain.recordID.uuidString)", in: circuits))
        #expect(mine.isUserCreated)
        #expect(mine.regionKey == "region.other")
        #expect(mine.websiteURL == nil)
        let web = try #require(CircuitDirectory.circuit(id: "user-\(withSite.recordID.uuidString)", in: circuits))
        #expect(web.websiteURL == URL(string: "https://pista.example.com"))
    }

    @Test("Website input")
    func websiteInput() {
        let empty = CircuitDirectory.websiteURL(fromInput: "")
        #expect(empty.url == nil)
        #expect(empty.isValid)
        let padded = CircuitDirectory.websiteURL(fromInput: "  https://www.monzanet.it  ")
        #expect(padded.isValid)
        #expect(padded.url == URL(string: "https://www.monzanet.it"))
        #expect(CircuitDirectory.websiteURL(fromInput: "http://example.com").isValid)
        for bad in ["www.example.com", "ftp://example.com", "https://", "https://exa mple.com", "abc"] {
            let result = CircuitDirectory.websiteURL(fromInput: bad)
            #expect(result.url == nil)
            #expect(!result.isValid)
        }
    }

    @Test("Selection uses the short name")
    func selectionUsesShortName() throws {
        let circuits = CircuitDirectory.resolve(catalog: .bundled, overrides: [])
        let mugello = try #require(CircuitDirectory.circuit(id: "mugello", in: circuits))
        let selection = CircuitDirectory.selection(circuit: mugello, layoutID: "full")
        #expect(selection == CircuitSelection(circuitID: "mugello", layoutID: "full", displayName: "Mugello",
                                              lengthMeters: 5245))
    }

    @Test("Search")
    func search() throws {
        let circuits = CircuitDirectory.resolve(catalog: .bundled, overrides: [])
        let mugello = try #require(CircuitDirectory.circuit(id: "mugello", in: circuits))
        let monza = try #require(CircuitDirectory.circuit(id: "monza", in: circuits))
        #expect(mugello.matches(query: "mugel"))
        #expect(mugello.matches(query: "scarperia"))
        #expect(monza.matches(query: "MB"))
        #expect(circuits.allSatisfy { $0.matches(query: "  ") })
        #expect(!circuits.contains { $0.matches(query: "zzz") })
    }

    @Test("Length input")
    func lengthInput() {
        #expect(CircuitDirectory.lengthMeters(fromInput: "4,085", language: .it) == 4085)
        #expect(CircuitDirectory.lengthMeters(fromInput: "4.085", language: .it) == 4085)
        #expect(CircuitDirectory.lengthMeters(fromInput: "4.085", language: .en) == 4085)
        #expect(CircuitDirectory.lengthMeters(fromInput: "4085", language: .it) == 4085)
        #expect(CircuitDirectory.lengthMeters(fromInput: "0,05", language: .it) == nil)
        #expect(CircuitDirectory.lengthMeters(fromInput: "31", language: .it) == nil)
        #expect(CircuitDirectory.lengthMeters(fromInput: "", language: .it) == nil)
        #expect(CircuitDirectory.lengthMeters(fromInput: "abc", language: .it) == nil)
        #expect(CircuitDirectory.lengthMeters(fromInput: "1,746", language: .it) == 1746)
    }

    @Test("Draft validation")
    func draftValidation() {
        let good = CircuitLayoutDraft(id: "l1", name: "Full", lengthMeters: 2000, isPreset: false)
        func draft(name: String = "Pista", website: String = "", layouts: [CircuitLayoutDraft]) -> CircuitDraft {
            CircuitDraft(name: name, locality: "", province: "", regionKey: nil, website: website, layouts: layouts)
        }
        #expect(CircuitDirectory.validate(draft(name: "  ", layouts: [good])) == [.missingName])
        #expect(CircuitDirectory.validate(draft(layouts: [])) == [.missingLayout])
        var noLength = good
        noLength.lengthMeters = nil
        #expect(CircuitDirectory.validate(draft(layouts: [noLength])) == [.invalidLength("l1")])
        #expect(CircuitDirectory.validate(draft(website: "abc", layouts: [good])) == [.invalidWebsite])
        #expect(CircuitDirectory.validate(draft(layouts: [good])).isEmpty)
        #expect(CircuitDirectory.validate(draft(website: "https://pista.example.com", layouts: [good])).isEmpty)
    }

    @Test("Add to Circuits is on for a new day and off when editing (V12-L5)")
    func addTypedCircuitDefault() {
        #expect(CircuitDirectory.addsTypedCircuitByDefault(isEditingExistingDay: false))
        #expect(!CircuitDirectory.addsTypedCircuitByDefault(isEditingExistingDay: true))
    }
}
