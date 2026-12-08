import Foundation
import Testing
@testable import Overstint

@Suite("Localization")
struct LocalizationTests {
    @Test("Compiled en.lproj and it.lproj bundles exist inside Overstint.app")
    func compiledLanguageBundlesExist() throws {
        let enPath = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let itPath = try #require(Bundle.main.path(forResource: "it", ofType: "lproj"))

        var isEnDir: ObjCBool = false
        var isItDir: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: enPath, isDirectory: &isEnDir) && isEnDir.boolValue)
        #expect(FileManager.default.fileExists(atPath: itPath, isDirectory: &isItDir) && isItDir.boolValue)
    }

    @Test("Compiled Localizable.strings have 100% en/it key parity and valid non-empty translations")
    func compiledLocalizableStringsParityAndContent() throws {
        let enPath = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let itPath = try #require(Bundle.main.path(forResource: "it", ofType: "lproj"))

        let enStringsPath = URL(fileURLWithPath: enPath).appendingPathComponent("Localizable.strings").path
        let itStringsPath = URL(fileURLWithPath: itPath).appendingPathComponent("Localizable.strings").path

        let enDict = try #require(NSDictionary(contentsOfFile: enStringsPath) as? [String: String])
        let itDict = try #require(NSDictionary(contentsOfFile: itStringsPath) as? [String: String])

        #expect(!enDict.isEmpty)
        #expect(!itDict.isEmpty)
        #expect(Set(enDict.keys) == Set(itDict.keys))

        for (key, value) in enDict {
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!(key.contains(".") && value == key))
        }

        for (key, value) in itDict {
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!(key.contains(".") && value == key))
        }
    }

    @Test("Compiled InfoPlist privacy keys are localized in it and en")
    func compiledInfoPlistPrivacyKeys() throws {
        let requiredKeys = [
            "CFBundleDisplayName",
            "NSCameraUsageDescription",
            "NSPhotoLibraryUsageDescription",
            "NSPhotoLibraryAddUsageDescription"
        ]

        let enPath = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let itPath = try #require(Bundle.main.path(forResource: "it", ofType: "lproj"))

        let itInfoPath = URL(fileURLWithPath: itPath).appendingPathComponent("InfoPlist.strings").path
        let itInfo = try #require(NSDictionary(contentsOfFile: itInfoPath) as? [String: String])

        for key in requiredKeys {
            let value = try #require(itInfo[key])
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(value != key)
        }

        let enInfoPath = URL(fileURLWithPath: enPath).appendingPathComponent("InfoPlist.strings").path
        if FileManager.default.fileExists(atPath: enInfoPath) {
            let enInfo = try #require(NSDictionary(contentsOfFile: enInfoPath) as? [String: String])
            #expect(Set(enInfo.keys) == Set(itInfo.keys))
            for key in requiredKeys {
                let value = try #require(enInfo[key])
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(value != key)
            }
            for privacyKey in requiredKeys where privacyKey != "CFBundleDisplayName" {
                #expect(enInfo[privacyKey] != itInfo[privacyKey])
            }
        } else {
            let infoDictionary = try #require(Bundle.main.infoDictionary)
            for key in requiredKeys {
                let value = try #require(infoDictionary[key] as? String)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(value != key)
            }
            for privacyKey in requiredKeys where privacyKey != "CFBundleDisplayName" {
                let enValue = infoDictionary[privacyKey] as? String
                #expect(enValue != itInfo[privacyKey])
            }
        }
    }

    @Test("L10n string and format resolve distinct en and it translations for representative keys")
    func l10nRuntimeStringAndFormatResolution() {
        let representativeKeys = [
            "tab.dashboard",
            "track.diff.fork_compression",
            "preset.checklist.track_ready.title"
        ]

        for key in representativeKeys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        #expect(L10n.string("tab.dashboard", language: .en, bundle: .main) == "Dashboard")
        #expect(L10n.string("tab.dashboard", language: .it, bundle: .main) == "Panoramica")
        #expect(L10n.string("track.diff.fork_compression", language: .en, bundle: .main) == "Fork Compression")
        #expect(L10n.string("track.diff.fork_compression", language: .it, bundle: .main) == "Compressione Forcella")
        #expect(L10n.string("preset.checklist.track_ready.title", language: .en, bundle: .main) == "Track Ready")
        #expect(L10n.string("preset.checklist.track_ready.title", language: .it, bundle: .main) == "Pronto Pista")

        let enRemainingDays = L10n.format("wear.trigger.time_remaining", language: .en, bundle: .main, Int64(14))
        let itRemainingDays = L10n.format("wear.trigger.time_remaining", language: .it, bundle: .main, Int64(14))
        #expect(enRemainingDays == "Due in 14 days")
        #expect(itRemainingDays == "Scade tra 14 giorni")
        #expect(enRemainingDays != itRemainingDays)

        let enUsageRemaining = L10n.format("wear.trigger.usage_remaining", language: .en, bundle: .main, "1,200", "km")
        let itUsageRemaining = L10n.format("wear.trigger.usage_remaining", language: .it, bundle: .main, "1.200", "km")
        #expect(enUsageRemaining == "1,200 km left")
        #expect(itUsageRemaining == "1.200 km rimanenti")
        #expect(enUsageRemaining != itUsageRemaining)

        #expect(L10n.activeAppLanguage(locale: Locale(identifier: "it_IT")) == .it)
        #expect(L10n.activeAppLanguage(locale: Locale(identifier: "en_US")) == .en)
    }

    @Test("Phase 3 dashboard, odometer, service log, and warranty claim keys resolve distinct en and it translations")
    func phase3RuntimeStringAndFormatResolution() {
        let representativeKeys = [
            "enum.warranty_claim_type.official_recall",
            "dashboard.action.update_odometer",
            "dashboard.section.overdue",
            "odometer.nav_title",
            "service.filter.all",
            "service.add.nav_title",
            "service.detail.section.cost_breakdown",
            "vehicle.logbook.add_service"
        ]

        for key in representativeKeys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        #expect(L10n.string("enum.warranty_claim_type.official_recall", language: .en, bundle: .main) == "Official Recall")
        #expect(L10n.string("enum.warranty_claim_type.official_recall", language: .it, bundle: .main) == "Richiamo Ufficiale")
        #expect(L10n.string("dashboard.action.update_odometer", language: .en, bundle: .main) == "Update Odometer")
        #expect(L10n.string("dashboard.action.update_odometer", language: .it, bundle: .main) == "Aggiorna Contachilometri")
        #expect(L10n.string("service.filter.all", language: .en, bundle: .main) == "All")
        #expect(L10n.string("service.filter.all", language: .it, bundle: .main) == "Tutti")

        for claimType in WarrantyClaimType.allCases {
            let enValue = L10n.string(claimType.localizationKey, language: .en, bundle: .main)
            let itValue = L10n.string(claimType.localizationKey, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != claimType.localizationKey)
            #expect(itValue != claimType.localizationKey)
            #expect(enValue != itValue)
        }

        for filter in ServiceLogFilter.allCases {
            let enValue = L10n.string(filter.localizationKey, language: .en, bundle: .main)
            let itValue = L10n.string(filter.localizationKey, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != filter.localizationKey)
            #expect(itValue != filter.localizationKey)
            #expect(enValue != itValue)
        }

        let enOverdueDays = L10n.format("dashboard.deadline.overdue_days", language: .en, bundle: .main, Int64(5))
        let itOverdueDays = L10n.format("dashboard.deadline.overdue_days", language: .it, bundle: .main, Int64(5))
        #expect(enOverdueDays == "Overdue by 5 days")
        #expect(itOverdueDays == "Scaduto da 5 giorni")
        #expect(enOverdueDays != itOverdueDays)

        let enOdometerDelta = L10n.format("odometer.delta.increase_format", language: .en, bundle: .main, "120 km")
        let itOdometerDelta = L10n.format("odometer.delta.increase_format", language: .it, bundle: .main, "120 km")
        #expect(enOdometerDelta == "+120 km from current")
        #expect(itOdometerDelta == "+120 km rispetto all'attuale")
        #expect(enOdometerDelta != itOdometerDelta)

        let enDowntime = L10n.format("service.downtime_days_format", language: .en, bundle: .main, Int64(3))
        let itDowntime = L10n.format("service.downtime_days_format", language: .it, bundle: .main, Int64(3))
        #expect(enDowntime == "3 days")
        #expect(itDowntime == "3 giorni")
        #expect(enDowntime != itDowntime)

        let enSelectedCount = L10n.format("service.add.components.selected_count", language: .en, bundle: .main, Int64(4))
        let itSelectedCount = L10n.format("service.add.components.selected_count", language: .it, bundle: .main, Int64(4))
        #expect(enSelectedCount == "4 selected")
        #expect(itSelectedCount == "4 selezionati")
        #expect(enSelectedCount != itSelectedCount)
    }

    @Test("Phase 4 AI availability, errors, Setup Advisor, Invoice Scanner, and Quick Entry keys resolve distinct en and it translations")
    func phase4AIRuntimeStringAndFormatResolution() {
        let unavailabilityReasons = AIUnavailabilityReason.allCases
        for reason in unavailabilityReasons {
            let key = reason.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let aiErrors: [AIServiceError] = [
            .unavailable(.deviceNotEligible),
            .emptyInput,
            .contextWindowExceeded,
            .guardrailViolation,
            .refused,
            .unsupportedLocale,
            .decodingFailed,
            .generationFailed("sample"),
            .timedOut
        ]
        let ocrErrors: [InvoiceOCRError] = [
            .invalidImageData,
            .invalidPDFData,
            .emptyDocument,
            .noTextDetected,
            .recognitionFailed("sample")
        ]
        let setupAdvisorKeys = [
            "wizard.maintenance.ai.title",
            "wizard.maintenance.ai.suggest_button",
            "wizard.maintenance.ai.unavailable_hint",
            "wizard.maintenance.ai.applied_badge",
            "wizard.maintenance.ai.key_checks_title"
        ]
        let invoiceScannerKeys = [
            "service.ai.invoice.section.source",
            "service.ai.invoice.pick_photo",
            "service.ai.invoice.import_file",
            "service.ai.invoice.attach_scan",
            "service.ai.invoice.attach_limit_hint",
            "service.ai.invoice.processing",
            "service.ai.invoice.ocr_fallback_banner",
            "service.ai.invoice.section.preview",
            "service.ai.invoice.raw_ocr_disclosure",
            "service.ai.invoice.apply",
            "service.ai.invoice.matched_components",
            "service.ai.invoice.error.empty_file",
            "service.ai.invoice.error.file_too_large",
            "service.ai.invoice.error.photo_load_failed",
            "service.ai.invoice.error.file_read_failed"
        ]
        let quickEntryKeys = [
            "service.ai.quick_entry.section.input",
            "service.ai.quick_entry.placeholder",
            "service.ai.quick_entry.input_footer",
            "service.ai.quick_entry.examples_title",
            "service.ai.quick_entry.example_ordinary",
            "service.ai.quick_entry.example_repair",
            "service.ai.quick_entry.example_warranty",
            "service.ai.quick_entry.analyze_button",
            "service.ai.quick_entry.analyzing",
            "service.ai.quick_entry.unavailable_hint",
            "service.ai.quick_entry.use_as_notes",
            "service.ai.quick_entry.section.preview",
            "service.ai.quick_entry.apply_button"
        ]
        let addServiceAIKeys = [
            "service.add.ai.scan_invoice",
            "service.add.ai.fill_from_text"
        ]

        var allPhase4Keys: [String] = [
            AIAvailabilityStatus.available.localizationKey,
            "ai.error.generic"
        ]
        for aiError in aiErrors {
            allPhase4Keys.append(aiError.localizationKey)
        }
        for ocrError in ocrErrors {
            allPhase4Keys.append(ocrError.localizationKey)
        }
        allPhase4Keys.append(contentsOf: setupAdvisorKeys)
        allPhase4Keys.append(contentsOf: invoiceScannerKeys)
        allPhase4Keys.append(contentsOf: quickEntryKeys)
        allPhase4Keys.append(contentsOf: addServiceAIKeys)

        for key in allPhase4Keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let enAvailable = L10n.string("ai.available", language: .en, bundle: .main)
        let itAvailable = L10n.string("ai.available", language: .it, bundle: .main)
        #expect(enAvailable == "Apple Intelligence Ready")
        #expect(itAvailable == "Apple Intelligence Pronta")

        let enAdvisorTitle = L10n.string("wizard.maintenance.ai.title", language: .en, bundle: .main)
        let itAdvisorTitle = L10n.string("wizard.maintenance.ai.title", language: .it, bundle: .main)
        #expect(enAdvisorTitle == "On-Device Setup Advisor")
        #expect(itAdvisorTitle == "Consulente Configurazione Locale")

        let enInvoiceApply = L10n.string("service.ai.invoice.apply", language: .en, bundle: .main)
        let itInvoiceApply = L10n.string("service.ai.invoice.apply", language: .it, bundle: .main)
        #expect(enInvoiceApply == "Apply")
        #expect(itInvoiceApply == "Applica")

        let enUseNotes = L10n.string("service.ai.quick_entry.use_as_notes", language: .en, bundle: .main)
        let itUseNotes = L10n.string("service.ai.quick_entry.use_as_notes", language: .it, bundle: .main)
        #expect(enUseNotes == "Use Text as Notes")
        #expect(itUseNotes == "Usa Testo come Note")

        let enMonths = L10n.format("wizard.maintenance.months_format", language: .en, bundle: .main, Int64(12))
        let itMonths = L10n.format("wizard.maintenance.months_format", language: .it, bundle: .main, Int64(12))
        #expect(enMonths == "12 mo")
        #expect(itMonths == "12 mesi")
        #expect(enMonths != itMonths)

        let enIncluded = L10n.format("wizard.maintenance.included_count", language: .en, bundle: .main, Int64(5), Int64(8))
        let itIncluded = L10n.format("wizard.maintenance.included_count", language: .it, bundle: .main, Int64(5), Int64(8))
        #expect(enIncluded == "5 of 8 active")
        #expect(itIncluded == "5 di 8 attivi")
        #expect(enIncluded != itIncluded)
    }

    @Test("Phase 5 notifications, analytics, PDF Resale Dossier, backup, and settings keys resolve distinct en and it translations")
    func phase5RuntimeStringAndFormatResolution() {
        for period in AnalyticsPeriod.allCases {
            let key = period.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        for category in AnalyticsSpendCategory.allCases {
            let key = category.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let notificationKeys = [
            "notification.odometer.reminder.title"
        ]
        let analyticsKeys = [
            "analytics.empty.title",
            "analytics.empty.subtitle",
            "analytics.period.picker_label",
            "analytics.track_season.toggle_title",
            "analytics.track_season.toggle_subtitle",
            "analytics.kpi.total_spend",
            "analytics.kpi.cost_per_unit",
            "analytics.kpi.cost_per_unit_no_delta",
            "analytics.kpi.cost_per_unit_mixed_units",
            "analytics.kpi.estimated_savings",
            "analytics.kpi.savings_empty_hint",
            "analytics.kpi.activity_events",
            "analytics.chart.category_breakdown.title",
            "analytics.chart.monthly_spend.title",
            "analytics.chart.amount_axis",
            "analytics.chart.month_axis",
            "analytics.chart.category_axis",
            "analytics.chart.empty_title",
            "analytics.chart.empty_subtitle",
            "analytics.insights.title",
            "analytics.insights.badge.ai",
            "analytics.insights.badge.offline",
            "analytics.insights.loading",
            "analytics.insights.refresh",
            "analytics.insight.no_spend",
            "analytics.insight.no_overdue",
            "analytics.insight.log_odometer_tip"
        ]
        let pdfKeys = [
            "pdf.dossier.title",
            "pdf.dossier.specs_title",
            "pdf.dossier.kpi.on_time",
            "pdf.dossier.kpi.no_active_components",
            "pdf.dossier.kpi.service_records",
            "pdf.dossier.kpi.warranty_claims",
            "pdf.dossier.kpi.total_spend",
            "pdf.dossier.odometer_title",
            "pdf.dossier.no_odometer",
            "pdf.dossier.warranty_title",
            "pdf.dossier.no_warranty",
            "pdf.odometer.col.reading",
            "pdf.odometer.col.source",
            "pdf.odometer.source.manual",
            "pdf.odometer.source.service_log",
            "pdf.odometer.source.track_day",
            "pdf.logbook.title",
            "pdf.logbook.continued",
            "pdf.logbook.empty",
            "pdf.logbook.col.date",
            "pdf.logbook.col.counter",
            "pdf.logbook.col.category",
            "pdf.logbook.col.details",
            "pdf.logbook.col.performer",
            "pdf.logbook.col.cost"
        ]
        let settingsKeys = [
            "settings.units.section_title",
            "settings.units.currency_label",
            "settings.units.pressure_label",
            "settings.units.temperature_label",
            "settings.units.preview_label",
            "settings.units.section_footer",
            "settings.language.section_title",
            "settings.language.current_label",
            "settings.language.english",
            "settings.language.italian",
            "settings.language.open_ios_settings",
            "settings.language.section_footer",
            "settings.notifications.section_title",
            "settings.notifications.permission_label",
            "settings.notifications.status.authorized",
            "settings.notifications.status.not_determined",
            "settings.notifications.status.denied",
            "settings.notifications.request_permission",
            "settings.notifications.open_ios_settings",
            "settings.notifications.enabled_toggle",
            "settings.notifications.preferred_hour",
            "settings.notifications.odometer_reminder_toggle",
            "settings.notifications.odometer_cadence",
            "settings.notifications.pending_alerts_label",
            "settings.notifications.section_footer",
            "settings.ai.section_title",
            "settings.ai.available_detail",
            "settings.ai.reason_detail.device_not_eligible",
            "settings.ai.reason_detail.not_enabled",
            "settings.ai.reason_detail.model_not_ready",
            "settings.ai.reason_detail.framework_unavailable",
            "settings.ai.reason_detail.unknown",
            "settings.ai.vision_title",
            "settings.ai.vision_status_ready",
            "settings.ai.vision_detail"
        ]
        let backupKeys = [
            "settings.backup.section_title",
            "settings.backup.export_button",
            "settings.backup.exporting_status",
            "settings.backup.restore_button",
            "settings.backup.validating_status",
            "settings.backup.restoring_status",
            "settings.backup.section_footer",
            "settings.backup.export_sheet.title",
            "settings.backup.export_sheet.summary_section",
            "settings.backup.export_sheet.share_button",
            "settings.backup.export_sheet.share_footer",
            "settings.backup.field.exported_at",
            "settings.backup.field.schema_version",
            "settings.backup.field.vehicles",
            "settings.backup.field.components",
            "settings.backup.field.service_logs",
            "settings.backup.field.deadlines",
            "settings.backup.field.track_days",
            "settings.backup.field.media_files",
            "settings.backup.field.media_size",
            "settings.backup.restore_confirm.title",
            "settings.backup.restore_confirm.action",
            "settings.backup.error.title",
            "settings.backup.error.missing_database",
            "settings.backup.error.corrupt_database",
            "settings.backup.error.unsafe_path",
            "settings.backup.error.invalid_archive"
        ]
        let vehicleLogbookPDFKeys = [
            "vehicle.logbook.export_pdf",
            "vehicle.logbook.export_pdf_compact",
            "vehicle.logbook.exporting_pdf",
            "vehicle.logbook.exporting_pdf_compact",
            "vehicle.logbook.pdf_preview.title",
            "vehicle.logbook.share_pdf",
            "vehicle.logbook.export_error_title",
            "vehicle.logbook.export_error_message"
        ]

        var allPhase5Keys: [String] = []
        allPhase5Keys.append(contentsOf: notificationKeys)
        allPhase5Keys.append(contentsOf: analyticsKeys)
        allPhase5Keys.append(contentsOf: pdfKeys)
        allPhase5Keys.append(contentsOf: settingsKeys)
        allPhase5Keys.append(contentsOf: backupKeys)
        allPhase5Keys.append(contentsOf: vehicleLogbookPDFKeys)

        for key in allPhase5Keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let enAppleIntelligence = L10n.string("settings.ai.apple_intelligence_title", language: .en, bundle: .main)
        let itAppleIntelligence = L10n.string("settings.ai.apple_intelligence_title", language: .it, bundle: .main)
        #expect(enAppleIntelligence == "Apple Intelligence")
        #expect(itAppleIntelligence == "Apple Intelligence")

        #expect(L10n.string("pdf.dossier.title", language: .en, bundle: .main) == "Resale Dossier")
        #expect(L10n.string("pdf.dossier.title", language: .it, bundle: .main) == "Dossier di Rivendita")
        #expect(L10n.string("notification.odometer.reminder.title", language: .en, bundle: .main) == "Update Odometer")
        #expect(L10n.string("notification.odometer.reminder.title", language: .it, bundle: .main) == "Aggiorna Contachilometri")
        #expect(L10n.string("tab.analytics", language: .en, bundle: .main) == "Analytics")
        #expect(L10n.string("tab.analytics", language: .it, bundle: .main) == "Analisi")
        #expect(L10n.string("tab.settings", language: .en, bundle: .main) == "Settings")
        #expect(L10n.string("tab.settings", language: .it, bundle: .main) == "Impostazioni")

        let formattedPairs: [(en: String, it: String)] = [
            (
                L10n.format("notification.deadline.due.title", language: .en, bundle: .main, "GR Yaris"),
                L10n.format("notification.deadline.due.title", language: .it, bundle: .main, "GR Yaris")
            ),
            (
                L10n.format("notification.deadline.due.body", language: .en, bundle: .main, "Insurance"),
                L10n.format("notification.deadline.due.body", language: .it, bundle: .main, "Insurance")
            ),
            (
                L10n.format("notification.deadline.upcoming.title", language: .en, bundle: .main, "GR Yaris"),
                L10n.format("notification.deadline.upcoming.title", language: .it, bundle: .main, "GR Yaris")
            ),
            (
                L10n.format("notification.deadline.upcoming.body", language: .en, bundle: .main, "Insurance", Int64(7)),
                L10n.format("notification.deadline.upcoming.body", language: .it, bundle: .main, "Insurance", Int64(7))
            ),
            (
                L10n.format("notification.component.warning.title", language: .en, bundle: .main, "GR Yaris"),
                L10n.format("notification.component.warning.title", language: .it, bundle: .main, "GR Yaris")
            ),
            (
                L10n.format("notification.component.warning.body", language: .en, bundle: .main, "Engine Oil", Int64(85)),
                L10n.format("notification.component.warning.body", language: .it, bundle: .main, "Engine Oil", Int64(85))
            ),
            (
                L10n.format("notification.component.due.title", language: .en, bundle: .main, "GR Yaris"),
                L10n.format("notification.component.due.title", language: .it, bundle: .main, "GR Yaris")
            ),
            (
                L10n.format("notification.component.due.body", language: .en, bundle: .main, "Engine Oil"),
                L10n.format("notification.component.due.body", language: .it, bundle: .main, "Engine Oil")
            ),
            (
                L10n.format("notification.odometer.reminder.body", language: .en, bundle: .main, Int64(30)),
                L10n.format("notification.odometer.reminder.body", language: .it, bundle: .main, Int64(30))
            ),
            (
                L10n.format("analytics.kpi.cost_per_unit_delta", language: .en, bundle: .main, "1,200 km"),
                L10n.format("analytics.kpi.cost_per_unit_delta", language: .it, bundle: .main, "1.200 km")
            ),
            (
                L10n.format("analytics.kpi.savings_breakdown", language: .en, bundle: .main, "€80", "€250"),
                L10n.format("analytics.kpi.savings_breakdown", language: .it, bundle: .main, "€80", "€250")
            ),
            (
                L10n.format("analytics.kpi.activity_repairs_claims", language: .en, bundle: .main, Int64(2), Int64(1)),
                L10n.format("analytics.kpi.activity_repairs_claims", language: .it, bundle: .main, Int64(2), Int64(1))
            ),
            (
                L10n.format("analytics.kpi.activity_track_days", language: .en, bundle: .main, Int64(4)),
                L10n.format("analytics.kpi.activity_track_days", language: .it, bundle: .main, Int64(4))
            ),
            (
                L10n.format("analytics.chart.entries_count", language: .en, bundle: .main, Int64(5)),
                L10n.format("analytics.chart.entries_count", language: .it, bundle: .main, Int64(5))
            ),
            (
                L10n.format("analytics.insights.footer_ai", language: .en, bundle: .main, "10 Jun 2026"),
                L10n.format("analytics.insights.footer_ai", language: .it, bundle: .main, "10 giu 2026")
            ),
            (
                L10n.format("analytics.insights.footer_offline", language: .en, bundle: .main, "10 Jun 2026"),
                L10n.format("analytics.insights.footer_offline", language: .it, bundle: .main, "10 giu 2026")
            ),
            (
                L10n.format("analytics.insight.dominant_category", language: .en, bundle: .main, "Ordinary Maintenance", "65%", "€520"),
                L10n.format("analytics.insight.dominant_category", language: .it, bundle: .main, "Manutenzione Ordinaria", "65%", "€520")
            ),
            (
                L10n.format("analytics.insight.overdue_single", language: .en, bundle: .main, "Front Brake Pads"),
                L10n.format("analytics.insight.overdue_single", language: .it, bundle: .main, "Pastiglie Anteriori")
            ),
            (
                L10n.format("analytics.insight.overdue_multiple", language: .en, bundle: .main, Int64(2), "Engine Oil, Brake Fluid"),
                L10n.format("analytics.insight.overdue_multiple", language: .it, bundle: .main, Int64(2), "Olio Motore, Liquido Freni")
            ),
            (
                L10n.format("analytics.insight.unexpected_repairs", language: .en, bundle: .main, "€340", "28%"),
                L10n.format("analytics.insight.unexpected_repairs", language: .it, bundle: .main, "€340", "28%")
            ),
            (
                L10n.format("analytics.insight.cost_per_unit", language: .en, bundle: .main, "€0.18", "km"),
                L10n.format("analytics.insight.cost_per_unit", language: .it, bundle: .main, "€0,18", "km")
            ),
            (
                L10n.format("analytics.insight.estimated_savings", language: .en, bundle: .main, "€320"),
                L10n.format("analytics.insight.estimated_savings", language: .it, bundle: .main, "€320")
            ),
            (
                L10n.format("analytics.insight.track_share", language: .en, bundle: .main, "€300", "35%"),
                L10n.format("analytics.insight.track_share", language: .it, bundle: .main, "€300", "35%")
            ),
            (
                L10n.format("pdf.dossier.generated_on", language: .en, bundle: .main, "10 Jun 2026"),
                L10n.format("pdf.dossier.generated_on", language: .it, bundle: .main, "10 giu 2026")
            ),
            (
                L10n.format("pdf.dossier.kpi.on_time_detail", language: .en, bundle: .main, Int64(3), Int64(4)),
                L10n.format("pdf.dossier.kpi.on_time_detail", language: .it, bundle: .main, Int64(3), Int64(4))
            ),
            (
                L10n.format("pdf.dossier.odometer_overflow", language: .en, bundle: .main, Int64(12), Int64(18)),
                L10n.format("pdf.dossier.odometer_overflow", language: .it, bundle: .main, Int64(12), Int64(18))
            ),
            (
                L10n.format("pdf.dossier.warranty_covered_total", language: .en, bundle: .main, "€1,150"),
                L10n.format("pdf.dossier.warranty_covered_total", language: .it, bundle: .main, "€1.150")
            ),
            (
                L10n.format("pdf.dossier.warranty_overflow", language: .en, bundle: .main, Int64(4), Int64(6)),
                L10n.format("pdf.dossier.warranty_overflow", language: .it, bundle: .main, Int64(4), Int64(6))
            ),
            (
                L10n.format("pdf.footer.page", language: .en, bundle: .main, Int64(2)),
                L10n.format("pdf.footer.page", language: .it, bundle: .main, Int64(2))
            ),
            (
                L10n.format("settings.units.auto_format", language: .en, bundle: .main, "EUR"),
                L10n.format("settings.units.auto_format", language: .it, bundle: .main, "EUR")
            ),
            (
                L10n.format("settings.notifications.odometer_cadence_days", language: .en, bundle: .main, Int64(30)),
                L10n.format("settings.notifications.odometer_cadence_days", language: .it, bundle: .main, Int64(30))
            ),
            (
                L10n.format(
                    "settings.notifications.pending_count_format",
                    language: .en,
                    bundle: .main,
                    Int64(12),
                    Int64(NotificationScheduler.maxScheduledNotifications)
                ),
                L10n.format(
                    "settings.notifications.pending_count_format",
                    language: .it,
                    bundle: .main,
                    Int64(12),
                    Int64(NotificationScheduler.maxScheduledNotifications)
                )
            ),
            (
                L10n.format("settings.backup.error.unsupported_schema", language: .en, bundle: .main, Int64(99)),
                L10n.format("settings.backup.error.unsupported_schema", language: .it, bundle: .main, Int64(99))
            ),
            (
                L10n.format("settings.backup.field.schema_version_format", language: .en, bundle: .main, Int64(1), "1.0.0"),
                L10n.format("settings.backup.field.schema_version_format", language: .it, bundle: .main, Int64(1), "1.0.0")
            ),
            (
                L10n.format("settings.backup.restore_success_format", language: .en, bundle: .main, Int64(2), Int64(14), Int64(6)),
                L10n.format("settings.backup.restore_success_format", language: .it, bundle: .main, Int64(2), Int64(14), Int64(6))
            ),
            (
                L10n.format(
                    "settings.backup.restore_confirm.message_format",
                    language: .en,
                    bundle: .main,
                    Int64(1),
                    "1.0.0",
                    "10 Jun 2026",
                    Int64(2),
                    Int64(12),
                    Int64(14),
                    Int64(5),
                    Int64(3),
                    Int64(6)
                ),
                L10n.format(
                    "settings.backup.restore_confirm.message_format",
                    language: .it,
                    bundle: .main,
                    Int64(1),
                    "1.0.0",
                    "10 giu 2026",
                    Int64(2),
                    Int64(12),
                    Int64(14),
                    Int64(5),
                    Int64(3),
                    Int64(6)
                )
            )
        ]

        for pair in formattedPairs {
            #expect(!pair.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!pair.it.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!pair.en.contains("%@") && !pair.en.contains("%lld"))
            #expect(!pair.it.contains("%@") && !pair.it.contains("%lld"))
            #expect(pair.en != pair.it)
        }

        let enWarningBody = L10n.format("notification.component.warning.body", language: .en, bundle: .main, "Engine Oil", Int64(85))
        let itWarningBody = L10n.format("notification.component.warning.body", language: .it, bundle: .main, "Engine Oil", Int64(85))
        #expect(enWarningBody == "Engine Oil reached 85% of its interval.")
        #expect(itWarningBody == "Engine Oil ha raggiunto il 85% dell'intervallo.")

        let enOnTime = L10n.format("pdf.dossier.kpi.on_time_detail", language: .en, bundle: .main, Int64(3), Int64(4))
        let itOnTime = L10n.format("pdf.dossier.kpi.on_time_detail", language: .it, bundle: .main, Int64(3), Int64(4))
        #expect(enOnTime == "3 of 4 on time")
        #expect(itOnTime == "3 su 4 in regola")

        let enPage = L10n.format("pdf.footer.page", language: .en, bundle: .main, Int64(2))
        let itPage = L10n.format("pdf.footer.page", language: .it, bundle: .main, Int64(2))
        #expect(enPage == "Page 2")
        #expect(itPage == "Pagina 2")

        let enPendingAlerts = L10n.format(
            "settings.notifications.pending_count_format",
            language: .en,
            bundle: .main,
            Int64(12),
            Int64(NotificationScheduler.maxScheduledNotifications)
        )
        let itPendingAlerts = L10n.format(
            "settings.notifications.pending_count_format",
            language: .it,
            bundle: .main,
            Int64(12),
            Int64(NotificationScheduler.maxScheduledNotifications)
        )
        #expect(enPendingAlerts == "12 of 60")
        #expect(itPendingAlerts == "12 su 60")

        let enBackupCount = L10n.format("settings.backup.count_format", language: .en, bundle: .main, Int64(4))
        let itBackupCount = L10n.format("settings.backup.count_format", language: .it, bundle: .main, Int64(4))
        #expect(enBackupCount == "4")
        #expect(itBackupCount == "4")
    }

    @Test("Phase 6 track, paddock, Pit Mode, setup diff, checklist, and AI briefing keys resolve distinct en and it translations")
    func phase6TrackRuntimeStringAndFormatResolution() {
        let weatherCases = TrackWeather.allCases
        for weather in weatherCases {
            let key = weather.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let checklistPhases = ChecklistPhase.allCases
        for phase in checklistPhases {
            let key = phase.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let tireWearSides = TireWearSide.allCases
        for side in tireWearSides {
            let key = side.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let pressureUnits = TrackEngine.PressureUnitPreference.allCases
        for unit in pressureUnits {
            let key = unit.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue == unit.rawValue)
            #expect(itValue == unit.rawValue)
        }

        let temperatureUnits = TemperatureUnitPreference.allCases
        for unit in temperatureUnits {
            let key = unit.localizationKey
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue == itValue)
        }
        #expect(L10n.string(TemperatureUnitPreference.celsius.localizationKey, language: .en, bundle: .main) == "°C")
        #expect(L10n.string(TemperatureUnitPreference.fahrenheit.localizationKey, language: .it, bundle: .main) == "°F")

        let trackHubKeys = [
            "track.hub.active_setup_label",
            "track.hub.stat.track_days",
            "track.hub.stat.sessions",
            "track.hub.stat.track_usage",
            "track.hub.stat.best_lap",
            "track.hub.tool.setups_diff",
            "track.hub.tool.pre_circuit_briefing",
            "track.hub.tool.briefing_hint",
            "track.hub.tires_section.title",
            "track.hub.days_section.title",
            "track.hub.new_day_button",
            "track.hub.days.empty_title",
            "track.hub.days.empty_subtitle",
            "track.hub.days.empty_cta",
            "track.hub.wear_pending_badge",
            "track.hub.day.usage_label",
            "track.hub.day.best_lap_label",
            "track.hub.day.cost_label",
            "track.hub.delete_day.confirm_title",
            "track.hub.delete_day.confirm_action",
            "track.hub.delete_day.action",
            "track.hub.error_title"
        ]
        let trackDayKeys = [
            "track.day.form.nav_title_new",
            "track.day.form.nav_title_edit",
            "track.day.form.section.circuit_date",
            "track.day.form.circuit_label",
            "track.day.form.circuit_placeholder",
            "track.day.form.recent_circuits",
            "track.day.form.date_label",
            "track.day.form.section.conditions",
            "track.day.form.weather_label",
            "track.day.form.ambient_temp_label",
            "track.day.form.track_temp_label",
            "track.day.form.temp_placeholder",
            "track.day.form.section.usage_setup",
            "track.day.form.usage_label",
            "track.day.form.usage_placeholder",
            "track.day.usage_locked_after_apply",
            "track.day.form.setup_picker_label",
            "track.day.form.apply_wear_toggle",
            "track.day.form.apply_wear_hint",
            "track.day.form.section.costs_notes",
            "track.day.form.registration_cost_label",
            "track.day.form.logistics_cost_label",
            "track.day.form.cost_placeholder",
            "track.day.form.notes_label",
            "track.day.form.notes_placeholder",
            "track.day.form.invalid_number_hint",
            "track.day.form.error_title",
            "track.day.form.error_save_message",
            "track.day.detail.metric.usage",
            "track.day.detail.metric.best_lap",
            "track.day.detail.metric.total_cost",
            "track.day.detail.metric.applied_setup",
            "track.day.detail.notes_label",
            "track.day.detail.error_title",
            "track.day.wear_card.title",
            "track.day.wear_applied_badge",
            "track.day.wear_applied_subtitle",
            "track.day.wear_card.explanation_road_only",
            "track.day.wear_card.explanation_zero_usage",
            "track.day.wear_card.apply_button",
            "track.day.briefing_button",
            "track.day.briefing_subtitle",
            "track.day.sessions.section_title",
            "track.day.sessions.empty_title",
            "track.day.sessions.empty_subtitle",
            "track.day.sessions.empty_cta",
            "track.day.session.heat_cycle_badge",
            "track.day.session.pressures_hot_label",
            "track.day.session.pressures_return_label",
            "track.day.session.feedback_label",
            "track.day.session.setup_deltas_label",
            "track.day.session.delete_title",
            "track.day.session.delete_action",
            "track.day.pit_mode_cta"
        ]
        let trackSessionPitKeys = [
            "track.pit.mode_toggle",
            "track.pit.mode_subtitle",
            "track.session.nav_title_new",
            "track.session.nav_title_edit",
            "track.session.ai_button",
            "track.session.section.header",
            "track.session.field.recorded_at",
            "track.session.number_decrement_accessibility",
            "track.session.number_increment_accessibility",
            "track.session.section.pressures",
            "track.session.fill_hot_targets",
            "track.session.pressure.hot_front",
            "track.session.pressure.hot_rear",
            "track.session.pressure.return_front",
            "track.session.pressure.return_rear",
            "track.session.pressure.invalid_hint",
            "track.session.section.best_lap",
            "track.session.best_lap_invalid",
            "track.session.best_lap_hint",
            "track.session.section.heat_cycles",
            "track.session.heat_cycle_toggle",
            "track.session.heat_cycle_no_components",
            "track.session.heat_cycle_skipped_hint",
            "track.session.section.notes",
            "track.session.field.rider_feedback",
            "track.session.field.rider_feedback_placeholder",
            "track.session.field.setup_deltas",
            "track.session.field.setup_deltas_placeholder",
            "track.session.section.photos",
            "track.session.photos.pick_library",
            "track.session.photos.take_camera",
            "track.session.photos.remove_accessibility",
            "track.session.photo_caption",
            "track.session.save_cta",
            "track.session.error.photo_title",
            "track.session.error.photo_message",
            "track.session.error.save_title",
            "track.session.error.save_message"
        ]
        let paddockAINoteKeys = [
            "track.ai_note.nav_title",
            "track.ai_note.unavailable_hint",
            "track.ai_note.section.input",
            "track.ai_note.placeholder",
            "track.ai_note.clear",
            "track.ai_note.input_footer",
            "track.ai_note.examples_title",
            "track.ai_note.example_pressures",
            "track.ai_note.example_setup",
            "track.ai_note.analyze_button",
            "track.ai_note.analyzing",
            "track.ai_note.use_as_feedback",
            "track.ai_note.section.preview",
            "track.ai_note.preview.hot_front",
            "track.ai_note.preview.hot_rear",
            "track.ai_note.preview.return_front",
            "track.ai_note.preview.return_rear",
            "track.ai_note.preview.best_lap",
            "track.ai_note.preview.rider_feedback",
            "track.ai_note.preview.setup_deltas",
            "track.ai_note.apply_button"
        ]
        let briefingKeys = [
            "track.briefing.nav_title",
            "track.briefing.refresh",
            "track.briefing.circuit_unselected",
            "track.briefing.circuit_input_label",
            "track.briefing.circuit_input_placeholder",
            "track.briefing.badge.ai",
            "track.briefing.badge.offline",
            "track.briefing.badge.preparing",
            "track.briefing.reminders_title",
            "track.briefing.loading_label",
            "track.briefing.on_device_note",
            "track.briefing.target.cold",
            "track.briefing.target.hot",
            "track.briefing.fallback.circuit_default",
            "track.briefing.fallback.bullet_baseline_reminder"
        ]
        let setupDiffKeys = [
            "track.setup.navigation_title",
            "track.setup.new_circuit_default_name",
            "track.setup.active_banner.title",
            "track.setup.baseline_badge",
            "track.setup.baseline_missing.title",
            "track.setup.baseline_missing.subtitle",
            "track.setup.create_road_baseline",
            "track.setup.baseline_section.title",
            "track.setup.circuit_setups.empty",
            "track.setup.circuit_setups_section.title",
            "track.setup.action.set_active",
            "track.setup.action.set_active_setup",
            "track.setup.active_setup_confirmed",
            "track.setup.action.duplicate",
            "track.setup.matches_baseline",
            "track.setup.editor.new_title",
            "track.setup.editor.edit_title",
            "track.setup.editor.profile_type",
            "track.setup.editor.profile_circuit",
            "track.setup.editor.name_label",
            "track.setup.editor.name_placeholder",
            "track.setup.editor.circuit_label",
            "track.setup.editor.circuit_placeholder",
            "track.setup.editor.baseline_readonly_note",
            "track.setup.editor.identity_section",
            "track.setup.diff_card.title",
            "track.setup.section.suspension",
            "track.setup.section.gearing",
            "track.setup.front_sprocket",
            "track.setup.rear_sprocket",
            "track.setup.teeth_unit",
            "track.setup.section.electronics",
            "track.setup.electronics_placeholder",
            "track.setup.section.notes",
            "track.setup.notes_placeholder",
            "track.setup.error_title",
            "track.diff.fork_compression",
            "track.diff.fork_rebound",
            "track.diff.fork_preload",
            "track.diff.fork_height",
            "track.diff.shock_compression",
            "track.diff.shock_rebound",
            "track.diff.shock_preload",
            "track.diff.cold_front_pressure",
            "track.diff.cold_rear_pressure",
            "track.diff.hot_front_pressure",
            "track.diff.hot_rear_pressure",
            "track.diff.sprockets",
            "track.diff.engine_map",
            "track.diff.traction_control",
            "track.diff.engine_brake",
            "track.diff.anti_wheelie"
        ]
        let checklistKeys = [
            "track.checklist.navigation_title",
            "track.checklist.pit_mode.toggle_on",
            "track.checklist.pit_mode.toggle_off",
            "track.checklist.pit_mode.banner_hint",
            "track.checklist.add_item",
            "track.checklist.restore_defaults",
            "track.checklist.phase_picker_label",
            "track.checklist.progress_title",
            "track.checklist.all_ready",
            "track.checklist.reset_all",
            "track.checklist.empty_title",
            "track.checklist.empty_subtitle",
            "track.checklist.error_title",
            "track.checklist.add_sheet.title",
            "track.checklist.add_sheet.title_label",
            "track.checklist.add_sheet.title_placeholder",
            "track.checklist.add_sheet.torque_label",
            "track.checklist.add_sheet.torque_placeholder",
            "track.checklist.add_sheet.item_section",
            "track.checklist.add_sheet.torque_hint"
        ]
        let analyticsTrackSeasonKeys = [
            "analytics.track_season.toggle_title",
            "analytics.track_season.toggle_subtitle",
            "analytics.track_season.recent_title"
        ]

        var allPhase6Keys: [String] = []
        allPhase6Keys.append(contentsOf: trackHubKeys)
        allPhase6Keys.append(contentsOf: trackDayKeys)
        allPhase6Keys.append(contentsOf: trackSessionPitKeys)
        allPhase6Keys.append(contentsOf: paddockAINoteKeys)
        allPhase6Keys.append(contentsOf: briefingKeys)
        allPhase6Keys.append(contentsOf: setupDiffKeys)
        allPhase6Keys.append(contentsOf: checklistKeys)
        allPhase6Keys.append(contentsOf: analyticsTrackSeasonKeys)

        for key in allPhase6Keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        let identicalTokens: [(key: String, expected: String)] = [
            ("track.session.best_lap_placeholder", "1:58.42"),
            ("track.setup.unset_placeholder", "—")
        ]
        for token in identicalTokens {
            let enValue = L10n.string(token.key, language: .en, bundle: .main)
            let itValue = L10n.string(token.key, language: .it, bundle: .main)
            #expect(enValue == token.expected)
            #expect(itValue == token.expected)
            #expect(enValue != token.key)
        }

        let enClicksLabel = L10n.string("track.diff.fork_compression", language: .en, bundle: .main)
        let itClicksLabel = L10n.string("track.diff.fork_compression", language: .it, bundle: .main)
        let enClicksUnit = L10n.string("unit.clicks", language: .en, bundle: .main)
        let itClicksUnit = L10n.string("unit.clicks", language: .it, bundle: .main)
        let enEngineMapLabel = L10n.string("track.diff.engine_map", language: .en, bundle: .main)
        let itEngineMapLabel = L10n.string("track.diff.engine_map", language: .it, bundle: .main)
        let enNone = L10n.string("common.none", language: .en, bundle: .main)
        let itNone = L10n.string("common.none", language: .it, bundle: .main)

        let formattedPairs: [(en: String, it: String)] = [
            (
                L10n.format("track.session.field.number_format", language: .en, bundle: .main, Int64(2)),
                L10n.format("track.session.field.number_format", language: .it, bundle: .main, Int64(2))
            ),
            (
                L10n.format("track.day.session.number_format", language: .en, bundle: .main, Int64(3)),
                L10n.format("track.day.session.number_format", language: .it, bundle: .main, Int64(3))
            ),
            (
                L10n.format("track.day.sessions.count_format", language: .en, bundle: .main, Int64(4)),
                L10n.format("track.day.sessions.count_format", language: .it, bundle: .main, Int64(4))
            ),
            (
                L10n.format("track.day.session.delete_message", language: .en, bundle: .main, Int64(2)),
                L10n.format("track.day.session.delete_message", language: .it, bundle: .main, Int64(2))
            ),
            (
                L10n.format("track.day.session.pressure_pair_format", language: .en, bundle: .main, "2.15 bar", "1.85 bar"),
                L10n.format("track.day.session.pressure_pair_format", language: .it, bundle: .main, "2,15 bar", "1,85 bar")
            ),
            (
                L10n.format("track.day.detail.metric.cost_breakdown_format", language: .en, bundle: .main, "€180", "€95"),
                L10n.format("track.day.detail.metric.cost_breakdown_format", language: .it, bundle: .main, "€180", "€95")
            ),
            (
                L10n.format("track.day.wear_card.explanation_format", language: .en, bundle: .main, "140 km", Int64(5)),
                L10n.format("track.day.wear_card.explanation_format", language: .it, bundle: .main, "140 km", Int64(5))
            ),
            (
                L10n.format("track.hub.tool.setups_count_format", language: .en, bundle: .main, Int64(2)),
                L10n.format("track.hub.tool.setups_count_format", language: .it, bundle: .main, Int64(2))
            ),
            (
                L10n.format("track.hub.delete_day.confirm_message_format", language: .en, bundle: .main, "Mugello", Int64(3)),
                L10n.format("track.hub.delete_day.confirm_message_format", language: .it, bundle: .main, "Mugello", Int64(3))
            ),
            (
                L10n.format("track.setup.diff_count_vs_baseline", language: .en, bundle: .main, Int64(4)),
                L10n.format("track.setup.diff_count_vs_baseline", language: .it, bundle: .main, Int64(4))
            ),
            (
                L10n.format("track.setup.diff_card.changes_badge", language: .en, bundle: .main, Int64(4)),
                L10n.format("track.setup.diff_card.changes_badge", language: .it, bundle: .main, Int64(4))
            ),
            (
                L10n.format("track.setup.duplicate_name_format", language: .en, bundle: .main, "Mugello Dry"),
                L10n.format("track.setup.duplicate_name_format", language: .it, bundle: .main, "Mugello Dry")
            ),
            (
                L10n.format("track.setup.section.pressures_format", language: .en, bundle: .main, "bar"),
                L10n.format("track.setup.section.pressures_format", language: .it, bundle: .main, "bar")
            ),
            (
                L10n.format("track.setup.gearing_ratio_format", language: .en, bundle: .main, "2.80"),
                L10n.format("track.setup.gearing_ratio_format", language: .it, bundle: .main, "2,80")
            ),
            (
                L10n.format("track.setup.decrease_accessibility", language: .en, bundle: .main, enClicksLabel),
                L10n.format("track.setup.decrease_accessibility", language: .it, bundle: .main, itClicksLabel)
            ),
            (
                L10n.format("track.setup.increase_accessibility", language: .en, bundle: .main, enClicksLabel),
                L10n.format("track.setup.increase_accessibility", language: .it, bundle: .main, itClicksLabel)
            ),
            (
                L10n.format("track.setup.clear_accessibility", language: .en, bundle: .main, enEngineMapLabel),
                L10n.format("track.setup.clear_accessibility", language: .it, bundle: .main, itEngineMapLabel)
            ),
            (
                L10n.format("track.diff.format.delta_unit", language: .en, bundle: .main, enClicksLabel, "+2", enClicksUnit),
                L10n.format("track.diff.format.delta_unit", language: .it, bundle: .main, itClicksLabel, "+2", itClicksUnit)
            ),
            (
                L10n.format("track.diff.format.value_transition", language: .en, bundle: .main, enEngineMapLabel, "Road", "Race"),
                L10n.format("track.diff.format.value_transition", language: .it, bundle: .main, itEngineMapLabel, "Road", "Race")
            ),
            (
                L10n.format("track.checklist.torque_accessibility_format", language: .en, bundle: .main, "45 Nm"),
                L10n.format("track.checklist.torque_accessibility_format", language: .it, bundle: .main, "45 Nm")
            ),
            (
                L10n.format("wear.trigger.heat_cycles", language: .en, bundle: .main, Int64(3), Int64(12)),
                L10n.format("wear.trigger.heat_cycles", language: .it, bundle: .main, Int64(3), Int64(12))
            ),
            (
                L10n.format("component.track.heat_cycles_count_format", language: .en, bundle: .main, Int64(5)),
                L10n.format("component.track.heat_cycles_count_format", language: .it, bundle: .main, Int64(5))
            ),
            (
                L10n.format("track.session.heat_cycle_count_format", language: .en, bundle: .main, Int64(2)),
                L10n.format("track.session.heat_cycle_count_format", language: .it, bundle: .main, Int64(2))
            ),
            (
                L10n.format("track.session.best_lap_parsed_format", language: .en, bundle: .main, "1:58.42"),
                L10n.format("track.session.best_lap_parsed_format", language: .it, bundle: .main, "1:58.42")
            ),
            (
                L10n.format("track.session.setup_target_cold_format", language: .en, bundle: .main, "2.10 bar", "1.80 bar"),
                L10n.format("track.session.setup_target_cold_format", language: .it, bundle: .main, "2,10 bar", "1,80 bar")
            ),
            (
                L10n.format("track.session.setup_target_hot_format", language: .en, bundle: .main, "2.30 bar", "1.95 bar"),
                L10n.format("track.session.setup_target_hot_format", language: .it, bundle: .main, "2,30 bar", "1,95 bar")
            ),
            (
                L10n.format("track.session.weather_ambient_format", language: .en, bundle: .main, "24 °C"),
                L10n.format("track.session.weather_ambient_format", language: .it, bundle: .main, "24 °C")
            ),
            (
                L10n.format("track.session.weather_track_format", language: .en, bundle: .main, "38 °C"),
                L10n.format("track.session.weather_track_format", language: .it, bundle: .main, "38 °C")
            ),
            (
                L10n.format("track.session.pressure.decrease_accessibility", language: .en, bundle: .main, "Hot Front"),
                L10n.format("track.session.pressure.decrease_accessibility", language: .it, bundle: .main, "Anteriore a Caldo")
            ),
            (
                L10n.format("track.session.pressure.increase_accessibility", language: .en, bundle: .main, "Hot Front"),
                L10n.format("track.session.pressure.increase_accessibility", language: .it, bundle: .main, "Anteriore a Caldo")
            ),
            (
                L10n.format("track.briefing.header.ambient_format", language: .en, bundle: .main, "22 °C"),
                L10n.format("track.briefing.header.ambient_format", language: .it, bundle: .main, "22 °C")
            ),
            (
                L10n.format("track.briefing.header.track_format", language: .en, bundle: .main, "36 °C"),
                L10n.format("track.briefing.header.track_format", language: .it, bundle: .main, "36 °C")
            ),
            (
                L10n.format("track.briefing.header.setup_none_format", language: .en, bundle: .main, enNone),
                L10n.format("track.briefing.header.setup_none_format", language: .it, bundle: .main, itNone)
            ),
            (
                L10n.format("track.briefing.pressure_pair", language: .en, bundle: .main, "2.15 bar", "1.85 bar"),
                L10n.format("track.briefing.pressure_pair", language: .it, bundle: .main, "2,15 bar", "1,85 bar")
            ),
            (
                L10n.format("track.briefing.pressure_front", language: .en, bundle: .main, "2.15 bar"),
                L10n.format("track.briefing.pressure_front", language: .it, bundle: .main, "2,15 bar")
            ),
            (
                L10n.format("track.briefing.pressure_rear", language: .en, bundle: .main, "1.85 bar"),
                L10n.format("track.briefing.pressure_rear", language: .it, bundle: .main, "1,85 bar")
            ),
            (
                L10n.format("track.briefing.fallback.summary_with_history_and_setup", language: .en, bundle: .main, "Mugello", Int64(6), "Mugello Dry"),
                L10n.format("track.briefing.fallback.summary_with_history_and_setup", language: .it, bundle: .main, "Mugello", Int64(6), "Mugello Dry")
            ),
            (
                L10n.format("track.briefing.fallback.summary_with_history", language: .en, bundle: .main, "Mugello", Int64(4)),
                L10n.format("track.briefing.fallback.summary_with_history", language: .it, bundle: .main, "Mugello", Int64(4))
            ),
            (
                L10n.format("track.briefing.fallback.summary_first_visit_with_setup", language: .en, bundle: .main, "Imola", "Base Track"),
                L10n.format("track.briefing.fallback.summary_first_visit_with_setup", language: .it, bundle: .main, "Imola", "Base Track")
            ),
            (
                L10n.format("track.briefing.fallback.summary_first_visit", language: .en, bundle: .main, "Imola"),
                L10n.format("track.briefing.fallback.summary_first_visit", language: .it, bundle: .main, "Imola")
            ),
            (
                L10n.format("track.briefing.fallback.pressures_hot_return", language: .en, bundle: .main, "F 2.15 / R 1.85", "F 2.35 / R 2.00"),
                L10n.format("track.briefing.fallback.pressures_hot_return", language: .it, bundle: .main, "Ant 2,15 / Post 1,85", "Ant 2,35 / Post 2,00")
            ),
            (
                L10n.format("track.briefing.fallback.pressures_hot_only", language: .en, bundle: .main, "F 2.15"),
                L10n.format("track.briefing.fallback.pressures_hot_only", language: .it, bundle: .main, "Ant 2,15")
            ),
            (
                L10n.format("track.briefing.fallback.pressures_return_only", language: .en, bundle: .main, "R 2.00"),
                L10n.format("track.briefing.fallback.pressures_return_only", language: .it, bundle: .main, "Post 2,00")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_telemetry_lap_pressures", language: .en, bundle: .main, "1:58.42", "last hot F 2.15"),
                L10n.format("track.briefing.fallback.bullet_telemetry_lap_pressures", language: .it, bundle: .main, "1:58.42", "ultime a caldo Ant 2,15")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_telemetry_lap_only", language: .en, bundle: .main, "1:58.42"),
                L10n.format("track.briefing.fallback.bullet_telemetry_lap_only", language: .it, bundle: .main, "1:58.42")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_telemetry_pressures_only", language: .en, bundle: .main, "last hot F 2.15"),
                L10n.format("track.briefing.fallback.bullet_telemetry_pressures_only", language: .it, bundle: .main, "ultime a caldo Ant 2,15")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_setup_with_targets", language: .en, bundle: .main, "Mugello Dry", "Cold: F 2.00 / R 1.75"),
                L10n.format("track.briefing.fallback.bullet_setup_with_targets", language: .it, bundle: .main, "Mugello Dry", "Freddo: Ant 2,00 / Post 1,75")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_setup_only", language: .en, bundle: .main, "Mugello Dry"),
                L10n.format("track.briefing.fallback.bullet_setup_only", language: .it, bundle: .main, "Mugello Dry")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_targets_only", language: .en, bundle: .main, "Hot: F 2.25 / R 1.90"),
                L10n.format("track.briefing.fallback.bullet_targets_only", language: .it, bundle: .main, "Caldo: Ant 2,25 / Post 1,90")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_heat_cycles", language: .en, bundle: .main, "Rear Tire: 3/12"),
                L10n.format("track.briefing.fallback.bullet_heat_cycles", language: .it, bundle: .main, "Rear Tire: 3/12")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_checklist_pending", language: .en, bundle: .main, Int64(3)),
                L10n.format("track.briefing.fallback.bullet_checklist_pending", language: .it, bundle: .main, Int64(3))
            ),
            (
                L10n.format("track.briefing.fallback.bullet_last_feedback", language: .en, bundle: .main, "Front stable"),
                L10n.format("track.briefing.fallback.bullet_last_feedback", language: .it, bundle: .main, "Anteriore stabile")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_conditions_full", language: .en, bundle: .main, "Sunny", "24 °C", "39 °C"),
                L10n.format("track.briefing.fallback.bullet_conditions_full", language: .it, bundle: .main, "Soleggiato", "24 °C", "39 °C")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_conditions_ambient", language: .en, bundle: .main, "Cloudy", "19 °C"),
                L10n.format("track.briefing.fallback.bullet_conditions_ambient", language: .it, bundle: .main, "Nuvoloso", "19 °C")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_conditions_track", language: .en, bundle: .main, "Damp", "26 °C"),
                L10n.format("track.briefing.fallback.bullet_conditions_track", language: .it, bundle: .main, "Umido", "26 °C")
            ),
            (
                L10n.format("track.briefing.fallback.bullet_conditions_weather", language: .en, bundle: .main, "Wet"),
                L10n.format("track.briefing.fallback.bullet_conditions_weather", language: .it, bundle: .main, "Bagnato")
            ),
            (
                L10n.format("analytics.track_season.recent_overflow_format", language: .en, bundle: .main, Int64(5), Int64(8)),
                L10n.format("analytics.track_season.recent_overflow_format", language: .it, bundle: .main, Int64(5), Int64(8))
            ),
            (
                L10n.format("analytics.kpi.activity_track_days", language: .en, bundle: .main, Int64(6)),
                L10n.format("analytics.kpi.activity_track_days", language: .it, bundle: .main, Int64(6))
            )
        ]

        for pair in formattedPairs {
            #expect(!pair.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!pair.it.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!pair.en.contains("%@") && !pair.en.contains("%lld"))
            #expect(!pair.it.contains("%@") && !pair.it.contains("%lld"))
            #expect(pair.en != pair.it)
        }

        let enPhotoCount = L10n.format("track.session.photos.count_format", language: .en, bundle: .main, Int64(2), Int64(5))
        let itPhotoCount = L10n.format("track.session.photos.count_format", language: .it, bundle: .main, Int64(2), Int64(5))
        #expect(enPhotoCount == "2 / 5")
        #expect(itPhotoCount == "2 / 5")

        let enSessionHeader = L10n.format("track.session.field.number_format", language: .en, bundle: .main, Int64(2))
        let itSessionHeader = L10n.format("track.session.field.number_format", language: .it, bundle: .main, Int64(2))
        #expect(enSessionHeader == "Session 2")
        #expect(itSessionHeader == "Turno 2")

        let enDiffBadge = L10n.format("track.setup.diff_count_vs_baseline", language: .en, bundle: .main, Int64(4))
        let itDiffBadge = L10n.format("track.setup.diff_count_vs_baseline", language: .it, bundle: .main, Int64(4))
        #expect(enDiffBadge == "4 diff vs. Road")
        #expect(itDiffBadge == "4 diff vs. Strada")

        let enHeatCycles = L10n.format("wear.trigger.heat_cycles", language: .en, bundle: .main, Int64(3), Int64(12))
        let itHeatCycles = L10n.format("wear.trigger.heat_cycles", language: .it, bundle: .main, Int64(3), Int64(12))
        #expect(enHeatCycles == "3/12 heat cycles")
        #expect(itHeatCycles == "3/12 cicli termici")

        let enChecklistPending = L10n.format("track.briefing.fallback.bullet_checklist_pending", language: .en, bundle: .main, Int64(3))
        let itChecklistPending = L10n.format("track.briefing.fallback.bullet_checklist_pending", language: .it, bundle: .main, Int64(3))
        #expect(enChecklistPending == "Track Ready checklist has 3 unchecked items — complete safety and torque checks first.")
        #expect(itChecklistPending == "La checklist Pronto Pista ha 3 voci da completare — esegui prima i controlli di sicurezza e coppie.")

        let enBriefingSummary = L10n.format("track.briefing.fallback.summary_with_history_and_setup", language: .en, bundle: .main, "Mugello", Int64(6), "Mugello Dry")
        let itBriefingSummary = L10n.format("track.briefing.fallback.summary_with_history_and_setup", language: .it, bundle: .main, "Mugello", Int64(6), "Mugello Dry")
        #expect(enBriefingSummary == "Mugello — 6 previous sessions recorded. Active setup: Mugello Dry.")
        #expect(itBriefingSummary == "Mugello — 6 turni precedenti registrati. Assetto attivo: Mugello Dry.")
    }

    @Test("Phase 7 Apple HIG accessibility labels, hints, and polished UI keys resolve distinct en and it translations")
    func phase7HIGRuntimeStringResolution() {
        let phase7Keys = [
            "accessibility.hint.add_vehicle",
            "accessibility.hint.dashboard_actions",
            "accessibility.hint.delete_vehicle",
            "accessibility.hint.edit_setup",
            "accessibility.hint.log_service",
            "accessibility.hint.open_pit_mode",
            "accessibility.hint.open_vehicle",
            "accessibility.hint.refresh_insights",
            "accessibility.hint.toggle_checklist_item",
            "accessibility.hint.toggle_component_pause",
            "accessibility.hint.toggle_seasonal_storage",
            "accessibility.hint.toggle_tire_set",
            "accessibility.hint.update_odometer",
            "track.checklist.more_actions",
            "track.setup.circuit_setups.empty_title",
            "vehicle.deadlines.actions_accessibility"
        ]

        for key in phase7Keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
    }

    @Test("v1.0.2 Phase 1 date and deadline keys resolve distinct en and it translations")
    func phase1DatesAndDeadlinesRuntimeStringResolution() {
        let keys = [
            "deadline.past_due.question_inspection",
            "deadline.past_due.question_road_tax",
            "deadline.past_due.answer_done",
            "deadline.past_due.answer_paid",
            "deadline.past_due.answer_not_done",
            "deadline.past_due.done_on",
            "deadline.past_due.next_due_format",
            "deadline.past_due.overdue_hint",
            "deadline.past_due.still_overdue_hint",
            "wizard.bureaucracy.registration_section",
            "wizard.bureaucracy.road_tax_rule_hint",
            "vehicle.registration_review.prompt",
            "vehicle.registration_review.action",
            "vehicle.registration_review.nav_title",
            "vehicle.registration_review.current_date",
            "vehicle.registration_review.proposed_date",
            "vehicle.registration_review.apply_toggle",
            "vehicle.registration_review.add_toggle",
            "vehicle.registration_review.none",
            "vehicle.registration_review.footer",
            "vehicle.deadlines.recalculate_from_registration",
            "vehicle.deadlines.mark_done",
            "vehicle.deadlines.mark_paid",
            "vehicle.deadlines.mark_renewed",
            "deadline.complete.nav_title",
            "deadline.complete.completed_on",
            "deadline.complete.paid_on",
            "deadline.complete.next_due_section",
            "deadline.complete.custom_toggle",
            "deadline.complete.custom_date_label",
            "deadline.complete.confirm",
            "vehicle.deadline_add.past_due_hint"
        ]
        #expect(keys.count == 32)

        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }

        #expect(L10n.string("vehicle.deadlines.mark_done", language: .en, bundle: .main) == "Mark as Done")
        #expect(L10n.string("vehicle.deadlines.mark_done", language: .it, bundle: .main) == "Segna come fatta")
        #expect(L10n.string("wizard.bureaucracy.registration_section", language: .it, bundle: .main) == "Immatricolazione")
        #expect(L10n.format("deadline.past_due.question_inspection", language: .en, bundle: .main, "30 Nov 2026") == "Was the inspection due on 30 Nov 2026 done?")
        #expect(L10n.format("deadline.past_due.question_inspection", language: .it, bundle: .main, "30 nov 2026") == "La revisione prevista il 30 nov 2026 è stata fatta?")
        #expect(L10n.format("deadline.past_due.question_road_tax", language: .en, bundle: .main, "30 Nov 2026") == "Was the road tax due on 30 Nov 2026 paid?")
        #expect(L10n.format("deadline.past_due.next_due_format", language: .it, bundle: .main, "30 nov 2028") == "Prossima scadenza: 30 nov 2028")
    }

    @Test("v1.0.2 Phase 1 gap-closure keys resolve distinct en and it translations")
    func phase1GapClosureRuntimeStringResolution() {
        let keys = [
            "vehicle.deadlines.road_tax_due_month",
            "vehicle.deadlines.payable_until",
            "notification.deadline.road_tax_due.body",
            "notification.deadline.road_tax_upcoming.body",
            "wizard.bureaucracy.road_tax_rule_hint"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.format("vehicle.deadlines.payable_until", language: .en, bundle: .main, "31 Dec 2026") == "Payable until 31 Dec 2026")
        #expect(L10n.format("vehicle.deadlines.payable_until", language: .it, bundle: .main, "31 dic 2026") == "Pagabile entro il 31 dic 2026")
        #expect(L10n.format("notification.deadline.road_tax_upcoming.body", language: .en, bundle: .main, "Road Tax", Int64(7)) == "Road Tax: 7 days left to pay.")
        #expect(L10n.format("notification.deadline.road_tax_upcoming.body", language: .it, bundle: .main, "Bollo", Int64(7)) == "Bollo: mancano 7 giorni per pagare.")
        #expect(L10n.string("wizard.bureaucracy.road_tax_rule_hint", language: .en, bundle: .main).hasSuffix("Payable until the end of the following month."))

        let sample = Date(timeIntervalSince1970: 1_798_200_000) // late December 2026, synthetic
        #expect(RoadTaxDueText.payableUntil(sample, locale: Locale(identifier: "en_US"), language: .en).hasPrefix("Payable until "))
        #expect(RoadTaxDueText.dueMonth(sample, locale: Locale(identifier: "it_IT"), language: .it).hasPrefix("Mese di scadenza: "))
    }

    @Test("v1.0.2 single-entry deadline keys resolve distinct en and it translations")
    func phase1SingleEntryRuntimeStringResolution() {
        let keys = [
            "vehicle.deadline_add.existing_hint",
            "vehicle.deadline_add.single_kind_hint",
            "deadline.merge.note_format"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.format("deadline.merge.note_format", language: .en, bundle: .main, "Road Tax 2025", "30 Sep 2025", "EUR 200") == "Merged duplicate: Road Tax 2025, due 30 Sep 2025, cost EUR 200")
        #expect(L10n.format("deadline.merge.note_format", language: .it, bundle: .main, "Bollo 2025", "30 set 2025", "EUR 200") == "Duplicato unito: Bollo 2025, scadenza 30 set 2025, costo EUR 200")
    }

    @Test("v1.0.2 Phase 2 document-reading keys resolve distinct en and it translations")
    func phase2DocumentReadingRuntimeStringResolution() {
        let keys = [
            "documents.read.filled_format",
            "documents.read.nothing_found",
            "documents.read.highlight_hint",
            "documents.read.note_intermediary_format",
            "documents.read.note_paid_on_format",
            "documents.read.road_tax_settled_format",
            "documents.read.road_tax_needs_registration",
            "documents.read.older.title",
            "documents.read.older.message_format",
            "documents.read.older.overwrite",
            "documents.read.older.archive_only",
            "documents.review.nav_title",
            "documents.review.section_values",
            "documents.review.current_value_format",
            "documents.review.attach_only",
            "documents.review.empty_value"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.format("documents.read.filled_format", language: .en, bundle: .main, Int64(3)) == "Values read from the document: 3. Check the highlighted fields.")
        #expect(L10n.format("documents.read.filled_format", language: .it, bundle: .main, Int64(3)) == "Valori letti dal documento: 3. Controlla i campi evidenziati.")
        #expect(L10n.format("documents.read.note_paid_on_format", language: .it, bundle: .main, "20/03/2026") == "Pagato il 20/03/2026")
        #expect(L10n.format("documents.read.note_intermediary_format", language: .en, bundle: .main, "AGENZIA TEST SRL") == "Agency: AGENZIA TEST SRL")
        #expect(L10n.format("documents.read.road_tax_settled_format", language: .it, bundle: .main, "novembre 2026", "novembre 2027") == "Ricevuta del bollo con scadenza novembre 2026. Prossima scadenza: novembre 2027.")
        #expect(L10n.format("documents.review.current_value_format", language: .en, bundle: .main, "15 Mar 2027") == "Now: 15 Mar 2027")
    }

    @Test("v1.0.2 Phase 2 gap-closure keys resolve distinct en and it translations")
    func phase2GapClosureRuntimeStringResolution() {
        let keys = [
            "documents.read.nothing_changed",
            "documents.upload.save_failed"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("documents.upload.save_failed", language: .en, bundle: .main) == "Could not store the document on this device. Try again.")
        #expect(L10n.string("documents.upload.save_failed", language: .it, bundle: .main) == "Impossibile salvare il documento sul dispositivo. Riprova.")
    }

    @Test("v1.0.2 Phase 2 follow-up keys resolve distinct en and it translations")
    func phase2FollowUpRuntimeStringResolution() {
        let keys = [
            "ai.error.timed_out",
            "wizard.bureaucracy.road_tax_confirm_registration_format"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("ai.error.timed_out", language: .en, bundle: .main) == "AI took too long to answer. Fill in the fields manually or try again later.")
        #expect(L10n.string("ai.error.timed_out", language: .it, bundle: .main) == "L'AI ha impiegato troppo tempo a rispondere. Compila i campi a mano o riprova più tardi.")
        #expect(L10n.format("wizard.bureaucracy.road_tax_confirm_registration_format", language: .en, bundle: .main, "5 Dec 2026") == "Registered on 5 Dec 2026")
    }

    @Test("v1.0.2 Phase 3 maintenance keys resolve distinct en and it translations")
    func phase3MaintenanceRuntimeStringResolution() {
        let keys = [
            "component.status.last_reset",
            "component.status.effective_usage",
            "component.cost_history.section",
            "component.wear.edit_button",
            "component.wear.sheet_title",
            "component.wear.state_section",
            "component.wear.preview_format",
            "component.wear.correction_footer",
            "component.cost_history.replaced_at_format",
            "wizard.maintenance.row_wear_format",
            "wizard.maintenance.row_paused",
            "wizard.maintenance.heat_cycles_row_format",
            "wizard.maintenance.edit_title",
            "wizard.maintenance.delete_confirm_title_format",
            "wizard.maintenance.delete_confirm_message",
            "wizard.maintenance.automatic_value_note",
            "wizard.maintenance.use_automatic",
            "wizard.maintenance.age_unknown_note",
            "wizard.maintenance.purchase_date_toggle",
            "wizard.maintenance.purchase_date",
            "wizard.maintenance.purchase_date_note",
            "vehicle.component_add.condition",
            "vehicle.component_add.condition_new",
            "vehicle.component_add.condition_in_use",
            "vehicle.component_add.in_use_note"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("vehicle.component_add.condition_in_use", language: .it, bundle: .main) == "Già in uso")
        #expect(L10n.string("component.status.last_reset", language: .en, bundle: .main) == "Last service")
        #expect(L10n.string("component.status.last_reset", language: .it, bundle: .main) == "Ultimo intervento")
        #expect(L10n.string("component.status.effective_usage", language: .en, bundle: .main) == "Used since last service")
        #expect(L10n.string("component.status.effective_usage", language: .it, bundle: .main) == "Usato dall'ultimo intervento")
        #expect(L10n.format("component.wear.preview_format", language: .en, bundle: .main, "90%") == "Wear: 90%")
        #expect(L10n.format("wizard.maintenance.delete_confirm_title_format", language: .it, bundle: .main, "Batteria") == "Eliminare Batteria?")
        #expect(L10n.format("wizard.maintenance.heat_cycles_row_format", language: .en, bundle: .main, Int64(7), Int64(16)) == "7/16 cycles")
        #expect(L10n.format("wizard.maintenance.heat_cycles_row_format", language: .it, bundle: .main, Int64(7), Int64(16)) == "7/16 cicli")
    }

    @Test("v1.0.2 Phase 3 purchase date keys resolve distinct en and it translations")
    func phase3PurchaseDateRuntimeStringResolution() {
        let keys = [
            "vehicle.specs.purchase_toggle",
            "vehicle.specs.purchase_date",
            "vehicle.specs.purchase_hint"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("vehicle.specs.purchase_date", language: .it, bundle: .main) == "Data di acquisto")
    }

    @Test("v1.0.2 Phase 3 replaced or checked keys resolve distinct en and it translations")
    func phase3ReplacedOrCheckedRuntimeStringResolution() {
        let keys = [
            "service.add.section.components_touched",
            "service.add.components.touched_footer",
            "service.add.components.replaced",
            "service.add.components.checked",
            "component.cost_history.checked_at_format",
            "pdf.logbook.checked_components"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("service.add.components.checked", language: .it, bundle: .main) == "Controllato")
    }

    @Test("v1.0.2 Phase 3 wear editing keys resolve distinct en and it translations")
    func phase3WearEditingRuntimeStringResolution() {
        let keys = [
            "component.wear.edit_footer",
            "component.wear.edit_button",
            "component.wear.sheet_title"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("component.wear.edit_button", language: .it, bundle: .main) == "Modifica usura")
    }

    @Test("v1.0.2 Phase 3 service delete wear keys resolve distinct en and it translations")
    func phase3ServiceDeleteWearRuntimeStringResolution() {
        let keys = [
            "service.detail.delete.wear_message",
            "service.detail.delete.restore_wear",
            "service.detail.delete.keep_wear",
            "service.detail.delete.kept_note"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("service.detail.delete.keep_wear", language: .it, bundle: .main) == "Elimina e mantieni l'usura attuale")
    }

    @Test("v1.0.2 Phase 3 service new component keys resolve distinct en and it translations")
    func phase3ServiceNewComponentRuntimeStringResolution() {
        let keys = [
            "service.add.components.add_new",
            "service.add.components.new_pending",
            "service.add.components.remove_new"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("service.add.components.add_new", language: .it, bundle: .main) == "Aggiungi nuovo componente")
    }

    @Test("v1.0.2 Phase 3 gap fix keys resolve distinct en and it translations")
    func phase3GapFixesRuntimeStringResolution() {
        let keys = [
            "service.add.components.checked_deselected_note",
            "vehicle.logbook.checked_components_count"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.format("vehicle.logbook.checked_components_count", language: .it, bundle: .main, Int64(2)) == "2 componenti controllati")
    }

    @Test("v1.0.2 Phase 3.1 circuit and lap keys resolve in en and it")
    func phase31CircuitRuntimeStringResolution() {
        let keys = [
            "circuit.picker.title",
            "circuit.picker.search_prompt",
            "circuit.picker.layout_title",
            "circuit.picker.no_results",
            "circuit.picker.choose_button",
            "circuit.picker.add_button",
            "circuit.database.title",
            "circuit.database.hub_subtitle",
            "circuit.database.edited_badge",
            "circuit.database.custom_badge",
            "circuit.database.footer_note",
            "circuit.detail.layouts_section",
            "circuit.detail.place_section",
            "circuit.detail.original_length_format",
            "circuit.detail.open_website",
            "circuit.detail.restore_button",
            "circuit.detail.restore_confirm_title",
            "circuit.detail.restore_confirm_message",
            "circuit.detail.delete_button",
            "circuit.detail.delete_confirm_title",
            "circuit.detail.delete_confirm_message",
            "circuit.editor.title_new",
            "circuit.editor.title_edit",
            "circuit.editor.step_format",
            "circuit.editor.next",
            "circuit.editor.section_identity",
            "circuit.editor.name_label",
            "circuit.editor.name_placeholder",
            "circuit.editor.locality_label",
            "circuit.editor.province_label",
            "circuit.editor.region_label",
            "circuit.editor.website_label",
            "circuit.editor.website_placeholder",
            "circuit.editor.website_invalid",
            "circuit.editor.layout_name_label",
            "circuit.editor.layout_name_placeholder",
            "circuit.editor.length_label",
            "circuit.editor.length_hint",
            "circuit.editor.length_invalid",
            "circuit.editor.add_layout",
            "circuit.editor.remove_layout",
            "circuit.editor.name_required",
            "circuit.editor.layout_required",
            "circuit.editor.preset_layout_note",
            "circuit.editor.save_error",
            "circuit.layout.full",
            "circuit.layout.gp",
            "circuit.layout.junior",
            "circuit.layout.full_car",
            "circuit.layout.full_moto",
            "circuit.layout.club",
            "circuit.layout.short",
            "circuit.layout.standard",
            "circuit.layout.extended",
            "region.it.abruzzo",
            "region.it.basilicata",
            "region.it.calabria",
            "region.it.campania",
            "region.it.emilia_romagna",
            "region.it.friuli_venezia_giulia",
            "region.it.lazio",
            "region.it.liguria",
            "region.it.lombardia",
            "region.it.marche",
            "region.it.molise",
            "region.it.piemonte",
            "region.it.puglia",
            "region.it.sardegna",
            "region.it.sicilia",
            "region.it.toscana",
            "region.it.trentino_alto_adige",
            "region.it.umbria",
            "region.it.valle_d_aosta",
            "region.it.veneto",
            "region.other",
            "track.day.form.circuit_layout_label",
            "track.day.form.circuit_length_label",
            "track.day.form.usage_manual_toggle",
            "track.day.form.usage_from_laps_hint",
            "track.day.form.usage_from_minutes_hint",
            "track.day.form.usage_needs_length_hint",
            "track.day.form.usage_manual_only_hint",
            "track.day.form.circuit_locked_after_apply",
            "track.session.section.laps_time",
            "track.session.field.laps",
            "track.session.field.laps_placeholder",
            "track.session.field.minutes",
            "track.session.field.minutes_placeholder",
            "track.session.field.minutes_hint",
            "track.session.laps_invalid",
            "track.session.minutes_invalid",
            "track.session.usage_locked_note",
            "track.day.session.laps_format",
            "track.day.session.minutes_format",
            "track.day.distance_from_laps_format",
            "track.day.time_from_minutes_format"
        ]
        let sameInBothLanguages: Set<String> = [
            "region.it.abruzzo",
            "region.it.basilicata",
            "region.it.calabria",
            "region.it.campania",
            "region.it.emilia_romagna",
            "region.it.friuli_venezia_giulia",
            "region.it.lazio",
            "region.it.liguria",
            "region.it.marche",
            "region.it.molise",
            "region.it.umbria",
            "region.it.veneto"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            if !sameInBothLanguages.contains(key) {
                #expect(enValue != itValue)
            }
        }
        #expect(L10n.string("region.it.lombardia", language: .en, bundle: .main) == "Lombardy")
        #expect(L10n.string("region.it.lombardia", language: .it, bundle: .main) == "Lombardia")
        #expect(L10n.format("track.day.session.laps_format", language: .it, bundle: .main, Int64(8)) == "Giri: 8")
        #expect(L10n.string("circuit.detail.open_website", language: .en, bundle: .main) == "Open official website")
        #expect(L10n.string("circuit.detail.open_website", language: .it, bundle: .main) == "Apri sito ufficiale")
        #expect(L10n.string("circuit.editor.website_label", language: .en, bundle: .main) == "Website")
        #expect(L10n.string("circuit.editor.website_label", language: .it, bundle: .main) == "Sito web")
    }

    @Test("v1.0.2 Phase 3.1 gap G1/G2 keys resolve in en and it")
    func phase31GapKeysRuntimeStringResolution() {
        let keys = [
            "track.hub.delete_day.subtract_usage",
            "track.hub.delete_day.keep_usage",
            "track.hub.delete_day.applied_message_format",
            "track.hub.delete_day.applied_clamped_message_format",
            "track.hub.delete_day.kept_note",
            "track.hub.delete_day.legacy_note",
            "track.day.form.add_to_circuits",
            "track.day.form.add_to_circuits_hint"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.format("track.hub.delete_day.applied_message_format", language: .it, bundle: .main, "101,4 km").contains("101,4 km"))
        let clamped = L10n.format(
            "track.hub.delete_day.applied_clamped_message_format",
            language: .it,
            bundle: .main,
            "1,5 h",
            "1 h"
        )
        #expect(clamped.contains("1,5 h"))
        #expect(clamped.contains("se ne possono sottrarre solo 1 h"))
        #expect(!clamped.contains("sottratte"))
    }

    @Test("v1.0.2 Phase 4 HIG polish keys resolve in en and it")
    func phase4KeysRuntimeStringResolution() {
        let keys = [
            "common.optional",
            "wizard.bureaucracy.insurance_provider_placeholder",
            "wizard.bureaucracy.insurance_policy_number_placeholder",
            "odometer.field.note_label",
            "wizard.summary.baseline_notes_label",
            "vehicle.storage.banner_title",
            "vehicle.storage.since_format",
            "track.day.actions_accessibility",
            "track.sag.summary_pair_format",
            "unit.seconds_short"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            if key != "unit.seconds_short" {
                #expect(enValue != itValue)
            }
        }
        #expect(L10n.format("vehicle.storage.duration_format", language: .it, bundle: .main, Int64(25)) == "Giorni in rimessaggio: 25")
        #expect(L10n.format("vehicle.storage.since_format", language: .it, bundle: .main, "12 nov 2026") == "Dal 12 nov 2026")
        #expect(
            L10n.format("track.sag.summary_pair_format", language: .it, bundle: .main, "25 mm", "30 mm")
                == "Statico 25 mm \u{00B7} Dinamico 30 mm"
        )
        #expect(L10n.string("vehicle.storage.title", language: .it, bundle: .main) == "Rimessaggio")
        let storageKeys = [
            "badge.seasonal_storage",
            "vehicle.storage.title",
            "vehicle.storage.duration_format",
            "vehicle.storage.enter_action",
            "vehicle.storage.exit_action",
            "vehicle.storage.active_description",
            "vehicle.storage.paused_description",
            "vehicle.storage.banner_title",
            "accessibility.hint.toggle_seasonal_storage",
            "garage.empty.subtitle",
            "settings.notifications.section_footer"
        ]
        for key in storageKeys {
            #expect(!L10n.string(key, language: .it, bundle: .main).lowercased().contains("sosta"))
        }
        #expect(!L10n.string("accessibility.hint.toggle_seasonal_storage", language: .en, bundle: .main).contains("calendar"))
        #expect(!L10n.string("accessibility.hint.toggle_seasonal_storage", language: .it, bundle: .main).contains("calendario"))
    }

    @Test("v1.0.2 Phase 5.1 singular keys resolve in en and it")
    func phase51SingularKeysRuntimeStringResolution() {
        let keys = [
            "unit.hour",
            "vehicle.logbook.reset_components_count_one",
            "vehicle.logbook.checked_components_count_one",
            "track.hub.delete_day.kept_note"
        ]
        for key in keys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
            #expect(enValue != itValue)
        }
        #expect(L10n.string("unit.hour", language: .it, bundle: .main) == "ora")
        #expect(L10n.string("unit.hour", language: .en, bundle: .main) == "hr")
        #expect(L10n.string("vehicle.logbook.reset_components_count_one", language: .it, bundle: .main) == "1 componente azzerato")
        #expect(L10n.string("vehicle.logbook.checked_components_count_one", language: .en, bundle: .main) == "1 component checked")
        #expect(L10n.string("track.hub.delete_day.kept_note", language: .it, bundle: .main).contains("in pausa"))
        #expect(L10n.string("track.hub.delete_day.kept_note", language: .en, bundle: .main).contains("paused"))
    }
}
