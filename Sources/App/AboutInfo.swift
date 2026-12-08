import Foundation

/// Author, project links, co-authors, version and bundled license shown by the About screen (Phase 5.2).
/// Names, handles and URLs are never localized. Co-authors are a static list (no network, decision D3): refresh it
/// at each release with `gh api repos/cesco89/Overstint/contributors --jq '.[].login'` (owner excluded).
enum AboutInfo {
    struct Contributor: Sendable, Hashable, Identifiable {
        let displayName: String
        let login: String
        var id: String { login }
        var handle: String { "@" + login }
        var profileURL: URL { AboutInfo.gitHubBaseURL.appending(path: login) }
    }

    struct VersionInfo: Sendable, Equatable {
        let shortVersion: String
        let build: String
    }

    static let authorName = "Francesco Rigamonti"
    static let ownerLogin = "cesco89"
    static let instagramHandle = "term0_"
    static let repositoryPath = "cesco89/Overstint"
    static let licenseName = "GNU General Public License v3.0"
    static let licenseResourceName = "LICENSE"
    static let missingValue = "?"

    static let gitHubBaseURL = URL(string: "https://github.com")!
    static let authorGitHubURL = URL(string: "https://github.com/cesco89")!
    static let authorInstagramURL = URL(string: "https://instagram.com/term0_")!
    static let repositoryURL = URL(string: "https://github.com/cesco89/Overstint")!
    static let gnuLicenseURL = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!

    static let coAuthors: [Contributor] = [
        Contributor(displayName: "SGA", login: "sga95")
    ]

    /// Reads short version and build from an Info.plist dictionary; missing, non-String or blank values become `missingValue`.
    static func version(infoDictionary: [String: Any]?) -> VersionInfo {
        VersionInfo(
            shortVersion: stringValue(infoDictionary?["CFBundleShortVersionString"]),
            build: stringValue(infoDictionary?["CFBundleVersion"])
        )
    }

    static func version(bundle: Bundle = .main) -> VersionInfo {
        version(infoDictionary: bundle.infoDictionary)
    }

    /// Loads the bundled license text (resource `LICENSE`, no extension); nil when missing or unreadable.
    static func licenseText(bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: licenseResourceName, withExtension: nil) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Reflows hard-wrapped text: consecutive non-empty lines are joined with one space; blank lines end a paragraph.
    static func licenseParagraphs(_ raw: String) -> [String] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var paragraphs: [String] = []
        var current: [String] = []
        for piece in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = piece.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty {
                    paragraphs.append(current.joined(separator: " "))
                    current.removeAll()
                }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty {
            paragraphs.append(current.joined(separator: " "))
        }
        return paragraphs
    }

    private static func stringValue(_ value: Any?) -> String {
        guard let string = value as? String else { return missingValue }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return missingValue
        }
        return trimmed
    }
}
