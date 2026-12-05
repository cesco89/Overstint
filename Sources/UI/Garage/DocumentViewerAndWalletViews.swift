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
    @State private var isShowingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    var body: some View {
        let lang = activeLanguage
        Menu {
            Button {
                isShowingFileImporter = true
            } label: {
                Label(
                    L10n.string("documents.upload.choose_pdf_or_file", language: lang),
                    systemImage: "doc.fill"
                )
            }

            Button {
                isShowingPhotoPicker = true
            } label: {
                Label(
                    L10n.string("documents.upload.choose_photo", language: lang),
                    systemImage: "photo.fill"
                )
            }
        } label: {
            if isProcessing {
                HStack(spacing: OverstintSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.string("documents.upload.processing", language: lang))
                }
            } else {
                Label(
                    L10n.string(labelKey, language: lang),
                    systemImage: "doc.badge.plus"
                )
            }
        }
        .disabled(isProcessing)
        .photosPicker(
            isPresented: $isShowingPhotoPicker,
            selection: $selectedPhotoItem,
            matching: .images
        )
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
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var viewerItem: ViewerItem? = nil
    @State private var processingDeadlineID: UUID? = nil
    @State private var pendingReview: PendingDocumentReview? = nil
    /// File of the document under review; deleted if the review is closed without a choice.
    @State private var undecidedDocumentPath: String? = nil
    @State private var isShowingSaveError: Bool = false
    /// A save from the review screen failed: the alert is shown once that screen has closed.
    @State private var hasPendingSaveError: Bool = false
    /// Message of the error alert: a failed save or a document that could not be stored.
    @State private var saveErrorMessage: String = ""

    private struct ViewerItem: Identifiable {
        let id = UUID()
        let title: String
        let path: String
    }

    /// A document saved to disk and read, waiting for the user's confirmation.
    private struct PendingDocumentReview: Identifiable {
        let id = UUID()
        let deadline: DocumentDeadline
        let documentPath: String
        let fill: DeadlineDocumentFill
    }

    /// The deadline fields a wallet action changes, put back if saving fails. Only this deadline is
    /// restored: other unsaved changes in the shared context are kept (no rollback).
    @MainActor
    private struct DeadlineSnapshot {
        let documentAttachmentPath: String?
        let archivedDocuments: [ArchivedDeadlineDocument]
        let expiryDate: Date
        let estimatedCost: Double?
        let providerName: String?
        let policyOrContractNumber: String?
        let notes: String?

        init(_ deadline: DocumentDeadline) {
            documentAttachmentPath = deadline.documentAttachmentPath
            archivedDocuments = deadline.archivedDocuments
            expiryDate = deadline.expiryDate
            estimatedCost = deadline.estimatedCost
            providerName = deadline.providerName
            policyOrContractNumber = deadline.policyOrContractNumber
            notes = deadline.notes
        }

        func restore(into deadline: DocumentDeadline) {
            deadline.documentAttachmentPath = documentAttachmentPath
            deadline.archivedDocuments = archivedDocuments
            deadline.expiryDate = expiryDate
            deadline.estimatedCost = estimatedCost
            deadline.providerName = providerName
            deadline.policyOrContractNumber = policyOrContractNumber
            deadline.notes = notes
        }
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
                            } else {
                                saveErrorMessage = L10n.string("documents.upload.save_failed", language: activeLanguage)
                                isShowingSaveError = true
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
                            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(deadline.title)
                                            .font(.subheadline.weight(.semibold))
                                        if deadline.kind == .bollo {
                                            Text(RoadTaxDueText.dueMonth(deadline.expiryDate, locale: locale, language: activeLanguage))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(RoadTaxDueText.payableUntil(
                                                BureaucracyEngine.roadTaxPaymentDeadline(dueDate: deadline.expiryDate),
                                                locale: locale,
                                                language: activeLanguage
                                            ))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        } else {
                                            Text(
                                                L10n.format(
                                                    "vehicle.deadlines.expires_on",
                                                    language: activeLanguage,
                                                    deadline.expiryDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
                                                )
                                            )
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        }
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
                                    }
                                }

                                HStack {
                                    DocumentUploadMenu(
                                        labelKey: deadline.documentAttachmentPath == nil
                                            ? "documents.action.attach"
                                            : "documents.action.update_renew",
                                        isProcessing: processingDeadlineID == deadline.id
                                    ) { data, isPDF, ext in
                                        updateDeadlineDocument(
                                            deadline: deadline,
                                            data: data,
                                            isPDF: isPDF,
                                            fileExtension: ext
                                        )
                                    }
                                    .font(.caption.weight(.semibold))
                                    // One document at a time: each read ends in its own confirmation.
                                    .disabled(processingDeadlineID != nil)

                                    Spacer()

                                    if let cost = deadline.estimatedCost, cost > 0 {
                                        let code = (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
                                        Text(cost.formatted(.currency(code: code).locale(locale)))
                                            .font(.caption.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                if !deadline.archivedDocuments.isEmpty {
                                    DisclosureGroup(
                                        L10n.format(
                                            "documents.history.count_format",
                                            language: activeLanguage,
                                            Int64(deadline.archivedDocuments.count)
                                        )
                                    ) {
                                        ForEach(deadline.archivedDocuments) { archived in
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(
                                                        archived.expiryDate.formatted(
                                                            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
                                                        )
                                                    )
                                                    .font(.caption.weight(.medium))
                                                    if let c = archived.cost, c > 0 {
                                                        let code = (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
                                                        Text(c.formatted(.currency(code: code).locale(locale)))
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                Spacer()
                                                Button {
                                                    viewerItem = ViewerItem(
                                                        title: "\(deadline.title) (\(archived.expiryDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))))",
                                                        path: archived.documentPath
                                                    )
                                                } label: {
                                                    Text(L10n.string("documents.action.open", language: activeLanguage))
                                                        .font(.caption)
                                                }
                                                .buttonStyle(.bordered)
                                            }
                                            .padding(.vertical, 2)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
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
            .sheet(item: $pendingReview, onDismiss: reviewDismissed) { review in
                DocumentReadReviewSheet(deadline: review.deadline, fill: review.fill) { decision in
                    applyReviewDecision(decision, review: review)
                }
            }
            .alert(
                L10n.string("vehicle.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
    }

    private func updateDeadlineDocument(
        deadline: DocumentDeadline,
        data: Data,
        isPDF: Bool,
        fileExtension: String
    ) {
        processingDeadlineID = deadline.id
        Task { @MainActor in
            defer { processingDeadlineID = nil }
            guard let newPath = try? await LocalMediaStore.shared.saveDocumentData(
                data,
                fileExtension: fileExtension
            ) else {
                saveErrorMessage = L10n.string("documents.upload.save_failed", language: activeLanguage)
                isShowingSaveError = true
                return
            }

            // Inspection documents are not read: attach them as before.
            guard deadline.kind == .assicurazione || deadline.kind == .bollo else {
                let snapshot = DeadlineSnapshot(deadline)
                deadline.archiveCurrentDocumentIfPresent()
                deadline.documentAttachmentPath = newPath
                if !saveAndReschedule(restoring: snapshot, into: deadline, newDocumentPath: newPath) {
                    saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
                    isShowingSaveError = true
                }
                return
            }

            let parsed = await DocumentParserAI.parseDeadline(
                data: data,
                isPDF: isPDF,
                kind: deadline.kind,
                aiService: LocalAIService.shared,
                language: activeLanguage
            )
            let fill = DeadlineDocumentApplier.fill(
                parsed: parsed,
                kind: deadline.kind,
                form: DeadlineFormValues(
                    expiryDate: deadline.expiryDate,
                    cost: deadline.estimatedCost,
                    providerName: deadline.providerName ?? "",
                    policyNumber: deadline.policyOrContractNumber ?? "",
                    notes: deadline.notes ?? ""
                ),
                userEdited: [],
                recordedExpiryDate: deadline.expiryDate,
                registrationDate: vehicle.registrationDate,
                language: activeLanguage
            )
            undecidedDocumentPath = newPath
            pendingReview = PendingDocumentReview(deadline: deadline, documentPath: newPath, fill: fill)
        }
    }

    /// Applies the user's choice from the confirmation screen. Nothing is written before it.
    private func applyReviewDecision(_ decision: DocumentReviewDecision, review: PendingDocumentReview) {
        undecidedDocumentPath = nil
        let deadline = review.deadline
        let snapshot = DeadlineSnapshot(deadline)
        switch decision {
        case .applyValues:
            deadline.archiveCurrentDocumentIfPresent()
            deadline.documentAttachmentPath = review.documentPath
            deadline.expiryDate = review.fill.values.expiryDate
            deadline.estimatedCost = review.fill.values.cost.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            deadline.providerName = AIParsingHelpers.sanitizedOptionalText(review.fill.values.providerName)
            deadline.policyOrContractNumber = AIParsingHelpers.sanitizedOptionalText(review.fill.values.policyNumber)
            deadline.notes = AIParsingHelpers.sanitizedOptionalText(review.fill.values.notes)
        case .attachOnly:
            deadline.archiveCurrentDocumentIfPresent()
            deadline.documentAttachmentPath = review.documentPath
        case .archiveOnly:
            deadline.archiveOnly(
                ArchivedDeadlineDocument(
                    documentPath: review.documentPath,
                    expiryDate: review.fill.documentDate ?? deadline.expiryDate,
                    cost: review.fill.documentCost
                )
            )
        }
        if !saveAndReschedule(restoring: snapshot, into: deadline, newDocumentPath: review.documentPath) {
            hasPendingSaveError = true
        }
    }

    /// Cancel or swipe-down: the deadline was not touched, so the file just saved is unused.
    private func discardUndecidedDocument() {
        guard let path = undecidedDocumentPath else { return }
        undecidedDocumentPath = nil
        Task {
            try? await LocalMediaStore.shared.delete(relativePath: path)
        }
    }

    /// Review screen closed: delete an undecided file, then show a save error from the decision, if any.
    private func reviewDismissed() {
        discardUndecidedDocument()
        if hasPendingSaveError {
            hasPendingSaveError = false
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }

    /// Saves and reschedules reminders. On failure only `deadline` is put back as it was (other unsaved
    /// changes in the shared context are kept) and the document file just stored is deleted, since
    /// nothing references it any more. Returns false when saving failed.
    private func saveAndReschedule(
        restoring snapshot: DeadlineSnapshot,
        into deadline: DocumentDeadline,
        newDocumentPath: String
    ) -> Bool {
        do {
            try modelContext.save()
        } catch {
            snapshot.restore(into: deadline)
            Task {
                try? await LocalMediaStore.shared.delete(relativePath: newDocumentPath)
            }
            return false
        }
        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: preferences,
            language: activeLanguage
        )
        return true
    }
}
