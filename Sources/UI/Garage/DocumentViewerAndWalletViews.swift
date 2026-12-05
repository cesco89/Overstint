import PDFKit
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - PDFKit Representable

private struct PDFKitDocumentView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document == nil {
            uiView.document = PDFDocument(data: data)
        }
    }
}

// MARK: - Stored Document Viewer

struct StoredDocumentViewerSheet: View {
    let title: String
    let relativePath: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var loadedData: Data? = nil
    @State private var shareURL: URL? = nil
    @State private var loadFailed: Bool = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var isPDF: Bool {
        relativePath.lowercased().hasSuffix(".pdf")
    }

    var body: some View {
        NavigationStack {
            Group {
                if loadFailed {
                    ContentUnavailableView(
                        L10n.string("documents.viewer.not_found_title", language: activeLanguage),
                        systemImage: "doc.questionmark"
                    )
                } else if let loadedData {
                    if isPDF {
                        PDFKitDocumentView(data: loadedData)
                            .ignoresSafeArea(edges: .bottom)
                    } else if let uiImage = UIImage(data: loadedData) {
                        ScrollView([.horizontal, .vertical]) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        ContentUnavailableView(
                            L10n.string("documents.viewer.not_found_title", language: activeLanguage),
                            systemImage: "doc.questionmark"
                        )
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: activeLanguage)) {
                        dismiss()
                    }
                }
                if let shareURL {
                    ToolbarItem(placement: .confirmationAction) {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
            .task {
                do {
                    let data = try await LocalMediaStore.shared.loadData(relativePath: relativePath)
                    let url = try await LocalMediaStore.shared.fileURL(for: relativePath)
                    loadedData = data
                    shareURL = url
                } catch {
                    loadFailed = true
                }
            }
        }
    }
}

// MARK: - Reusable Document Upload Menu

struct DocumentUploadMenu: View {
    let labelKey: String
    let isProcessing: Bool
    let onDocumentPicked: @MainActor (Data, Bool, String) -> Void

    @Environment(\.locale) private var locale
    @State private var isShowingFileImporter = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    var body: some View {
        Menu {
            Button {
                isShowingFileImporter = true
            } label: {
                Label(
                    L10n.string("documents.upload.choose_pdf_or_file", language: activeLanguage),
                    systemImage: "doc.fill"
                )
            }

            PhotosPicker(
                selection: $selectedPhotoItem,
                matching: .images
            ) {
                Label(
                    L10n.string("documents.upload.choose_photo", language: activeLanguage),
                    systemImage: "photo.fill"
                )
            }
        } label: {
            if isProcessing {
                HStack(spacing: OverstintSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.string("documents.upload.processing", language: activeLanguage))
                }
            } else {
                Label(
                    L10n.string(labelKey, language: activeLanguage),
                    systemImage: "doc.badge.plus"
                )
            }
        }
        .disabled(isProcessing)
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task { @MainActor in
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                guard let data = try? Data(contentsOf: url), !data.isEmpty else { return }
                let ext = url.pathExtension.isEmpty ? "pdf" : url.pathExtension.lowercased()
                let isPDF = ext == "pdf"
                onDocumentPicked(data, isPDF, ext)
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task { @MainActor in
                defer { selectedPhotoItem = nil }
                if let data = try? await newItem.loadTransferable(type: Data.self), !data.isEmpty {
                    onDocumentPicked(data, false, "jpg")
                }
            }
        }
    }
}

// MARK: - Quick Documents Wallet Sheet

struct QuickDocumentsWalletSheet: View {
    let vehicle: Vehicle

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    @State private var viewerItem: ViewerItem? = nil

    private struct ViewerItem: Identifiable {
        let id = UUID()
        let title: String
        let path: String
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var documentDeadlines: [DocumentDeadline] {
        vehicle.deadlines
            .filter { $0.kind == .assicurazione || $0.kind == .bollo || $0.kind == .revisione }
            .sorted { $0.expiryDate < $1.expiryDate }
    }

    var body: some View {
        NavigationStack {
            List {
                Section(L10n.string("documents.wallet.registration_section", language: activeLanguage)) {
                    if let regPath = vehicle.registrationDocumentPath {
                        Button {
                            viewerItem = ViewerItem(
                                title: L10n.string("documents.registration.title", language: activeLanguage),
                                path: regPath
                            )
                        } label: {
                            Label(
                                L10n.string("documents.registration.open", language: activeLanguage),
                                systemImage: "doc.text.fill"
                            )
                        }
                    } else {
                        Text(L10n.string("documents.registration.empty", language: activeLanguage))
                            .foregroundStyle(.secondary)
                    }

                    DocumentUploadMenu(
                        labelKey: vehicle.registrationDocumentPath == nil
                            ? "documents.upload.add_registration"
                            : "documents.upload.replace",
                        isProcessing: false
                    ) { data, _, ext in
                        Task { @MainActor in
                            if let path = try? await LocalMediaStore.shared.saveDocumentData(
                                data,
                                fileExtension: ext
                            ) {
                                vehicle.registrationDocumentPath = path
                                try? modelContext.save()
                            }
                        }
                    }
                }

                Section(L10n.string("documents.wallet.deadlines_section", language: activeLanguage)) {
                    if documentDeadlines.isEmpty {
                        Text(L10n.string("documents.wallet.no_deadlines", language: activeLanguage))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(documentDeadlines) { deadline in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(deadline.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(
                                        deadline.documentAttachmentPath != nil
                                            ? L10n.string("documents.status.attached", language: activeLanguage)
                                            : L10n.string("documents.status.missing", language: activeLanguage)
                                    )
                                    .font(.caption)
                                    .foregroundStyle(deadline.documentAttachmentPath != nil ? .green : .secondary)
                                }

                                Spacer()

                                if let docPath = deadline.documentAttachmentPath {
                                    Button {
                                        viewerItem = ViewerItem(title: deadline.title, path: docPath)
                                    } label: {
                                        Label(
                                            L10n.string("documents.action.open", language: activeLanguage),
                                            systemImage: "eye.fill"
                                        )
                                        .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                } else {
                                    DocumentUploadMenu(
                                        labelKey: "documents.action.attach",
                                        isProcessing: false
                                    ) { data, _, ext in
                                        Task { @MainActor in
                                            if let path = try? await LocalMediaStore.shared.saveDocumentData(
                                                data,
                                                fileExtension: ext
                                            ) {
                                                deadline.documentAttachmentPath = path
                                                try? modelContext.save()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(L10n.string("documents.wallet.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.done", language: activeLanguage)) {
                        dismiss()
                    }
                }
            }
            .sheet(item: $viewerItem) { item in
                StoredDocumentViewerSheet(title: item.title, relativePath: item.path)
            }
        }
    }
}
