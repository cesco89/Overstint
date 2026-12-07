import SwiftData
import SwiftUI

/// Modal sheet displaying an on-device bilingual Pre-Circuit Briefing via `PaddockAssistantAI`,
/// seamlessly combining Apple Intelligence generation with deterministic offline telemetry fallback.
struct CircuitBriefingSheet: View {
    let vehicle: Vehicle
    let initialCircuitName: String
    let weatherCondition: TrackWeather
    let ambientTempC: Double?
    let trackTempC: Double?
    let activeSetup: VehicleSetup?
    let aiService: any LocalAIServiceProviding

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()
    @State private var circuitName: String
    @State private var isShowingCircuitPicker = false
    @State private var result: CircuitBriefingResult?
    @State private var isLoading: Bool = false
    @State private var briefingTask: Task<Void, Never>?
    @State private var activeRequestID: UUID?
    @State private var hasCompletedInitialLoad: Bool = false

    /// Creates a pre-circuit briefing sheet for a vehicle and optional track-day context.
    init(
        vehicle: Vehicle,
        initialCircuitName: String = "",
        weatherCondition: TrackWeather = .sunny,
        ambientTempC: Double? = nil,
        trackTempC: Double? = nil,
        activeSetup: VehicleSetup? = nil,
        aiService: any LocalAIServiceProviding = LocalAIService.shared
    ) {
        self.vehicle = vehicle
        self.initialCircuitName = initialCircuitName
        self.weatherCondition = weatherCondition
        self.ambientTempC = ambientTempC
        self.trackTempC = trackTempC
        self.activeSetup = activeSetup
        self.aiService = aiService
        self._circuitName = State(initialValue: initialCircuitName)
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var resolvedPreferences: AppPreferences {
        environmentPreferences ?? fallbackPreferences
    }

    private var activePressureUnit: TrackEngine.PressureUnitPreference {
        resolvedPreferences.effectivePressureUnit(locale: locale)
    }

    private var activeTemperatureUnit: TemperatureUnitPreference {
        resolvedPreferences.effectiveTemperatureUnit(locale: locale)
    }

    private var isCircuitEditable: Bool {
        initialCircuitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var trimmedCircuitName: String {
        circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var resolvedActiveSetup: VehicleSetup? {
        if let activeSetup {
            return activeSetup
        }
        guard let activeID = vehicle.activeSetupID else { return nil }
        return vehicle.setups.first { $0.id == activeID }
    }

    private var suggestedCircuits: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        let orderedDays = vehicle.trackDays.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        for day in orderedDays {
            let trimmed = day.circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    private var briefingTaskID: String {
        [
            activeLanguage.rawValue,
            activePressureUnit.rawValue,
            activeTemperatureUnit.rawValue,
            resolvedActiveSetup?.id.uuidString ?? "none",
            weatherCondition.rawValue
        ].joined(separator: "|")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                    headerCard

                    if isCircuitEditable {
                        circuitSelectorCard
                    }

                    briefingContentCard
                    onDeviceNoteCard
                }
                .padding(.horizontal, OverstintSpacing.lg)
                .padding(.vertical, OverstintSpacing.md)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(L10n.string("track.briefing.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        startBriefingRefresh(debounce: false)
                    } label: {
                        Label(
                            L10n.string("track.briefing.refresh", language: activeLanguage),
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .disabled(isLoading)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.done", language: activeLanguage)) {
                        cancelActiveBriefingTask()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .task(id: briefingTaskID) {
                await generateBriefingImmediately()
                hasCompletedInitialLoad = true
            }
            .onChange(of: circuitName) { _, _ in
                guard hasCompletedInitialLoad else { return }
                startBriefingRefresh(debounce: true)
            }
            .onDisappear {
                cancelActiveBriefingTask()
            }
        }
    }

    // MARK: - Cards

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                Image(systemName: "flag.checkered.2.crossed")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.purple)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        trimmedCircuitName.isEmpty
                            ? L10n.string("track.briefing.circuit_unselected", language: activeLanguage)
                            : trimmedCircuitName
                    )
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)

                    Text(vehicle.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OverstintSpacing.sm) {
                    OverstintPillBadge(
                        titleKey: weatherCondition.localizationKey,
                        systemImage: weatherSymbol(for: weatherCondition),
                        tint: .cyan
                    )

                    if let ambientTempC {
                        let ambientText = resolvedPreferences.formatTemperature(
                            fromCelsius: ambientTempC,
                            locale: locale
                        )
                        OverstintPillBadge(
                            verbatim: L10n.format(
                                "track.briefing.header.ambient_format",
                                language: activeLanguage,
                                ambientText
                            ),
                            systemImage: "thermometer.medium",
                            tint: .orange
                        )
                    }

                    if let trackTempC {
                        let trackText = resolvedPreferences.formatTemperature(
                            fromCelsius: trackTempC,
                            locale: locale
                        )
                        OverstintPillBadge(
                            verbatim: L10n.format(
                                "track.briefing.header.track_format",
                                language: activeLanguage,
                                trackText
                            ),
                            systemImage: "road.lanes",
                            tint: .red
                        )
                    }

                    if let setup = resolvedActiveSetup {
                        OverstintPillBadge(
                            verbatim: setup.name,
                            systemImage: "slider.horizontal.3",
                            tint: .green
                        )
                    } else {
                        OverstintPillBadge(
                            verbatim: L10n.format(
                                "track.briefing.header.setup_none_format",
                                language: activeLanguage,
                                L10n.string("common.none", language: activeLanguage)
                            ),
                            systemImage: "slider.horizontal.3",
                            tint: .secondary
                        )
                    }
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private var circuitSelectorCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Text(L10n.string("track.briefing.circuit_input_label", language: activeLanguage))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField(
                L10n.string("track.briefing.circuit_input_placeholder", language: activeLanguage),
                text: $circuitName
            )
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .onSubmit {
                startBriefingRefresh(debounce: false)
            }
            .padding(.horizontal, OverstintSpacing.md)
            .padding(.vertical, OverstintSpacing.sm)
            .background(
                RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
            )

            Button {
                isShowingCircuitPicker = true
            } label: {
                Label(
                    L10n.string("circuit.picker.choose_button", language: activeLanguage),
                    systemImage: "list.bullet"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)

            if !suggestedCircuits.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OverstintSpacing.sm) {
                        ForEach(suggestedCircuits, id: \.self) { circuit in
                            let isSelected = trimmedCircuitName.caseInsensitiveCompare(circuit) == .orderedSame
                            Button {
                                circuitName = circuit
                                startBriefingRefresh(debounce: false)
                            } label: {
                                OverstintPillBadge(
                                    verbatim: circuit,
                                    systemImage: "flag.checkered",
                                    tint: isSelected ? .purple : .secondary
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
        .sheet(isPresented: $isShowingCircuitPicker) {
            CircuitPickerSheet(mode: .circuitOnly) { selection in
                circuitName = selection.displayName
                startBriefingRefresh(debounce: false)
            }
        }
    }

    private var briefingContentCard: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            HStack(spacing: OverstintSpacing.sm) {
                if let result {
                    if result.isAIGenerated {
                        OverstintPillBadge(
                            titleKey: "track.briefing.badge.ai",
                            systemImage: "sparkles",
                            tint: .purple
                        )
                    } else {
                        OverstintPillBadge(
                            titleKey: "track.briefing.badge.offline",
                            systemImage: "sparkles.slash",
                            tint: .secondary
                        )
                    }
                } else {
                    OverstintPillBadge(
                        titleKey: "track.briefing.badge.preparing",
                        systemImage: "sparkles",
                        tint: .purple
                    )
                }

                Spacer()

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if let result {
                Text(result.summary)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if !result.bulletPoints.isEmpty {
                    Divider()

                    VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                        Text(L10n.string("track.briefing.reminders_title", language: activeLanguage))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ForEach(Array(result.bulletPoints.enumerated()), id: \.offset) { index, bullet in
                            HStack(alignment: .top, spacing: OverstintSpacing.sm) {
                                Text("\(index + 1)")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(result.isAIGenerated ? Color.purple : Color.accentColor)
                                    .frame(width: 22, height: 22)
                                    .background(
                                        Circle()
                                            .fill(
                                                (result.isAIGenerated ? Color.purple : Color.accentColor)
                                                    .opacity(0.14)
                                            )
                                    )
                                    .accessibilityHidden(true)

                                Text(bullet)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Divider()

                Button {
                    startBriefingRefresh(debounce: false)
                } label: {
                    Label(
                        L10n.string("track.briefing.refresh", language: activeLanguage),
                        systemImage: "arrow.clockwise"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(result.isAIGenerated ? .purple : .accentColor)
                .disabled(isLoading)
            } else {
                HStack(spacing: OverstintSpacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.string("track.briefing.loading_label", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.sm)
            }
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    private var onDeviceNoteCard: some View {
        HStack(alignment: .top, spacing: OverstintSpacing.sm) {
            Image(systemName: "lock.shield.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
                .accessibilityHidden(true)

            Text(L10n.string("track.briefing.on_device_note", language: activeLanguage))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(OverstintSpacing.lg)
        .overstintSurfaceCard()
    }

    // MARK: - Briefing Execution & Helpers

    private func startBriefingRefresh(debounce: Bool) {
        briefingTask?.cancel()
        let runID = UUID()
        activeRequestID = runID
        isLoading = true

        briefingTask = Task {
            if debounce {
                try? await Task.sleep(for: .milliseconds(350))
            }
            guard !Task.isCancelled, activeRequestID == runID else { return }
            await performBriefing(runID: runID)
        }
    }

    private func generateBriefingImmediately() async {
        briefingTask?.cancel()
        briefingTask = nil
        let runID = UUID()
        activeRequestID = runID
        isLoading = true
        await performBriefing(runID: runID)
    }

    private func performBriefing(runID: UUID) async {
        defer {
            if activeRequestID == runID {
                isLoading = false
            }
        }

        let input = PaddockAssistantAI.makeCircuitBriefingInput(
            for: vehicle,
            circuitName: circuitName,
            weatherCondition: weatherCondition,
            ambientTempC: ambientTempC,
            trackTempC: trackTempC,
            activeSetup: resolvedActiveSetup,
            pressureUnit: activePressureUnit,
            temperatureUnit: activeTemperatureUnit,
            language: activeLanguage
        )

        let generated = await PaddockAssistantAI(aiService: aiService).generateCircuitBriefing(
            input: input,
            locale: locale
        )

        guard !Task.isCancelled, activeRequestID == runID else { return }
        result = generated
    }

    private func cancelActiveBriefingTask() {
        briefingTask?.cancel()
        briefingTask = nil
        activeRequestID = nil
        isLoading = false
    }

    private func weatherSymbol(for weather: TrackWeather) -> String {
        switch weather {
        case .sunny: "sun.max.fill"
        case .cloudy: "cloud.fill"
        case .damp: "cloud.drizzle.fill"
        case .wet: "cloud.rain.fill"
        }
    }
}
