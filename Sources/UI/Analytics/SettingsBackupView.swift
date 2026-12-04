import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings and Data Portability view controlling locale/unit overrides (ADR-005),
/// iOS per-app language navigation, local notification & odometer reminder scheduling,
/// on-device Apple Intelligence & Vision status, and validated `.zip` backup/restore.
struct SettingsBackupView: View {
    private static let defaultCurrencyCodes = [
        "EUR", "USD", "GBP", "CHF", "JPY", "CAD", "AUD", "SEK", "NOK"
    ]
    private static let defaultNotificationHours = Array(7...21)
    private static let defaultOdometerCadenceDays = [14, 30, 60, 90]

    private let notificationClient: any NotificationCenterClient

    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var fallbackPreferences = AppPreferences()
    @State private var notificationAuthorizationState: NotificationAuthorizationState = .notDetermined
    @State private var pendingAlertCount: Int = 0
    @State private var isReschedulingNotifications = false
    @State private var activeRescheduleID: UUID?
    @State private var notificationRescheduleTask: Task<Void, Never>?

    init(notificationClient: any NotificationCenterClient = UserNotificationCenterClient()) {
        self.notificationClient = notificationClient
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var resolvedPreferences: AppPreferences {
        environmentPreferences ?? fallbackPreferences
    }

    private var detectedCurrencyCode: String {
        OverstintFormatters.detectedCurrencyCode(locale: locale)
    }

    private var detectedPressureUnit: TrackEngine.PressureUnitPreference {
        OverstintFormatters.detectedPressureUnit(locale: locale)
    }

    private var detectedTemperatureUnit: TemperatureUnitPreference {
        OverstintFormatters.detectedTemperatureUnit(locale: locale)
    }

    private var currencyOptions: [String] {
        var options = Self.defaultCurrencyCodes
        if let override = resolvedPreferences.currencyCodeOverride,
           !options.contains(override) {
            options.append(override)
        }
        return options
    }

    private var notificationHourOptions: [Int] {
        let currentHour = resolvedPreferences.notificationHour
        if Self.defaultNotificationHours.contains(currentHour) {
            return Self.defaultNotificationHours
        }
        return (Self.defaultNotificationHours + [currentHour]).sorted()
    }

    private var odometerCadenceOptions: [Int] {
        let currentCadence = resolvedPreferences.odometerReminderIntervalDays
        if Self.defaultOdometerCadenceDays.contains(currentCadence) {
            return Self.defaultOdometerCadenceDays
        }
        return (Self.defaultOdometerCadenceDays + [currentCadence]).sorted()
    }

    private var currencyOverrideBinding: Binding<String?> {
        Binding(
            get: { resolvedPreferences.currencyCodeOverride },
            set: { resolvedPreferences.currencyCodeOverride = $0 }
        )
    }

    private var pressureOverrideBinding: Binding<TrackEngine.PressureUnitPreference?> {
        Binding(
            get: { resolvedPreferences.pressureUnitOverride },
            set: { resolvedPreferences.pressureUnitOverride = $0 }
        )
    }

    private var temperatureOverrideBinding: Binding<TemperatureUnitPreference?> {
        Binding(
            get: { resolvedPreferences.temperatureUnitOverride },
            set: { resolvedPreferences.temperatureUnitOverride = $0 }
        )
    }

    private var notificationsEnabledBinding: Binding<Bool> {
        Binding(
            get: { resolvedPreferences.notificationsEnabled },
            set: { newValue in
                resolvedPreferences.notificationsEnabled = newValue
                enqueueNotificationReschedule(
                    requestAuthorizationIfNeeded: newValue && notificationAuthorizationState == .notDetermined
                )
            }
        )
    }

    private var notificationHourBinding: Binding<Int> {
        Binding(
            get: { resolvedPreferences.notificationHour },
            set: { newValue in
                resolvedPreferences.notificationHour = newValue
                enqueueNotificationReschedule(requestAuthorizationIfNeeded: false)
            }
        )
    }

    private var odometerReminderEnabledBinding: Binding<Bool> {
        Binding(
            get: { resolvedPreferences.odometerReminderEnabled },
            set: { newValue in
                resolvedPreferences.odometerReminderEnabled = newValue
                enqueueNotificationReschedule(requestAuthorizationIfNeeded: false)
            }
        )
    }

    private var odometerReminderCadenceBinding: Binding<Int> {
        Binding(
            get: { resolvedPreferences.odometerReminderIntervalDays },
            set: { newValue in
                resolvedPreferences.odometerReminderIntervalDays = newValue
                enqueueNotificationReschedule(requestAuthorizationIfNeeded: false)
            }
        )
    }

    private var aiAvailability: AIAvailabilityStatus {
        LocalAIService.shared.availability()
    }

    var body: some View {
        NavigationStack {
            Form {
                unitsAndCurrencySection
                languageSection
                notificationsSection
                intelligenceAndVisionSection
            }
            .navigationTitle(L10n.string("tab.settings", language: activeLanguage))
            .task {
                await refreshNotificationStatus()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task {
                        await refreshNotificationStatus()
                    }
                }
            }
        }
    }

