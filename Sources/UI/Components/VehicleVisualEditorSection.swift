#if canImport(ImagePlayground)
import ImagePlayground
#endif
import PhotosUI
import SwiftUI
import UIKit

/// Reusable studio vehicle visual editor supporting vector silhouettes, accent color swatches,
/// `PhotosPicker` subject cutout generation via `VehicleCutoutProviding` with graceful fallback,
/// and on-device `.imagePlaygroundSheet` studio artwork when supported.
struct VehicleVisualEditorSection: View {
    @Binding var visualStyle: VehicleVisualStyle
    @Binding var silhouetteCategory: SilhouetteCategory
    @Binding var accentHexColor: String
    @Binding var heroImagePath: String?

    let vehicleType: VehicleType
    let brand: String
    let model: String

    private let cutoutService: any VehicleCutoutProviding
    private let onCreatedTempImagePath: @MainActor (String) -> Void

    @Environment(\.locale) private var locale
    #if canImport(ImagePlayground)
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @State private var isShowingImagePlayground = false
    #endif

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isProcessingCutout = false
    @State private var pendingOriginalData: Data?
    @State private var isShowingCutoutFallbackAlert = false
    @State private var cutoutFailureMessage: String = ""
    @State private var isShowingMediaErrorAlert = false
    @State private var mediaErrorMessage: String = ""
    @State private var sessionCreatedPaths: Set<String> = []
    @State private var loadedSourceUIImage: UIImage?

