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
}
