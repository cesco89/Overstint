import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Modal invoice scanner supporting `PhotosPicker` images and `fileImporter` PDFs/images,
/// offline `Vision`/`PDFKit` OCR fallback, optional Apple Intelligence structured extraction,
/// extracted field preview, and deterministic cleanup of unapplied temp scan attachments.
struct InvoiceScannerSheet: View {
    private static let maxImportFileSizeBytes = 30 * 1024 * 1024

    private enum ScannerInputError: Error {
        case emptyFile
        case fileTooLarge
        case unreadablePhoto
        case unreadableFile

        var localizationKey: String {
            switch self {
            case .emptyFile:
                "service.ai.invoice.error.empty_file"
            case .fileTooLarge:
                "service.ai.invoice.error.file_too_large"
            case .unreadablePhoto:
                "service.ai.invoice.error.photo_load_failed"
            case .unreadableFile:
                "service.ai.invoice.error.file_read_failed"
            }
        }
    }

    let vehicleContext: AIVehicleContext
    let allowAttachment: Bool
    let aiService: any LocalAIServiceProviding
    let ocrService: any InvoiceOCRProviding
    let mediaStore: LocalMediaStore
    let onApply: @MainActor (ServiceLogAIPrefill) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isShowingFileImporter = false
    @State private var attachScanToLog: Bool
    @State private var isProcessing = false
    @State private var isCanceling = false
    @State private var activeScanID: UUID?
    @State private var processingTask: Task<Void, Never>?
    @State private var parseResult: InvoiceParseResult?
    @State private var previewThumbnail: UIImage?
    @State private var isRawOCRExpanded = false
    @State private var errorMessage: String?
    @State private var unappliedAttachmentPaths: Set<String> = []

