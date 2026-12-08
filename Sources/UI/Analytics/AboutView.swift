import SwiftUI

/// About screen (Phase 5.2): author, project links, co-authors and license, in the iOS account-page style.
struct AboutView: View {
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .title) private var avatarBaseSize: CGFloat = 96

    private var activeLanguage: AppLanguage { L10n.activeAppLanguage(locale: locale) }
    private var avatarSize: CGFloat { min(avatarBaseSize, 128) }
    private var linkHint: String { L10n.string("about.link.hint", language: activeLanguage) }
    private var versionText: String {
        let version = AboutInfo.version()
        return L10n.format("about.version_value", language: activeLanguage, version.shortVersion, version.build)
    }

    var body: some View {
        List {
            headerSection
            authorSection
            projectSection
            coAuthorsSection
            licenseSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.string("about.title", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var headerSection: some View {
        Section {
            VStack(spacing: OverstintSpacing.sm) {
                Image("AuthorPhoto")
                    .resizable()
                    .scaledToFill()
                    .frame(width: avatarSize, height: avatarSize)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.separator, lineWidth: 0.5))
                    .accessibilityHidden(true)
                VStack(spacing: OverstintSpacing.xs) {
                    Text(verbatim: AboutInfo.authorName)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(L10n.string("about.author.role", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, OverstintSpacing.sm)
            .listRowBackground(Color.clear)
        }
    }

    private var authorSection: some View {
        Section {
            AboutLinkRow(
                title: "GitHub",
                systemImage: "person.crop.circle",
                value: AboutInfo.ownerLogin,
                url: AboutInfo.authorGitHubURL,
                hint: linkHint
            )
            AboutLinkRow(
                title: "Instagram",
                systemImage: "camera",
                value: AboutInfo.instagramHandle,
                url: AboutInfo.authorInstagramURL,
                hint: linkHint
            )
        } header: {
            Text(L10n.string("about.section.author", language: activeLanguage))
        }
    }

    private var projectSection: some View {
        Section {
            AboutLinkRow(
                title: L10n.string("about.link.source_code", language: activeLanguage),
                systemImage: "chevron.left.forwardslash.chevron.right",
                value: AboutInfo.repositoryPath,
                url: AboutInfo.repositoryURL,
                hint: linkHint
            )
            LabeledContent {
                Text(verbatim: versionText)
            } label: {
                Label(L10n.string("about.version", language: activeLanguage), systemImage: "info.circle")
            }
        } header: {
            Text(L10n.string("about.section.project", language: activeLanguage))
        }
    }

    private var coAuthorsSection: some View {
        Section {
            ForEach(AboutInfo.coAuthors) { contributor in
                AboutLinkRow(
                    title: contributor.displayName,
                    systemImage: "person.2",
                    value: contributor.handle,
                    url: contributor.profileURL,
                    hint: linkHint
                )
            }
        } header: {
            Text(L10n.string("about.section.coauthors", language: activeLanguage))
        }
    }

    private var licenseSection: some View {
        Section {
            NavigationLink {
                LicenseView()
            } label: {
                Label {
                    Text(verbatim: AboutInfo.licenseName)
                } icon: {
                    Image(systemName: "doc.text")
                }
            }
        } header: {
            Text(L10n.string("about.section.license", language: activeLanguage))
        } footer: {
            Text(L10n.string("about.license.notice", language: activeLanguage))
        }
    }
}

/// One About row that opens an external link (Safari or the matching app via universal link).
private struct AboutLinkRow: View {
    let title: String
    let systemImage: String
    let value: String
    let url: URL
    let hint: String

    var body: some View {
        Link(destination: url) {
            LabeledContent {
                HStack(spacing: OverstintSpacing.xs) {
                    Text(verbatim: value)
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.up.right")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            } label: {
                Label {
                    Text(verbatim: title)
                } icon: {
                    Image(systemName: systemImage)
                }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityHint(hint)
    }
}
