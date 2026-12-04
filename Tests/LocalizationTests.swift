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
            .generationFailed("sample")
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
}
