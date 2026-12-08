import Foundation
import Testing
import UIKit
@testable import Overstint

private final class BundleToken {}

@Suite("About")
struct AboutInfoTests {
    @Test("About links use HTTPS and the expected targets")
    func linksUseHTTPSAndExpectedTargets() {
        #expect(AboutInfo.authorGitHubURL.absoluteString == "https://github.com/cesco89")
        #expect(AboutInfo.authorInstagramURL.absoluteString == "https://instagram.com/term0_")
        #expect(AboutInfo.repositoryURL.absoluteString == "https://github.com/cesco89/Overstint")
        #expect(AboutInfo.gnuLicenseURL.absoluteString == "https://www.gnu.org/licenses/gpl-3.0.html")
        let urls = [
            AboutInfo.authorGitHubURL,
            AboutInfo.authorInstagramURL,
            AboutInfo.repositoryURL,
            AboutInfo.gnuLicenseURL
        ]
        for url in urls {
            #expect(url.scheme == "https")
        }
        #expect(AboutInfo.authorGitHubURL.host() == "github.com")
        #expect(AboutInfo.authorInstagramURL.host() == "instagram.com")
    }

    @Test("Co-authors are unique, non-blank and exclude the owner")
    func coAuthorsAreUniqueAndExcludeOwner() throws {
        let coAuthors = AboutInfo.coAuthors
        #expect(!coAuthors.isEmpty)
        #expect(Set(coAuthors.map(\.login)).count == coAuthors.count)
        for contributor in coAuthors {
            #expect(contributor.login.lowercased() != AboutInfo.ownerLogin.lowercased())
            #expect(!contributor.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        let sga = try #require(coAuthors.first { $0.login == "sga95" })
        #expect(sga.displayName == "SGA")
        #expect(sga.handle == "@sga95")
        #expect(sga.profileURL.absoluteString == "https://github.com/sga95")
    }

    @Test("Version reads the Info dictionary with a fallback")
    func versionReadsInfoDictionaryWithFallback() {
        let full: [String: Any] = ["CFBundleShortVersionString": "9.8.7", "CFBundleVersion": "42"]
        #expect(AboutInfo.version(infoDictionary: full) == AboutInfo.VersionInfo(shortVersion: "9.8.7", build: "42"))
        #expect(AboutInfo.version(infoDictionary: nil) == AboutInfo.VersionInfo(shortVersion: "?", build: "?"))
        let invalid: [String: Any] = ["CFBundleShortVersionString": "  ", "CFBundleVersion": 5]
        #expect(AboutInfo.version(infoDictionary: invalid) == AboutInfo.VersionInfo(shortVersion: "?", build: "?"))
    }

    @Test("Main bundle version is present and numeric")
    func mainBundleVersionIsPresent() {
        let version = AboutInfo.version()
        #expect(version.shortVersion != "?")
        let parts = version.shortVersion.split(separator: ".")
        #expect(parts.count >= 2)
        #expect(parts.allSatisfy { Int($0) != nil })
        #expect(Int(version.build) != nil)
    }

    @Test("Bundled license is GPLv3 and missing bundles return nil")
    func bundledLicenseIsGPLv3() throws {
        let text = try #require(AboutInfo.licenseText())
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(trimmed.hasPrefix("GNU GENERAL PUBLIC LICENSE"))
        #expect(text.contains("Version 3, 29 June 2007"))
        #expect(text.contains("END OF TERMS AND CONDITIONS"))
        #expect(AboutInfo.licenseText(bundle: Bundle(for: BundleToken.self)) == nil)
    }

    @Test("License paragraphs reflow hard-wrapped lines")
    func licenseParagraphsReflowHardWraps() {
        let input = "   TITLE  \r\n  Sub line\r\n\r\n \t \nFirst line\nsecond line\n\n\n\nLast"
        #expect(AboutInfo.licenseParagraphs(input) == ["TITLE Sub line", "First line second line", "Last"])
        #expect(AboutInfo.licenseParagraphs("") == [])
        #expect(AboutInfo.licenseParagraphs("\n \n\r\n") == [])
    }

    @Test("Bundled license reflows into clean paragraphs")
    func bundledLicenseParagraphs() throws {
        let text = try #require(AboutInfo.licenseText())
        let paragraphs = AboutInfo.licenseParagraphs(text)
        #expect(paragraphs.first == "GNU GENERAL PUBLIC LICENSE Version 3, 29 June 2007")
        #expect(paragraphs.count > 100)
        for paragraph in paragraphs {
            #expect(!paragraph.contains("\n"))
            #expect(!paragraph.contains("\r"))
            #expect(!paragraph.isEmpty)
        }
    }

    @Test("Author photo is bundled")
    func authorPhotoIsBundled() {
        #expect(UIImage(named: "AuthorPhoto") != nil)
        #expect(UIImage(named: "AuthorPhotoMissing") == nil)
    }
}
