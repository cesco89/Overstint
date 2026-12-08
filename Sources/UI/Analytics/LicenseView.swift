import SwiftUI

/// Full GPLv3 text bundled with the app (English only, the legally valid version), reflowed for small screens.
struct LicenseView: View {
    @Environment(\.locale) private var locale
    @State private var paragraphs: [String] = []
    @State private var didLoad = false

    private var activeLanguage: AppLanguage { L10n.activeAppLanguage(locale: locale) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: OverstintSpacing.md) {
                Text(L10n.string("about.license.english_only", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Link(L10n.string("about.license.gnu_link", language: activeLanguage), destination: AboutInfo.gnuLicenseURL)
                    .font(.subheadline)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                if didLoad && paragraphs.isEmpty {
                    Text(L10n.string("about.license.unavailable", language: activeLanguage))
                        .font(.body)
                }
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(verbatim: paragraph)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(OverstintSpacing.lg)
            .textSelection(.enabled)
        }
        .navigationTitle(L10n.string("about.section.license", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !didLoad else { return }
            paragraphs = AboutInfo.licenseParagraphs(AboutInfo.licenseText() ?? "")
            didLoad = true
        }
    }
}