    /// Creates an invoice scanner sheet bound to a `Sendable` vehicle context snapshot.
    init(
        vehicleContext: AIVehicleContext,
        allowAttachment: Bool,
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        ocrService: any InvoiceOCRProviding = InvoiceOCRService.shared,
        mediaStore: LocalMediaStore = .shared,
        onApply: @escaping @MainActor (ServiceLogAIPrefill) -> Void
    ) {
        self.vehicleContext = vehicleContext
        self.allowAttachment = allowAttachment
        self.aiService = aiService
        self.ocrService = ocrService
        self.mediaStore = mediaStore
        self.onApply = onApply
        self._attachScanToLog = State(initialValue: allowAttachment)
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var availabilityStatus: AIAvailabilityStatus {
        aiService.availability()
    }

    var body: some View {
        NavigationStack {
            Form {
                availabilitySectionIfNeeded
                sourcePickersSection

                if isProcessing {
                    processingSection
                }

                if let errorMessage {
                    errorSection(message: errorMessage)
                }

                if let result = parseResult {
                    if let aiError = result.aiError {
                        ocrFallbackBannerSection(aiError: aiError)
                    }

                    if result.parsedData != nil {
                        parsedPreviewSection(result: result)
                    }

                    rawOCRSection(ocrResult: result.ocrResult)
                }
            }
            .navigationTitle(L10n.string("service.add.ai.scan_invoice", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        Task {
                            await cancelSheet()
                        }
                    }
                    .disabled(isCanceling)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("service.ai.invoice.apply", language: activeLanguage)) {
                        applyResult()
                    }
                    .fontWeight(.semibold)
                    .disabled(parseResult == nil || isProcessing || isCanceling)
                }
            }
            .interactiveDismissDisabled(isProcessing || !unappliedAttachmentPaths.isEmpty)
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                selectedPhotoItem = nil
                startPhotoScan(item: newItem)
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.pdf, .image],
                allowsMultipleSelection: false
            ) { result in
                handleFileImporterCompletion(result)
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var availabilitySectionIfNeeded: some View {
        if case .unavailable(let reason) = availabilityStatus, parseResult?.aiError == nil {
            Section {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    OverstintPillBadge(
                        titleKey: reason.localizationKey,
                        systemImage: "sparkles.slash",
                        tint: .orange
                    )

                    Text(L10n.string("service.ai.invoice.ocr_fallback_banner", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
                .listRowBackground(Color.orange.opacity(0.08))
            }
        }
    }

    private var sourcePickersSection: some View {
        Section(L10n.string("service.ai.invoice.section.source", language: activeLanguage)) {
            PhotosPicker(
                selection: $selectedPhotoItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Label(
                    L10n.string("service.ai.invoice.pick_photo", language: activeLanguage),
                    systemImage: "photo.on.rectangle.angled"
                )
                .font(.subheadline.weight(.semibold))
            }
            .disabled(isCanceling)

            Button {
                isShowingFileImporter = true
            } label: {
                Label(
                    L10n.string("service.ai.invoice.import_file", language: activeLanguage),
                    systemImage: "doc.badge.plus"
                )
                .font(.subheadline.weight(.semibold))
            }
            .disabled(isCanceling)

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Toggle(
                    L10n.string("service.ai.invoice.attach_scan", language: activeLanguage),
                    isOn: $attachScanToLog
                )
                .disabled(!allowAttachment || isCanceling)

                if !allowAttachment {
                    Text(L10n.string("service.ai.invoice.attach_limit_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var processingSection: some View {
        Section {
            HStack(spacing: OverstintSpacing.md) {
                ProgressView()
                Text(L10n.string("service.ai.invoice.processing", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, OverstintSpacing.xs)
        }
    }

    private func errorSection(message: String) -> some View {
        Section {
            Label {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            .padding(.vertical, OverstintSpacing.xs)
        }
    }

    private func ocrFallbackBannerSection(aiError: AIServiceError) -> some View {
        Section {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                OverstintPillBadge(
                    titleKey: aiError.unavailabilityReason?.localizationKey ?? aiError.localizationKey,
                    systemImage: "doc.text.viewfinder",
                    tint: .orange
                )

                Text(L10n.string("service.ai.invoice.ocr_fallback_banner", language: activeLanguage))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, OverstintSpacing.xs)
            .listRowBackground(Color.orange.opacity(0.08))
        }
    }

    private func parsedPreviewSection(result: InvoiceParseResult) -> some View {
        let prefill = result.prefill
        let matchedNames = resolvedMatchedComponentNames(for: prefill.matchedComponentIDs)

        return Section(L10n.string("service.ai.invoice.section.preview", language: activeLanguage)) {
            if let thumbnail = previewThumbnail, allowAttachment && attachScanToLog {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous))
                    .padding(.vertical, OverstintSpacing.xs)
            }

            if let category = prefill.category {
                LabeledContent(L10n.string("service.add.field.category", language: activeLanguage)) {
                    OverstintPillBadge(
                        titleKey: category.localizationKey,
                        systemImage: category.systemImage,
                        tint: category.color
                    )
                }
            }

            if let title = prefill.title {
                LabeledContent(L10n.string("service.add.field.title", language: activeLanguage), value: title)
            }

            if let date = prefill.date {
                LabeledContent(
                    L10n.string("service.add.field.date", language: activeLanguage),
                    value: date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
                )
            }

            if let workshop = prefill.workshopName {
                LabeledContent(L10n.string("service.add.field.workshop_name", language: activeLanguage), value: workshop)
            }

            if let performer = prefill.performedBy {
                LabeledContent(
                    L10n.string("service.add.field.performed_by", language: activeLanguage),
                    value: L10n.string(performer.localizationKey, language: activeLanguage)
                )
            }

            if let counter = prefill.counterAtService {
                LabeledContent(
                    L10n.string("service.add.field.counter", language: activeLanguage),
                    value: OverstintFormatters.counter(counter, unit: vehicleContext.usageUnit, language: activeLanguage)
                )
            }

            if let parts = prefill.partsCost {
                LabeledContent(
                    L10n.string("service.add.field.parts_cost", language: activeLanguage),
                    value: OverstintFormatters.currency(parts, locale: locale)
                )
            }

            if let labor = prefill.laborCost {
                LabeledContent(
                    L10n.string("service.add.field.labor_cost", language: activeLanguage),
                    value: OverstintFormatters.currency(labor, locale: locale)
                )
            }

            if let totalOverride = prefill.totalCostOverride {
                LabeledContent(
                    L10n.string("service.add.field.manual_total_cost", language: activeLanguage),
                    value: OverstintFormatters.currency(totalOverride, locale: locale)
                )
            }

            if prefill.category == .ordinary || !prefill.matchedComponentIDs.isEmpty {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    LabeledContent(
                        L10n.string("service.ai.invoice.matched_components", language: activeLanguage),
                        value: L10n.format(
                            "service.add.components.selected_count",
                            language: activeLanguage,
                            Int64(prefill.matchedComponentIDs.count)
                        )
                    )
                    if !matchedNames.isEmpty {
                        Text(matchedNames.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let symptom = prefill.symptomDescription {
                LabeledContent(L10n.string("service.add.field.symptom", language: activeLanguage), value: symptom)
            }

            if let claim = prefill.claimNumber {
                LabeledContent(L10n.string("service.add.field.claim_number", language: activeLanguage), value: claim)
            }

            if let notes = prefill.notes {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("service.add.field.notes", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
            }
        }
    }

    private func rawOCRSection(ocrResult: InvoiceOCRResult) -> some View {
        Section {
            if parseResult?.parsedData == nil,
               let thumbnail = previewThumbnail,
               allowAttachment && attachScanToLog {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous))
                    .padding(.vertical, OverstintSpacing.xs)
            }

            DisclosureGroup(
                L10n.string("service.ai.invoice.raw_ocr_disclosure", language: activeLanguage),
                isExpanded: $isRawOCRExpanded
            ) {
                Text(ocrResult.text)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(.vertical, OverstintSpacing.xs)
            }
        }
    }

    // MARK: - Actions & Scan Lifecycle

    private func startPhotoScan(item: PhotosPickerItem) {
        enqueueScan {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw ScannerInputError.unreadablePhoto
            }
            guard !data.isEmpty else {
                throw ScannerInputError.emptyFile
            }
            guard data.count <= Self.maxImportFileSizeBytes else {
                throw ScannerInputError.fileTooLarge
            }
            return .imageData(data)
        }
    }

    private func handleFileImporterCompletion(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let input = try loadImportedInput(from: url)
                enqueueScan { input }
            } catch let scanError as ScannerInputError {
                errorMessage = L10n.string(scanError.localizationKey, language: activeLanguage)
            } catch {
                errorMessage = L10n.string(ScannerInputError.unreadableFile.localizationKey, language: activeLanguage)
            }
        case .failure(let error):
            if (error as? CancellationError) == nil {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadImportedInput(from url: URL) throws -> InvoiceDocumentInput {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let fileSize = values.fileSize,
           fileSize > Self.maxImportFileSizeBytes {
            throw ScannerInputError.fileTooLarge
        }

        let data: Data
        do {
            data = try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch {
            throw ScannerInputError.unreadableFile
        }

        guard !data.isEmpty else {
            throw ScannerInputError.emptyFile
        }
        guard data.count <= Self.maxImportFileSizeBytes else {
            throw ScannerInputError.fileTooLarge
        }

        let detectedType = UTType(filenameExtension: url.pathExtension)
            ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)

        if detectedType?.conforms(to: .pdf) == true {
            return .pdfData(data)
        }
        return .imageData(data)
    }

    private func enqueueScan(_ operation: @escaping @MainActor () async throws -> InvoiceDocumentInput) {
        guard !isCanceling else { return }
        let previousTask = processingTask
        previousTask?.cancel()

        let scanID = UUID()
        activeScanID = scanID
        isProcessing = true
        errorMessage = nil

        processingTask = Task {
            if let previousTask {
                _ = await previousTask.value
            }
            defer {
                if activeScanID == scanID {
                    isProcessing = false
                }
            }

            guard !Task.isCancelled, !isCanceling, activeScanID == scanID else {
                return
            }

            await deleteUnappliedAttachments()
            parseResult = nil
            previewThumbnail = nil

            do {
                let input = try await operation()
                guard !Task.isCancelled, !isCanceling, activeScanID == scanID else {
                    return
                }

                let result = try await InvoiceParserAI(
                    aiService: aiService,
                    ocrService: ocrService,
                    mediaStore: mediaStore
                ).parseInvoice(
                    input: input,
                    vehicleContext: vehicleContext,
                    language: activeLanguage,
                    attachDocumentImage: allowAttachment && attachScanToLog,
                    referenceDate: .now,
                    calendar: calendar
                )

                if Task.isCancelled || isCanceling || activeScanID != scanID {
                    await deletePaths(result.prefill.attachmentPaths)
                    return
                }

                for path in result.prefill.attachmentPaths {
                    unappliedAttachmentPaths.insert(path)
                }
                parseResult = result
                isRawOCRExpanded = (result.parsedData == nil)

                if let firstPath = result.prefill.attachmentPaths.first {
                    previewThumbnail = await mediaStore.loadImage(relativePath: firstPath, maxPixelSize: 512)
                }
            } catch is CancellationError {
                return
            } catch let scanError as ScannerInputError {
                if activeScanID == scanID {
                    errorMessage = L10n.string(scanError.localizationKey, language: activeLanguage)
                }
            } catch let ocrError as InvoiceOCRError {
                if activeScanID == scanID {
                    errorMessage = L10n.string(ocrError.localizationKey, language: activeLanguage)
                }
            } catch {
                if activeScanID == scanID {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func applyResult() {
        guard let result = parseResult, !isProcessing, !isCanceling else {
            return
        }

        let shouldKeepAttachments = allowAttachment && attachScanToLog
        var finalPrefill = result.prefill

        if shouldKeepAttachments {
            unappliedAttachmentPaths.removeAll()
        } else {
            finalPrefill.attachmentPaths = []
            let pathsToDelete = Array(unappliedAttachmentPaths)
            unappliedAttachmentPaths.removeAll()
            if !pathsToDelete.isEmpty {
                Task.detached(priority: .utility) { [mediaStore] in
                    for path in pathsToDelete {
                        try? await mediaStore.delete(relativePath: path)
                    }
                }
            }
        }

        onApply(finalPrefill)
        dismiss()
    }

    private func cancelSheet() async {
        isCanceling = true
        processingTask?.cancel()
        if let processingTask {
            await processingTask.value
        }
        await deleteUnappliedAttachments()
        dismiss()
    }

    private func deleteUnappliedAttachments() async {
        let pathsToDelete = Array(unappliedAttachmentPaths)
        unappliedAttachmentPaths.removeAll()
        await deletePaths(pathsToDelete)
    }

    private func deletePaths(_ paths: [String]) async {
        for path in paths {
            try? await mediaStore.delete(relativePath: path)
        }
    }

    private func resolvedMatchedComponentNames(for ids: [UUID]) -> [String] {
        let idSet = Set(ids)
        return vehicleContext.components
            .filter { idSet.contains($0.id) }
            .map(\.name)
    }
}
