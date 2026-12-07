import Foundation
import Testing
@testable import Overstint

@Suite("CircuitCatalog")
struct CircuitCatalogTests {
    private static let expectedIDs = [
        "monza", "mugello", "imola", "misano", "vallelunga", "franciacorta", "cremona",
        "magione", "varano", "tazio_nuvolari", "binetto", "pergusa", "mores", "castelletto"
    ]

    private static let officialSites: [String: String] = [
        "monza": "https://www.monzanet.it",
        "mugello": "https://www.mugellocircuit.com",
        "imola": "https://www.autodromoimola.it",
        "misano": "https://www.misanocircuit.com",
        "vallelunga": "https://www.vallelunga.it",
        "franciacorta": "https://www.porsche-franciacorta.it",
        "cremona": "https://cremonacircuit.it",
        "magione": "https://www.autodromomagione.com",
        "varano": "https://www.autodromovarano.it",
        "tazio_nuvolari": "https://www.circuitotazionuvolari.it",
        "mores": "https://www.autodromosardegna.net"
    ]

    private func length(_ catalog: CircuitCatalog, _ circuitID: String, _ layoutID: String) -> Int? {
        catalog.circuit(id: circuitID)?.layouts.first { $0.id == layoutID }?.lengthMeters
    }

    @Test("Bundled catalog loads the 14 circuits")
    func bundledLoads() throws {
        let loaded = try CircuitCatalog.load()
        #expect(loaded.circuits.map(\.id) == Self.expectedIDs)
        #expect(CircuitCatalog.bundled == loaded)
    }

    @Test("Decided lengths")
    func decidedLengths() throws {
        let catalog = try CircuitCatalog.load()
        #expect(length(catalog, "monza", "gp") == 5793)
        #expect(length(catalog, "monza", "junior") == 2405)
        #expect(length(catalog, "imola", "full") == 4909)
        #expect(length(catalog, "cremona", "full") == 3768)
        #expect(length(catalog, "vallelunga", "full_car") == 4085)
        #expect(length(catalog, "vallelunga", "full_moto") == 4110)
        #expect(length(catalog, "vallelunga", "club") == 1746)
        #expect(length(catalog, "misano", "gp") == 4226)
        #expect(length(catalog, "tazio_nuvolari", "extended") == 5260)
        #expect(length(catalog, "binetto", "full") == 1577)
    }

    @Test("Unique ids and plausible lengths")
    func uniqueIDsAndLengths() throws {
        let catalog = try CircuitCatalog.load()
        #expect(Set(catalog.circuits.map(\.id)).count == catalog.circuits.count)
        for circuit in catalog.circuits {
            #expect(Set(circuit.layouts.map(\.id)).count == circuit.layouts.count)
            for layout in circuit.layouts {
                #expect((1000..<10000).contains(layout.lengthMeters))
            }
        }
        #expect(catalog.circuits.reduce(0) { $0 + $1.layouts.count } == 20)
    }

    @Test("Every circuit has https sources")
    func httpsSources() throws {
        let catalog = try CircuitCatalog.load()
        for circuit in catalog.circuits {
            #expect(!circuit.sourceURLs.isEmpty)
            for source in circuit.sourceURLs {
                #expect(source.hasPrefix("https://"))
                #expect(URL(string: source) != nil)
            }
        }
    }

    @Test("Official sites only where known")
    func officialSitesOnlyWhereKnown() throws {
        let catalog = try CircuitCatalog.load()
        for (id, site) in Self.officialSites {
            let circuit = try #require(catalog.circuit(id: id))
            #expect(circuit.officialSite == site)
            #expect(circuit.officialSite?.hasPrefix("https://") == true)
            #expect(circuit.officialSiteURL?.host != nil)
        }
        #expect(catalog.circuit(id: "monza")?.officialSite == "https://www.monzanet.it")
        for id in ["binetto", "pergusa", "castelletto"] {
            let circuit = try #require(catalog.circuit(id: id))
            #expect(circuit.officialSite == nil)
            #expect(circuit.officialSiteURL == nil)
        }
        for circuit in catalog.circuits {
            #expect(circuit.officialSite?.hasSuffix(".pdf") != true)
        }
    }

    @Test("Region and layout keys resolve in en and it")
    func keysResolve() throws {
        let catalog = try CircuitCatalog.load()
        var keys = Set<String>()
        for circuit in catalog.circuits {
            keys.insert(circuit.regionKey)
            for layout in circuit.layouts { keys.insert(layout.labelKey) }
        }
        for key in keys {
            for language in [AppLanguage.en, AppLanguage.it] {
                let text = L10n.string(key, language: language, bundle: .main)
                #expect(!text.isEmpty)
                #expect(text != key)
            }
        }
    }

    @Test("Decoder ignores unknown keys and rejects malformed JSON")
    func decoderRules() throws {
        let json = """
        {"formatVersion": 1, "catalogRevision": 3, "notes": "ignored", "circuits": [
          {"id": "x", "shortName": "X", "name": "Circuit X", "locality": "Town", "province": "TT",
           "regionKey": "region.it.lombardia", "extra": true,
           "layouts": [{"id": "full", "labelKey": "circuit.layout.full", "lengthMeters": 2000}],
           "sourceURLs": ["https://example.com"]}
        ]}
        """
        let catalog = try CircuitCatalog.decode(Data(json.utf8))
        #expect(catalog.catalogRevision == 3)
        #expect(catalog.circuits.count == 1)
        #expect(catalog.circuits[0].officialSite == nil)
        #expect(throws: (any Error).self) { try CircuitCatalog.decode(Data("{".utf8)) }
    }
}
