import Foundation

/// A layout of a bundled circuit. Length in metres.
struct CatalogLayout: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let labelKey: String
    let lengthMeters: Int
}

/// A circuit of the bundled preset (`Resources/ItalianCircuits.json`).
/// `officialSite`: the circuit's official website (https), nil when none is known.
/// `sourceURLs`: data-maintenance references only, never shown as a link.
struct CatalogCircuit: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let shortName: String
    let name: String
    let locality: String
    let province: String
    let regionKey: String
    let layouts: [CatalogLayout]
    let officialSite: String?
    let sourceURLs: [String]

    /// `officialSite` as a URL; nil when absent or not a valid https URL with a host.
    var officialSiteURL: URL? {
        guard let officialSite,
              let url = URL(string: officialSite),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }
}

enum CircuitCatalogError: Error, Sendable, Equatable {
    case missingResource
}

/// Read-only preset of circuits shipped in the app bundle.
struct CircuitCatalog: Codable, Sendable, Hashable {
    let formatVersion: Int
    let catalogRevision: Int
    let circuits: [CatalogCircuit]

    static let resourceName = "ItalianCircuits"

    static let empty = CircuitCatalog(formatVersion: 1, catalogRevision: 0, circuits: [])

    static func decode(_ data: Data) throws -> CircuitCatalog {
        try JSONDecoder().decode(CircuitCatalog.self, from: data)
    }

    static func load(bundle: Bundle = .main) throws -> CircuitCatalog {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            throw CircuitCatalogError.missingResource
        }
        return try decode(Data(contentsOf: url))
    }

    /// Loaded once; `.empty` if the resource is missing or invalid (tests assert it is not).
    static let bundled: CircuitCatalog = (try? load()) ?? .empty

    func circuit(id: String) -> CatalogCircuit? {
        circuits.first { $0.id == id }
    }
}