    /// Creates a reusable studio visual editor section bound to a vehicle's visual configuration.
    init(
        visualStyle: Binding<VehicleVisualStyle>,
        silhouetteCategory: Binding<SilhouetteCategory>,
        accentHexColor: Binding<String>,
        heroImagePath: Binding<String?>,
        vehicleType: VehicleType,
        brand: String = "",
        model: String = "",
        cutoutService: any VehicleCutoutProviding = VehicleCutoutService.shared,
        onCreatedTempImagePath: @MainActor @escaping (String) -> Void = { _ in }
    ) {
        self._visualStyle = visualStyle
        self._silhouetteCategory = silhouetteCategory
        self._accentHexColor = accentHexColor
        self._heroImagePath = heroImagePath
        self.vehicleType = vehicleType
        self.brand = brand
        self.model = model
        self.cutoutService = cutoutService
        self.onCreatedTempImagePath = onCreatedTempImagePath
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var accentColor: Color {
        Color(hex: accentHexColor)
    }

    private var orderedSilhouetteCategories: [SilhouetteCategory] {
        let suggested = SilhouetteCategory.suggestedCategories(for: vehicleType)
        let remaining = SilhouetteCategory.allCases.filter { !suggested.contains($0) }
        return suggested + remaining
    }

    private var customAccentColorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: accentHexColor) },
            set: { newColor in
                accentHexColor = newColor.hexString
            }
        )
    }

    #if canImport(ImagePlayground)
    private var imagePlaygroundConcepts: [ImagePlaygroundConcept] {
        let typeLabel = L10n.string(vehicleType.localizationKey, language: activeLanguage)
        let makeModel = [brand, model]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let subject = makeModel.isEmpty ? typeLabel : "\(makeModel) \(typeLabel)"
        let prompt = L10n.format("visual.editor.ai_prompt_format", language: activeLanguage, subject)
        return [.text(prompt)]
    }
    #endif

    var body: some View {
        let baseContent = VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
            stylePickerSection
            mediaActionsSection
            silhouettePickerSection
            accentColorSection
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await handleSelectedPhoto(newItem)
            }
        }
        .task(id: heroImagePath) {
            guard let path = heroImagePath, !path.isEmpty else {
                loadedSourceUIImage = nil
                return
            }
            let decoded = await LocalMediaStore.shared.loadImage(
                relativePath: path,
                maxPixelSize: 1024
            )
            guard !Task.isCancelled else { return }
            loadedSourceUIImage = decoded
        }
        .alert(
            L10n.string("visual.editor.cutout_fallback.title", language: activeLanguage),
            isPresented: $isShowingCutoutFallbackAlert
        ) {
            Button(L10n.string("visual.editor.fallback.keep_original", language: activeLanguage)) {
                Task {
                    await keepPendingOriginalPhoto()
                }
            }
            Button(
                L10n.string("visual.editor.fallback.use_silhouette", language: activeLanguage),
                role: .cancel
            ) {
                Task {
                    await fallbackToVectorSilhouette()
                }
            }
        } message: {
            Text(cutoutFailureMessage)
        }
        .alert(
            L10n.string("visual.editor.media_error.title", language: activeLanguage),
            isPresented: $isShowingMediaErrorAlert
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(mediaErrorMessage)
        }

        #if canImport(ImagePlayground)
        baseContent.imagePlaygroundSheet(
            isPresented: $isShowingImagePlayground,
            concepts: imagePlaygroundConcepts,
            sourceImage: loadedSourceUIImage.map { Image(uiImage: $0) },
            onCompletion: { tempURL in
                handleImagePlaygroundCompletion(tempURL: tempURL)
            },
            onCancellation: {}
        )
        #else
        baseContent
        #endif
    }

    // MARK: - Subsections

    @ViewBuilder
    private var stylePickerSection: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Text(L10n.string("visual.editor.style_title", language: activeLanguage))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Picker(
                L10n.string("visual.editor.style_title", language: activeLanguage),
                selection: $visualStyle
            ) {
                ForEach(VehicleVisualStyle.allCases, id: \.self) { style in
                    Text(L10n.string(style.localizationKey, language: activeLanguage))
                        .tag(style)
                }
            }
            .pickerStyle(.segmented)

            if visualStyle != .silhouette && (heroImagePath?.isEmpty ?? true) {
                Text(L10n.string("visual.editor.missing_media_hint", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var mediaActionsSection: some View {
        let pickPhotoTitle = L10n.string("visual.editor.pick_photo", language: activeLanguage)

        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(spacing: OverstintSpacing.sm) {
                PhotosPicker(
                    selection: $selectedPhotoItem,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label(
                        pickPhotoTitle,
                        systemImage: "photo.on.rectangle.angled"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, OverstintSpacing.sm)
                }
                .buttonStyle(.borderedProminent)
                .tint(accentColor)
                .disabled(isProcessingCutout)

                #if canImport(ImagePlayground)
                if supportsImagePlayground {
                    Button {
                        isShowingImagePlayground = true
                    } label: {
                        Label(
                            L10n.string("visual.editor.generate_artwork", language: activeLanguage),
                            systemImage: "wand.and.sparkles"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, OverstintSpacing.sm)
                    }
                    .buttonStyle(.bordered)
                    .tint(accentColor)
                    .disabled(isProcessingCutout)
                }
                #endif
            }

            if isProcessingCutout {
                HStack(spacing: OverstintSpacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.string("visual.editor.processing_cutout", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if heroImagePath != nil {
                Button(role: .destructive) {
                    Task {
                        await removeCurrentHeroMedia()
                    }
                } label: {
                    Label(
                        L10n.string("visual.editor.remove_photo", language: activeLanguage),
                        systemImage: "trash"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private var silhouettePickerSection: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack {
                Text(
                    L10n.string(
                        visualStyle == .silhouette
                            ? "visual.editor.silhouette_title"
                            : "visual.editor.silhouette_fallback_title",
                        language: activeLanguage
                    )
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

                Spacer()

                if visualStyle != .silhouette {
                    Button(L10n.string("visual.editor.use_silhouette_button", language: activeLanguage)) {
                        visualStyle = .silhouette
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OverstintSpacing.sm) {
                    ForEach(orderedSilhouetteCategories, id: \.self) { category in
                        let isSelected = silhouetteCategory == category
                        Button {
                            silhouetteCategory = category
                            if heroImagePath == nil {
                                visualStyle = .silhouette
                            }
                        } label: {
                            VStack(spacing: OverstintSpacing.xs) {
                                VehicleSilhouetteView(
                                    category: category,
                                    accentColor: accentColor,
                                    size: CGSize(width: 84, height: 38),
                                    showShadow: false
                                )

                                Text(L10n.string(category.localizationKey, language: activeLanguage))
                                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? accentColor : .secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, OverstintSpacing.sm)
                            .padding(.vertical, OverstintSpacing.sm)
                            .frame(width: 108)
                            .background(
                                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                    .fill(isSelected ? accentColor.opacity(0.14) : Color(uiColor: .tertiarySystemGroupedBackground))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? accentColor : Color.primary.opacity(0.08),
                                        lineWidth: isSelected ? 1.5 : 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private var accentColorSection: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack {
                Text(L10n.string("visual.editor.accent_color_title", language: activeLanguage))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                ColorPicker(
                    L10n.string("visual.editor.custom_color", language: activeLanguage),
                    selection: customAccentColorBinding,
                    supportsOpacity: false
                )
                .labelsHidden()
                .accessibilityLabel(L10n.string("visual.editor.custom_color", language: activeLanguage))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OverstintSpacing.sm) {
                    ForEach(VehicleAccentPalette.swatches) { swatch in
                        let isSelected = VehicleAccentPalette.swatch(forHex: accentHexColor)?.id == swatch.id
                        Button {
                            accentHexColor = swatch.hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(swatch.color)
                                    .frame(width: 30, height: 30)

                                if isSelected {
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: 2)
                                        .frame(width: 24, height: 24)
                                }
                            }
                            .padding(3)
                            .overlay(
                                Circle()
                                    .strokeBorder(isSelected ? swatch.color : Color.clear, lineWidth: 2)
                            )
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.string(swatch.labelKey, language: activeLanguage))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Media Pipeline

    private func handleSelectedPhoto(_ item: PhotosPickerItem) async {
        selectedPhotoItem = nil
        let rawData: Data?
        do {
            rawData = try await item.loadTransferable(type: Data.self)
        } catch {
            mediaErrorMessage = L10n.string("visual.editor.error.photo_load", language: activeLanguage)
            isShowingMediaErrorAlert = true
            return
        }

        guard let rawData, !rawData.isEmpty else {
            mediaErrorMessage = L10n.string("visual.editor.error.photo_load", language: activeLanguage)
            isShowingMediaErrorAlert = true
            return
        }

        pendingOriginalData = rawData
        isProcessingCutout = true
        defer { isProcessingCutout = false }

        let pngData: Data
        do {
            pngData = try await cutoutService.makeCutoutPNG(from: rawData, maxDimension: 1024)
        } catch let cutoutError as VehicleCutoutError {
            cutoutFailureMessage = localizedCutoutErrorMessage(cutoutError)
            isShowingCutoutFallbackAlert = true
            return
        } catch {
            cutoutFailureMessage = L10n.string("visual.editor.cutout_fallback.generic", language: activeLanguage)
            isShowingCutoutFallbackAlert = true
            return
        }

        do {
            let newPath = try await LocalMediaStore.shared.saveProcessedPNG(
                pngData,
                subdirectory: "cutouts"
            )
            await applySavedMediaPath(newPath, style: .cutoutPhoto)
            pendingOriginalData = nil
        } catch {
            cutoutFailureMessage = L10n.string("visual.editor.cutout_fallback.generic", language: activeLanguage)
            isShowingCutoutFallbackAlert = true
        }
    }

    private func keepPendingOriginalPhoto() async {
        guard let originalData = pendingOriginalData else {
            await fallbackToVectorSilhouette()
            return
        }
        defer { pendingOriginalData = nil }

        do {
            let newPath = try await LocalMediaStore.shared.saveImageData(
                originalData,
                subdirectory: "vehicles",
                maxPixelSize: 1024
            )
            await applySavedMediaPath(newPath, style: .cutoutPhoto)
        } catch {
            mediaErrorMessage = L10n.string("visual.editor.error.photo_save", language: activeLanguage)
            isShowingMediaErrorAlert = true
        }
    }

    private func fallbackToVectorSilhouette() async {
        pendingOriginalData = nil
        await deleteCurrentSessionMediaIfNeeded()
        heroImagePath = nil
        visualStyle = .silhouette
    }

    private func removeCurrentHeroMedia() async {
        pendingOriginalData = nil
        await deleteCurrentSessionMediaIfNeeded()
        heroImagePath = nil
        visualStyle = .silhouette
    }

    #if canImport(ImagePlayground)
    private func handleImagePlaygroundCompletion(tempURL: URL) {
        let accessed = tempURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                tempURL.stopAccessingSecurityScopedResource()
            }
        }

        guard let data = try? Data(contentsOf: tempURL), !data.isEmpty else {
            mediaErrorMessage = L10n.string("visual.editor.error.ai_import", language: activeLanguage)
            isShowingMediaErrorAlert = true
            return
        }

        Task {
            await saveIllustratedArtwork(from: data)
        }
    }

    private func saveIllustratedArtwork(from rawData: Data) async {
        do {
            let newPath = try await LocalMediaStore.shared.saveImageData(
                rawData,
                subdirectory: "illustrations",
                maxPixelSize: 1024
            )
            await applySavedMediaPath(newPath, style: .illustratedAI)
        } catch {
            mediaErrorMessage = L10n.string("visual.editor.error.ai_import", language: activeLanguage)
            isShowingMediaErrorAlert = true
        }
    }
    #endif

    private func applySavedMediaPath(_ newPath: String, style: VehicleVisualStyle) async {
        if let previousPath = heroImagePath,
           previousPath != newPath,
           sessionCreatedPaths.contains(previousPath) {
            try? await LocalMediaStore.shared.delete(relativePath: previousPath)
            sessionCreatedPaths.remove(previousPath)
        }
        sessionCreatedPaths.insert(newPath)
        onCreatedTempImagePath(newPath)
        heroImagePath = newPath
        visualStyle = style
    }

    private func deleteCurrentSessionMediaIfNeeded() async {
        guard let existingPath = heroImagePath,
              sessionCreatedPaths.contains(existingPath)
        else {
            return
        }
        try? await LocalMediaStore.shared.delete(relativePath: existingPath)
        sessionCreatedPaths.remove(existingPath)
    }

    private func localizedCutoutErrorMessage(_ error: VehicleCutoutError) -> String {
        switch error {
        case .noForegroundDetected:
            L10n.string("visual.editor.cutout_fallback.no_subject", language: activeLanguage)
        case .visionUnavailable:
            L10n.string("visual.editor.cutout_fallback.unavailable", language: activeLanguage)
        case .invalidImageData, .renderingFailed, .pngEncodingFailed:
            L10n.string("visual.editor.cutout_fallback.generic", language: activeLanguage)
        }
    }
}