    // MARK: - Section 1: Units & Currency (ADR-005)

    private var unitsAndCurrencySection: some View {
        Section {
            Picker(
                L10n.string("settings.units.currency_label", language: activeLanguage),
                selection: currencyOverrideBinding
            ) {
                Text(
                    L10n.format(
                        "settings.units.auto_format",
                        language: activeLanguage,
                        detectedCurrencyCode
                    )
                )
                .tag(String?.none)

                ForEach(currencyOptions, id: \.self) { code in
                    Text(code).tag(Optional(code))
                }
            }

            Picker(
                L10n.string("settings.units.pressure_label", language: activeLanguage),
                selection: pressureOverrideBinding
            ) {
                Text(
                    L10n.format(
                        "settings.units.auto_format",
                        language: activeLanguage,
                        L10n.string(detectedPressureUnit.localizationKey, language: activeLanguage)
                    )
                )
                .tag(TrackEngine.PressureUnitPreference?.none)

                ForEach(TrackEngine.PressureUnitPreference.allCases, id: \.self) { unit in
                    Text(L10n.string(unit.localizationKey, language: activeLanguage))
                        .tag(Optional(unit))
                }
            }

            Picker(
                L10n.string("settings.units.temperature_label", language: activeLanguage),
                selection: temperatureOverrideBinding
            ) {
                Text(
                    L10n.format(
                        "settings.units.auto_format",
                        language: activeLanguage,
                        L10n.string(detectedTemperatureUnit.localizationKey, language: activeLanguage)
                    )
                )
                .tag(TemperatureUnitPreference?.none)

                ForEach(TemperatureUnitPreference.allCases, id: \.self) { unit in
                    Text(L10n.string(unit.localizationKey, language: activeLanguage))
                        .tag(Optional(unit))
                }
            }

            LabeledContent(L10n.string("settings.units.preview_label", language: activeLanguage)) {
                Text(liveUnitsPreviewText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        } header: {
            Text(L10n.string("settings.units.section_title", language: activeLanguage))
        } footer: {
            Text(L10n.string("settings.units.section_footer", language: activeLanguage))
        }
    }

    private var liveUnitsPreviewText: String {
        let currencyPreview = resolvedPreferences.formatCurrency(1250.50, locale: locale)
        let pressurePreview = resolvedPreferences.formatPressure(fromBar: 2.3, locale: locale)
        let temperaturePreview = resolvedPreferences.formatTemperature(fromCelsius: 24.0, locale: locale)
        return "\(currencyPreview) · \(pressurePreview) · \(temperaturePreview)"
    }

    // MARK: - Section 2: Language

    private var languageSection: some View {
        Section {
            LabeledContent(L10n.string("settings.language.current_label", language: activeLanguage)) {
                Text(
                    L10n.string(
                        activeLanguage == .it
                            ? "settings.language.italian"
                            : "settings.language.english",
                        language: activeLanguage
                    )
                )
                .foregroundStyle(.secondary)
            }

            Button {
                openAppSettings()
            } label: {
                Label(
                    L10n.string("settings.language.open_ios_settings", language: activeLanguage),
                    systemImage: "globe"
                )
            }
        } header: {
            Text(L10n.string("settings.language.section_title", language: activeLanguage))
        } footer: {
            Text(L10n.string("settings.language.section_footer", language: activeLanguage))
        }
    }

    // MARK: - Section 3: Notifications & Odometer Reminder

    private var notificationsSection: some View {
        Section {
            LabeledContent(L10n.string("settings.notifications.permission_label", language: activeLanguage)) {
                OverstintPillBadge(
                    titleKey: notificationPermissionTitleKey,
                    systemImage: notificationPermissionSymbol,
                    tint: notificationPermissionTint
                )
            }

            if notificationAuthorizationState == .notDetermined {
                Button {
                    enqueueNotificationReschedule(requestAuthorizationIfNeeded: true)
                } label: {
                    HStack(spacing: OverstintSpacing.sm) {
                        Label(
                            L10n.string("settings.notifications.request_permission", language: activeLanguage),
                            systemImage: "bell.badge.fill"
                        )
                        if isReschedulingNotifications {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isReschedulingNotifications)
            } else if notificationAuthorizationState == .denied {
                Button {
                    openNotificationSettings()
                } label: {
                    Label(
                        L10n.string("settings.notifications.open_ios_settings", language: activeLanguage),
                        systemImage: "gear"
                    )
                }
            }

            Toggle(
                L10n.string("settings.notifications.enabled_toggle", language: activeLanguage),
                isOn: notificationsEnabledBinding
            )

            if resolvedPreferences.notificationsEnabled {
                Picker(
                    L10n.string("settings.notifications.preferred_hour", language: activeLanguage),
                    selection: notificationHourBinding
                ) {
                    ForEach(notificationHourOptions, id: \.self) { hour in
                        Text(formattedNotificationHour(hour)).tag(hour)
                    }
                }

                Toggle(
                    L10n.string("settings.notifications.odometer_reminder_toggle", language: activeLanguage),
                    isOn: odometerReminderEnabledBinding
                )

                if resolvedPreferences.odometerReminderEnabled {
                    Picker(
                        L10n.string("settings.notifications.odometer_cadence", language: activeLanguage),
                        selection: odometerReminderCadenceBinding
                    ) {
                        ForEach(odometerCadenceOptions, id: \.self) { days in
                            Text(
                                L10n.format(
                                    "settings.notifications.odometer_cadence_days",
                                    language: activeLanguage,
                                    Int64(days)
                                )
                            )
                            .tag(days)
                        }
                    }
                }

                LabeledContent(L10n.string("settings.notifications.pending_alerts_label", language: activeLanguage)) {
                    Text(
                        L10n.format(
                            "settings.notifications.pending_count_format",
                            language: activeLanguage,
                            Int64(pendingAlertCount),
                            Int64(NotificationScheduler.maxScheduledNotifications)
                        )
                    )
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.string("settings.notifications.section_title", language: activeLanguage))
        } footer: {
            Text(L10n.string("settings.notifications.section_footer", language: activeLanguage))
        }
    }

    private var notificationPermissionTitleKey: String {
        switch notificationAuthorizationState {
        case .authorized, .provisional, .ephemeral:
            "settings.notifications.status.authorized"
        case .notDetermined:
            "settings.notifications.status.not_determined"
        case .denied:
            "settings.notifications.status.denied"
        }
    }

    private var notificationPermissionSymbol: String {
        switch notificationAuthorizationState {
        case .authorized, .provisional, .ephemeral:
            "bell.fill"
        case .notDetermined:
            "bell.badge"
        case .denied:
            "bell.slash.fill"
        }
    }

    private var notificationPermissionTint: Color {
        switch notificationAuthorizationState {
        case .authorized, .provisional, .ephemeral:
            .green
        case .notDetermined:
            .blue
        case .denied:
            .orange
        }
    }

    private func formattedNotificationHour(_ hour: Int) -> String {
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        components.hour = hour
        components.minute = 0
        if let date = calendar.date(from: components) {
            return date.formatted(.dateTime.hour().minute().locale(locale))
        }
        return String(format: "%02d:00", hour)
    }

    // MARK: - Section 4: On-Device Intelligence & Vision

    private var intelligenceAndVisionSection: some View {
        Section {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                LabeledContent(L10n.string("settings.ai.apple_intelligence_title", language: activeLanguage)) {
                    OverstintPillBadge(
                        titleKey: aiAvailability.localizationKey,
                        systemImage: aiAvailability.isAvailable ? "sparkles" : "sparkles.slash",
                        tint: aiAvailability.isAvailable ? .green : .orange
                    )
                }

                Text(L10n.string(aiAvailabilityDetailKey, language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, OverstintSpacing.xs)

            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                LabeledContent(L10n.string("settings.ai.vision_title", language: activeLanguage)) {
                    OverstintPillBadge(
                        titleKey: "settings.ai.vision_status_ready",
                        systemImage: "eye.fill",
                        tint: .blue
                    )
                }

                Text(L10n.string("settings.ai.vision_detail", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, OverstintSpacing.xs)
        } header: {
            Text(L10n.string("settings.ai.section_title", language: activeLanguage))
        }
    }

    private var aiAvailabilityDetailKey: String {
        switch aiAvailability {
        case .available:
            "settings.ai.available_detail"
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                "settings.ai.reason_detail.device_not_eligible"
            case .appleIntelligenceNotEnabled:
                "settings.ai.reason_detail.not_enabled"
            case .modelNotReady:
                "settings.ai.reason_detail.model_not_ready"
            case .frameworkUnavailable:
                "settings.ai.reason_detail.framework_unavailable"
            case .unknown:
                "settings.ai.reason_detail.unknown"
            }
        }
    }

    // MARK: - Actions & Notification Sync

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            return
        }
        openURL(url)
    }

    private func openNotificationSettings() {
        let target = URL(string: UIApplication.openNotificationSettingsURLString)
            ?? URL(string: UIApplication.openSettingsURLString)
        guard let target else { return }
        openURL(target)
    }

    private func enqueueNotificationReschedule(requestAuthorizationIfNeeded: Bool) {
        let previousTask = notificationRescheduleTask
        previousTask?.cancel()

        let rescheduleID = UUID()
        activeRescheduleID = rescheduleID
        isReschedulingNotifications = true

        notificationRescheduleTask = Task {
            if let previousTask {
                await previousTask.value
            }
            defer {
                if activeRescheduleID == rescheduleID {
                    isReschedulingNotifications = false
                }
            }
            guard !Task.isCancelled, activeRescheduleID == rescheduleID else {
                return
            }
            _ = await NotificationScheduler.rescheduleAll(
                in: modelContext,
                preferences: resolvedPreferences,
                language: activeLanguage,
                client: notificationClient,
                requestAuthorizationIfNeeded: requestAuthorizationIfNeeded,
                calendar: calendar
            )
            guard !Task.isCancelled, activeRescheduleID == rescheduleID else {
                return
            }
            await refreshNotificationStatus()
        }
    }

    private func refreshNotificationStatus() async {
        let status = await notificationClient.authorizationStatus()
        let identifiers = await notificationClient.pendingRequestIdentifiers()
        let count = identifiers.filter { $0.hasPrefix(NotificationScheduler.identifierPrefix) }.count
        notificationAuthorizationState = status
        pendingAlertCount = count
    }
}
