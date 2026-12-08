import Foundation
import SwiftData

/// Errors surfaced by `BackupManager` during validation, preview, export, or restore.
enum BackupManagerError: Error, Sendable, Equatable {
    case missingDatabaseJSON
    case corruptDatabaseJSON
    case unsupportedSchemaVersion(Int)
    case unsafeMediaPath(String)
}

/// Snapshot of user preferences stored alongside the SwiftData backup payload.
struct BackupPreferencesDTO: Codable, Sendable, Equatable {
    static let notificationsEnabledKey = "settings.notificationsEnabled"
    static let odometerReminderEnabledKey = "settings.odometerReminderEnabled"
    static let odometerReminderIntervalDaysKey = "settings.odometerReminderIntervalDays"
    static let notificationHourKey = "settings.notificationHour"

    var currencyCodeOverride: String?
    var pressureUnitOverride: String?
    var temperatureUnitOverride: String?
    var notificationsEnabled: Bool
    var odometerReminderEnabled: Bool
    var odometerReminderIntervalDays: Int
    var notificationHour: Int

    /// Captures current `OverstintFormatters` and notification preference values from `UserDefaults`.
    static func capture(defaultsSuiteName: String? = nil) -> BackupPreferencesDTO {
        let defaults = resolvedDefaults(suiteName: defaultsSuiteName)

        let currencyRaw = normalizedNonEmpty(
            defaults.string(forKey: OverstintFormatters.currencyCodeOverrideKey)
        )?.uppercased()
        let pressureRaw = normalizedNonEmpty(
            defaults.string(forKey: OverstintFormatters.pressureUnitOverrideKey)
        )
        let temperatureRaw = normalizedNonEmpty(
            defaults.string(forKey: OverstintFormatters.temperatureUnitOverrideKey)
        )

        let notificationsEnabled: Bool = if defaults.object(forKey: notificationsEnabledKey) != nil {
            defaults.bool(forKey: notificationsEnabledKey)
        } else {
            true
        }
        let odometerReminderEnabled: Bool = if defaults.object(forKey: odometerReminderEnabledKey) != nil {
            defaults.bool(forKey: odometerReminderEnabledKey)
        } else {
            false
        }
        let rawInterval: Int = if defaults.object(forKey: odometerReminderIntervalDaysKey) != nil {
            defaults.integer(forKey: odometerReminderIntervalDaysKey)
        } else {
            30
        }
        let rawHour: Int = if defaults.object(forKey: notificationHourKey) != nil {
            defaults.integer(forKey: notificationHourKey)
        } else {
            9
        }

        return BackupPreferencesDTO(
            currencyCodeOverride: currencyRaw,
            pressureUnitOverride: pressureRaw,
            temperatureUnitOverride: temperatureRaw,
            notificationsEnabled: notificationsEnabled,
            odometerReminderEnabled: odometerReminderEnabled,
            odometerReminderIntervalDays: min(365, max(1, rawInterval)),
            notificationHour: min(23, max(0, rawHour))
        )
    }

    /// Applies these captured preference values into `UserDefaults`, clearing unit overrides when `nil`.
    func apply(defaultsSuiteName: String? = nil) {
        OverstintFormatters.setCurrencyCodeOverride(
            currencyCodeOverride,
            defaultsSuiteName: defaultsSuiteName
        )

        let parsedPressure = pressureUnitOverride.flatMap {
            TrackEngine.PressureUnitPreference(rawValue: $0)
        }
        OverstintFormatters.setPressureUnitOverride(
            parsedPressure,
            defaultsSuiteName: defaultsSuiteName
        )

        let parsedTemperature = temperatureUnitOverride.flatMap {
            TemperatureUnitPreference(rawValue: $0)
        }
        OverstintFormatters.setTemperatureUnitOverride(
            parsedTemperature,
            defaultsSuiteName: defaultsSuiteName
        )

        let defaults = Self.resolvedDefaults(suiteName: defaultsSuiteName)
        defaults.set(notificationsEnabled, forKey: Self.notificationsEnabledKey)
        defaults.set(odometerReminderEnabled, forKey: Self.odometerReminderEnabledKey)
        defaults.set(
            min(365, max(1, odometerReminderIntervalDays)),
            forKey: Self.odometerReminderIntervalDaysKey
        )
        defaults.set(
            min(23, max(0, notificationHour)),
            forKey: Self.notificationHourKey
        )
    }

    private static func resolvedDefaults(suiteName: String?) -> UserDefaults {
        if let suiteName, let custom = UserDefaults(suiteName: suiteName) {
            return custom
        }
        return .standard
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}

// MARK: - Versioned Backup DTOs (Schema v1, 13 SwiftData Models)

/// Root JSON document (`database.json`) encoded inside an Overstint `.zip` backup archive.
struct BackupDatabaseDTO: Codable, Sendable, Equatable {
    var schemaVersion: Int
    var appVersion: String
    var exportedAt: Date
    var preferences: BackupPreferencesDTO?
    var vehicles: [VehicleBackupDTO]
    var mediaAttachments: [MediaAttachmentBackupDTO]
    /// Added in v1.0.2 (Phase 3.1); nil in older backups (existing circuits are then kept on restore).
    var userCircuits: [UserCircuitBackupDTO]?
}

struct UserCircuitBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var presetID: String?
    var name: String?
    var locality: String?
    var province: String?
    var regionKey: String?
    var website: String?
    var createdAt: Date
    var updatedAt: Date
    var layouts: [UserCircuitLayoutBackupDTO]
}

struct UserCircuitLayoutBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var layoutID: String
    var name: String?
    var lengthMeters: Double?
    var sortOrder: Int
}

struct VehicleBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var name: String
    var type: VehicleType
    var trackUsageMode: TrackUsageMode
    var brand: String
    var model: String
    var year: Int
    var licensePlate: String?
    var vin: String?
    var registrationDate: Date?
    var usageUnit: UsageUnit
    var currentCounter: Double
    var accentHexColor: String
    var visualStyle: VehicleVisualStyle
    var silhouetteCategory: SilhouetteCategory
    var heroImagePath: String?
    var registrationDocumentPath: String? = nil
    var activeSetupID: UUID?
    var technicalNotes: String
    var isInSeasonalStorage: Bool
    var seasonalStorageStartedAt: Date?
    var seasonalStorageIntervals: [SeasonalStorageInterval]
    var createdAt: Date

    var odometerLogs: [OdometerLogBackupDTO]
    var components: [MaintenanceComponentBackupDTO]
    var deadlines: [DocumentDeadlineBackupDTO]
    var serviceLogs: [ServiceLogBackupDTO]
    var trackDays: [TrackDayBackupDTO]
    var setups: [VehicleSetupBackupDTO]
    var checklists: [TrackChecklistBackupDTO]
    /// Added in v1.0.2; nil in older backups.
    var purchaseDate: Date?
}

struct OdometerLogBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var value: Double
    var recordedAt: Date
    var source: CounterLogSource
    var note: String?
}

struct MaintenanceComponentBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var name: String
    var category: ComponentCategory
    var triggerMode: TriggerMode
    var usageInterval: Double?
    var timeIntervalMonths: Int?
    var lastResetCounter: Double
    var lastResetDate: Date
    var isPaused: Bool
    var accumulatedUsageBeforePause: Double
    var trackWearMultiplier: Double
    var trackWearBonusUsage: Double
    var maxHeatCycles: Int?
    var currentHeatCycles: Int
    var tireCompound: String?
    var usesTireWarmers: Bool
    var dominantWearSide: TireWearSide?
    var warningThresholdPct: Double
    var partNumber: String?
    var technicalSpec: String?
    var purchaseURL: String?
    var isActive: Bool
}

struct DocumentDeadlineBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var kind: DeadlineKind
    var title: String
    var expiryDate: Date
    var counterLimit: Double?
    var recurrenceMonths: Int?
    var estimatedCost: Double?
    var isSuspended: Bool
    var suspendedAt: Date?
    var totalSuspendedDays: Int
    var policyOrContractNumber: String?
    var providerName: String?
    var documentAttachmentPath: String? = nil
    var archivedDocuments: [ArchivedDeadlineDocument]? = nil
    var notifyDaysBefore: [Int]
    var notes: String?
}

struct ServiceLogBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var category: ServiceCategory
    var title: String
    var date: Date
    var counterAtService: Double
    var performedBy: PerformerType
    var workshopName: String?
    var partsCost: Double
    var laborCost: Double
    var totalCost: Double
    var resetComponentIDs: [UUID]
    var symptomDescription: String?
    var downtimeDays: Int?
    var warrantyType: WarrantyClaimType?
    var claimNumber: String?
    var coveredValueEstimate: Double?
    var notes: String?
    /// Added in v1.0.2; nil in older backups.
    var resetComponentUsages: [Double]?
    var resetComponentWearFractions: [Double]?
    /// Added in v1.0.2 (checked components); nil in older backups.
    var checkedComponentIDs: [UUID]?
    var checkedComponentUsages: [Double]?
    var checkedComponentWearFractions: [Double]?
}

struct TrackDayBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var circuitName: String
    var date: Date
    var trackUsageAmount: Double
    var ambientTempC: Double?
    var trackTempC: Double?
    var weatherCondition: TrackWeather
    var appliedSetupID: UUID?
    var registrationCost: Double
    var logisticsCost: Double
    var multiplierApplied: Bool
    var notes: String?
    /// Added in v1.0.2 (Phase 3.1); nil in older backups.
    var circuitID: String?
    var circuitLayoutID: String?
    var circuitLengthMeters: Double?
    var usageManualOverride: Bool?
    /// Added in v1.0.2 (Phase 3.1, G1); nil in older backups.
    var appliedOdometerLogID: UUID?
    var appliedComponentIDs: [UUID]?
    var appliedComponentBonuses: [Double]?
    var appliedComponentResetDates: [Date]?
    var sessions: [TrackSessionBackupDTO]
}

struct TrackSessionBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var sessionNumber: Int
    var recordedAt: Date
    var frontPressureHotBar: Double?
    var rearPressureHotBar: Double?
    var frontPressureReturnBar: Double?
    var rearPressureReturnBar: Double?
    var manualBestLapSeconds: Double?
    var countedAsHeatCycle: Bool
    var riderFeedback: String?
    var setupDeltaNotes: String?
    /// Added in v1.0.2 (Phase 3.1); nil in older backups.
    var lapCount: Int?
    var durationMinutes: Int?
}

struct VehicleSetupBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var name: String
    var circuitName: String?
    var isRoadBaseline: Bool
    var forkCompressionClicks: Int?
    var forkReboundClicks: Int?
    var forkPreloadTurns: Double?
    var forkHeightMm: Double?
    var shockCompressionClicks: Int?
    var shockReboundClicks: Int?
    var shockPreloadTurns: Double?
    var targetColdFrontBar: Double?
    var targetColdRearBar: Double?
    var targetHotFrontBar: Double?
    var targetHotRearBar: Double?
    var frontSprocketTeeth: Int?
    var rearSprocketTeeth: Int?
    var engineMap: String?
    var tractionControlLevel: String?
    var engineBrakeLevel: String?
    var antiWheelieLevel: String?
    var notes: String?
    var updatedAt: Date
}

struct TrackChecklistBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var title: String
    var phase: ChecklistPhase
    var items: [ChecklistItemBackupDTO]
}

struct ChecklistItemBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var title: String
    var torqueSpecNm: String?
    var isChecked: Bool
    var sortOrder: Int
}

struct MediaAttachmentBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var relativePath: String
    var caption: String?
    var createdAt: Date
    var vehicleID: UUID?
    var serviceLogID: UUID?
    var trackSessionID: UUID?
}

/// Validated metadata summary returned by `BackupManager.previewBackup` and `BackupManager.restoreBackup`.
struct BackupPreview: Sendable, Equatable {
    let schemaVersion: Int
    let appVersion: String
    let exportedAt: Date
    let vehicleCount: Int
    let odometerLogCount: Int
    let componentCount: Int
    let deadlineCount: Int
    let serviceLogCount: Int
    let trackDayCount: Int
    let trackSessionCount: Int
    let setupCount: Int
    let checklistCount: Int
    let checklistItemCount: Int
    let mediaAttachmentCount: Int
    let mediaFileCount: Int
    let totalMediaBytes: Int
}

/// Versioned `.zip` export, preview validation, and atomic replace-all restore manager covering all 13 SwiftData models.
enum BackupManager: Sendable {
    static let currentSchemaVersion = 1
    static let databaseEntryPath = "database.json"
    static let mediaDirectoryPrefix = "media/"

    private struct ValidatedBackupPayload: Sendable {
        let database: BackupDatabaseDTO
        let mediaFiles: [(relativePath: String, data: Data)]
        let preview: BackupPreview
    }

    nonisolated static func defaultAppVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    // MARK: - Export

    /// Exports all 13 SwiftData models, preferences, and `LocalMediaStore` files into an in-memory `.zip` archive.
    @MainActor
    static func exportBackupData(
        from modelContext: ModelContext,
        mediaStore: LocalMediaStore = .shared,
        defaultsSuiteName: String? = nil,
        appVersion: String = defaultAppVersion(),
        now: Date = .now
    ) async throws -> Data {
        let database = try buildDatabaseDTO(
            from: modelContext,
            defaultsSuiteName: defaultsSuiteName,
            appVersion: appVersion,
            now: now
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let databaseData = try encoder.encode(database)

        var entries: [ZipEntry] = [
            ZipEntry(
                path: databaseEntryPath,
                data: databaseData,
                preferCompression: true,
                modifiedAt: now
            )
        ]

        var allMediaPaths = Set(try await mediaStore.listAllRelativePaths())
        for vehicle in database.vehicles {
            if let path = vehicle.heroImagePath, !path.isEmpty {
                allMediaPaths.insert(path)
            }
            if let path = vehicle.registrationDocumentPath, !path.isEmpty {
                allMediaPaths.insert(path)
            }
            for deadline in vehicle.deadlines {
                if let path = deadline.documentAttachmentPath, !path.isEmpty {
                    allMediaPaths.insert(path)
                }
                for archived in deadline.archivedDocuments ?? [] where !archived.documentPath.isEmpty {
                    allMediaPaths.insert(archived.documentPath)
                }
            }
        }
        for attachment in database.mediaAttachments where !attachment.relativePath.isEmpty {
            allMediaPaths.insert(attachment.relativePath)
        }

        for relativePath in allMediaPaths.sorted() {
            guard let fileData = try? await mediaStore.loadData(relativePath: relativePath) else {
                continue
            }
            entries.append(
                ZipEntry(
                    path: "\(mediaDirectoryPrefix)\(relativePath)",
                    data: fileData,
                    preferCompression: false,
                    modifiedAt: now
                )
            )
        }

        return try ZipArchive.encode(entries: entries)
    }

    /// Exports a full `.zip` backup archive to `destinationURL` or a timestamped temporary file.
    @MainActor
    static func exportBackupArchive(
        from modelContext: ModelContext,
        to destinationURL: URL? = nil,
        mediaStore: LocalMediaStore = .shared,
        defaultsSuiteName: String? = nil,
        appVersion: String = defaultAppVersion(),
        now: Date = .now
    ) async throws -> URL {
        let archiveData = try await exportBackupData(
            from: modelContext,
            mediaStore: mediaStore,
            defaultsSuiteName: defaultsSuiteName,
            appVersion: appVersion,
            now: now
        )

        let resolvedURL = destinationURL ?? defaultTemporaryArchiveURL(for: now)
        let directory = resolvedURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try archiveData.write(to: resolvedURL, options: .atomic)
        return resolvedURL
    }

    // MARK: - Preview Validation

    /// Validates an in-memory `.zip` backup archive and returns `BackupPreview` counts without mutating state.
    nonisolated static func previewBackup(data: Data) throws -> BackupPreview {
        try decodeAndValidate(data: data).preview
    }

    /// Validates a `.zip` backup file on disk and returns `BackupPreview` counts without mutating state.
    nonisolated static func previewBackup(at url: URL) throws -> BackupPreview {
        let data = try Data(contentsOf: url)
        return try previewBackup(data: data)
    }

    // MARK: - Atomic Replace-All Restore

    /// Validates an in-memory `.zip` backup, then atomically replaces SwiftData models, `LocalMediaStore` files, and preferences.
    @MainActor
    static func restoreBackup(
        data: Data,
        into modelContext: ModelContext,
        mediaStore: LocalMediaStore = .shared,
        defaultsSuiteName: String? = nil
    ) async throws -> BackupPreview {
        let payload = try decodeAndValidate(data: data)

        try deleteAllModels(in: modelContext)

        do {
            try insertRestoredModels(from: payload.database, into: modelContext)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }

        try await mediaStore.removeAll()
        for (relativePath, bytes) in payload.mediaFiles {
            try await mediaStore.saveRawData(bytes, relativePath: relativePath)
        }

        payload.database.preferences?.apply(defaultsSuiteName: defaultsSuiteName)
        return payload.preview
    }

    /// Validates a `.zip` backup file at `url`, then atomically replaces SwiftData models, `LocalMediaStore` files, and preferences.
    @MainActor
    static func restoreBackup(
        from url: URL,
        into modelContext: ModelContext,
        mediaStore: LocalMediaStore = .shared,
        defaultsSuiteName: String? = nil
    ) async throws -> BackupPreview {
        let data = try Data(contentsOf: url)
        return try await restoreBackup(
            data: data,
            into: modelContext,
            mediaStore: mediaStore,
            defaultsSuiteName: defaultsSuiteName
        )
    }

    // MARK: - Private Helpers

    @MainActor
    private static func buildDatabaseDTO(
        from modelContext: ModelContext,
        defaultsSuiteName: String?,
        appVersion: String,
        now: Date
    ) throws -> BackupDatabaseDTO {
        let vehicles = try modelContext.fetch(FetchDescriptor<Vehicle>())
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        let vehicleDTOs = vehicles.map { vehicle in
            VehicleBackupDTO(
                id: vehicle.id,
                name: vehicle.name,
                type: vehicle.type,
                trackUsageMode: vehicle.trackUsageMode,
                brand: vehicle.brand,
                model: vehicle.model,
                year: vehicle.year,
                licensePlate: vehicle.licensePlate,
                vin: vehicle.vin,
                registrationDate: vehicle.registrationDate,
                usageUnit: vehicle.usageUnit,
                currentCounter: vehicle.currentCounter,
                accentHexColor: vehicle.accentHexColor,
                visualStyle: vehicle.visualStyle,
                silhouetteCategory: vehicle.silhouetteCategory,
                heroImagePath: vehicle.heroImagePath,
                registrationDocumentPath: vehicle.registrationDocumentPath,
                activeSetupID: vehicle.activeSetupID,
                technicalNotes: vehicle.technicalNotes,
                isInSeasonalStorage: vehicle.isInSeasonalStorage,
                seasonalStorageStartedAt: vehicle.seasonalStorageStartedAt,
                seasonalStorageIntervals: vehicle.seasonalStorageIntervals,
                createdAt: vehicle.createdAt,
                odometerLogs: vehicle.odometerLogs
                    .sorted { lhs, rhs in
                        if lhs.recordedAt != rhs.recordedAt {
                            return lhs.recordedAt < rhs.recordedAt
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { log in
                        OdometerLogBackupDTO(
                            id: log.id,
                            value: log.value,
                            recordedAt: log.recordedAt,
                            source: log.source,
                            note: log.note
                        )
                    },
                components: vehicle.components
                    .sorted { lhs, rhs in
                        if lhs.name != rhs.name {
                            return lhs.name < rhs.name
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { component in
                        MaintenanceComponentBackupDTO(
                            id: component.id,
                            name: component.name,
                            category: component.category,
                            triggerMode: component.triggerMode,
                            usageInterval: component.usageInterval,
                            timeIntervalMonths: component.timeIntervalMonths,
                            lastResetCounter: component.lastResetCounter,
                            lastResetDate: component.lastResetDate,
                            isPaused: component.isPaused,
                            accumulatedUsageBeforePause: component.accumulatedUsageBeforePause,
                            trackWearMultiplier: component.trackWearMultiplier,
                            trackWearBonusUsage: component.trackWearBonusUsage,
                            maxHeatCycles: component.maxHeatCycles,
                            currentHeatCycles: component.currentHeatCycles,
                            tireCompound: component.tireCompound,
                            usesTireWarmers: component.usesTireWarmers,
                            dominantWearSide: component.dominantWearSide,
                            warningThresholdPct: component.warningThresholdPct,
                            partNumber: component.partNumber,
                            technicalSpec: component.technicalSpec,
                            purchaseURL: component.purchaseURL,
                            isActive: component.isActive
                        )
                    },
                deadlines: vehicle.deadlines
                    .sorted { lhs, rhs in
                        if lhs.expiryDate != rhs.expiryDate {
                            return lhs.expiryDate < rhs.expiryDate
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { deadline in
                        DocumentDeadlineBackupDTO(
                            id: deadline.id,
                            kind: deadline.kind,
                            title: deadline.title,
                            expiryDate: deadline.expiryDate,
                            counterLimit: deadline.counterLimit,
                            recurrenceMonths: deadline.recurrenceMonths,
                            estimatedCost: deadline.estimatedCost,
                            isSuspended: deadline.isSuspended,
                            suspendedAt: deadline.suspendedAt,
                            totalSuspendedDays: deadline.totalSuspendedDays,
                            policyOrContractNumber: deadline.policyOrContractNumber,
                            providerName: deadline.providerName,
                            documentAttachmentPath: deadline.documentAttachmentPath,
                            archivedDocuments: deadline.archivedDocuments,
                            notifyDaysBefore: deadline.notifyDaysBefore,
                            notes: deadline.notes
                        )
                    },
                serviceLogs: vehicle.serviceLogs
                    .sorted { lhs, rhs in
                        if lhs.date != rhs.date {
                            return lhs.date < rhs.date
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { log in
                        ServiceLogBackupDTO(
                            id: log.id,
                            category: log.category,
                            title: log.title,
                            date: log.date,
                            counterAtService: log.counterAtService,
                            performedBy: log.performedBy,
                            workshopName: log.workshopName,
                            partsCost: log.partsCost,
                            laborCost: log.laborCost,
                            totalCost: log.totalCost,
                            resetComponentIDs: log.resetComponentIDs,
                            symptomDescription: log.symptomDescription,
                            downtimeDays: log.downtimeDays,
                            warrantyType: log.warrantyType,
                            claimNumber: log.claimNumber,
                            coveredValueEstimate: log.coveredValueEstimate,
                            notes: log.notes,
                            resetComponentUsages: log.resetComponentUsages,
                            resetComponentWearFractions: log.resetComponentWearFractions,
                            checkedComponentIDs: log.checkedComponentIDs,
                            checkedComponentUsages: log.checkedComponentUsages,
                            checkedComponentWearFractions: log.checkedComponentWearFractions
                        )
                    },
                trackDays: vehicle.trackDays
                    .sorted { lhs, rhs in
                        if lhs.date != rhs.date {
                            return lhs.date < rhs.date
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { day in
                        TrackDayBackupDTO(
                            id: day.id,
                            circuitName: day.circuitName,
                            date: day.date,
                            trackUsageAmount: day.trackUsageAmount,
                            ambientTempC: day.ambientTempC,
                            trackTempC: day.trackTempC,
                            weatherCondition: day.weatherCondition,
                            appliedSetupID: day.appliedSetupID,
                            registrationCost: day.registrationCost,
                            logisticsCost: day.logisticsCost,
                            multiplierApplied: day.multiplierApplied,
                            notes: day.notes,
                            circuitID: day.circuitID,
                            circuitLayoutID: day.circuitLayoutID,
                            circuitLengthMeters: day.circuitLengthMeters,
                            usageManualOverride: day.usageManualOverride,
                            appliedOdometerLogID: day.appliedOdometerLogID,
                            appliedComponentIDs: day.appliedComponentIDs,
                            appliedComponentBonuses: day.appliedComponentBonuses,
                            appliedComponentResetDates: day.appliedComponentResetDates,
                            sessions: day.sessions
                                .sorted { lhs, rhs in
                                    if lhs.sessionNumber != rhs.sessionNumber {
                                        return lhs.sessionNumber < rhs.sessionNumber
                                    }
                                    if lhs.recordedAt != rhs.recordedAt {
                                        return lhs.recordedAt < rhs.recordedAt
                                    }
                                    return lhs.id.uuidString < rhs.id.uuidString
                                }
                                .map { session in
                                    TrackSessionBackupDTO(
                                        id: session.id,
                                        sessionNumber: session.sessionNumber,
                                        recordedAt: session.recordedAt,
                                        frontPressureHotBar: session.frontPressureHotBar,
                                        rearPressureHotBar: session.rearPressureHotBar,
                                        frontPressureReturnBar: session.frontPressureReturnBar,
                                        rearPressureReturnBar: session.rearPressureReturnBar,
                                        manualBestLapSeconds: session.manualBestLapSeconds,
                                        countedAsHeatCycle: session.countedAsHeatCycle,
                                        riderFeedback: session.riderFeedback,
                                        setupDeltaNotes: session.setupDeltaNotes,
                                        lapCount: session.lapCount,
                                        durationMinutes: session.durationMinutes
                                    )
                                }
                        )
                    },
                setups: vehicle.setups
                    .sorted { lhs, rhs in
                        if lhs.updatedAt != rhs.updatedAt {
                            return lhs.updatedAt < rhs.updatedAt
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { setup in
                        VehicleSetupBackupDTO(
                            id: setup.id,
                            name: setup.name,
                            circuitName: setup.circuitName,
                            isRoadBaseline: setup.isRoadBaseline,
                            forkCompressionClicks: setup.forkCompressionClicks,
                            forkReboundClicks: setup.forkReboundClicks,
                            forkPreloadTurns: setup.forkPreloadTurns,
                            forkHeightMm: setup.forkHeightMm,
                            shockCompressionClicks: setup.shockCompressionClicks,
                            shockReboundClicks: setup.shockReboundClicks,
                            shockPreloadTurns: setup.shockPreloadTurns,
                            targetColdFrontBar: setup.targetColdFrontBar,
                            targetColdRearBar: setup.targetColdRearBar,
                            targetHotFrontBar: setup.targetHotFrontBar,
                            targetHotRearBar: setup.targetHotRearBar,
                            frontSprocketTeeth: setup.frontSprocketTeeth,
                            rearSprocketTeeth: setup.rearSprocketTeeth,
                            engineMap: setup.engineMap,
                            tractionControlLevel: setup.tractionControlLevel,
                            engineBrakeLevel: setup.engineBrakeLevel,
                            antiWheelieLevel: setup.antiWheelieLevel,
                            notes: setup.notes,
                            updatedAt: setup.updatedAt
                        )
                    },
                checklists: vehicle.checklists
                    .sorted { lhs, rhs in
                        if lhs.title != rhs.title {
                            return lhs.title < rhs.title
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                    .map { checklist in
                        TrackChecklistBackupDTO(
                            id: checklist.id,
                            title: checklist.title,
                            phase: checklist.phase,
                            items: checklist.items
                                .sorted { lhs, rhs in
                                    if lhs.sortOrder != rhs.sortOrder {
                                        return lhs.sortOrder < rhs.sortOrder
                                    }
                                    return lhs.id.uuidString < rhs.id.uuidString
                                }
                                .map { item in
                                    ChecklistItemBackupDTO(
                                        id: item.id,
                                        title: item.title,
                                        torqueSpecNm: item.torqueSpecNm,
                                        isChecked: item.isChecked,
                                        sortOrder: item.sortOrder
                                    )
                                }
                        )
                    },
                purchaseDate: vehicle.purchaseDate
            )
        }

        let attachments = try modelContext.fetch(FetchDescriptor<MediaAttachment>())
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map { attachment in
                MediaAttachmentBackupDTO(
                    id: attachment.id,
                    relativePath: attachment.relativePath,
                    caption: attachment.caption,
                    createdAt: attachment.createdAt,
                    vehicleID: attachment.vehicle?.id,
                    serviceLogID: attachment.serviceLog?.id,
                    trackSessionID: attachment.trackSession?.id
                )
            }

        let userCircuitDTOs = try modelContext.fetch(FetchDescriptor<UserCircuit>())
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map { circuit in
                UserCircuitBackupDTO(
                    id: circuit.id,
                    presetID: circuit.presetID,
                    name: circuit.name,
                    locality: circuit.locality,
                    province: circuit.province,
                    regionKey: circuit.regionKey,
                    website: circuit.website,
                    createdAt: circuit.createdAt,
                    updatedAt: circuit.updatedAt,
                    layouts: circuit.layouts
                        .sorted { lhs, rhs in
                            if lhs.sortOrder != rhs.sortOrder {
                                return lhs.sortOrder < rhs.sortOrder
                            }
                            return lhs.layoutID < rhs.layoutID
                        }
                        .map { layout in
                            UserCircuitLayoutBackupDTO(
                                id: layout.id,
                                layoutID: layout.layoutID,
                                name: layout.name,
                                lengthMeters: layout.lengthMeters,
                                sortOrder: layout.sortOrder
                            )
                        }
                )
            }

        return BackupDatabaseDTO(
            schemaVersion: currentSchemaVersion,
            appVersion: appVersion,
            exportedAt: now,
            preferences: BackupPreferencesDTO.capture(defaultsSuiteName: defaultsSuiteName),
            vehicles: vehicleDTOs,
            mediaAttachments: attachments,
            userCircuits: userCircuitDTOs
        )
    }

    nonisolated private static func decodeAndValidate(data: Data) throws -> ValidatedBackupPayload {
        let entries = try ZipArchive.decode(data: data)
        guard let databaseData = entries[databaseEntryPath] else {
            throw BackupManagerError.missingDatabaseJSON
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let database: BackupDatabaseDTO
        do {
            database = try decoder.decode(BackupDatabaseDTO.self, from: databaseData)
        } catch {
            throw BackupManagerError.corruptDatabaseJSON
        }

        guard (1...currentSchemaVersion).contains(database.schemaVersion) else {
            throw BackupManagerError.unsupportedSchemaVersion(database.schemaVersion)
        }

        for vehicle in database.vehicles {
            if let heroImagePath = vehicle.heroImagePath {
                _ = try validateRelativeMediaPath(heroImagePath, rawForError: heroImagePath)
            }
            if let regPath = vehicle.registrationDocumentPath {
                _ = try validateRelativeMediaPath(regPath, rawForError: regPath)
            }
            for deadline in vehicle.deadlines {
                if let docPath = deadline.documentAttachmentPath {
                    _ = try validateRelativeMediaPath(docPath, rawForError: docPath)
                }
                for archived in deadline.archivedDocuments ?? [] {
                    _ = try validateRelativeMediaPath(archived.documentPath, rawForError: archived.documentPath)
                }
            }
        }
        for attachment in database.mediaAttachments {
            _ = try validateRelativeMediaPath(
                attachment.relativePath,
                rawForError: attachment.relativePath
            )
        }

        var mediaFiles: [(relativePath: String, data: Data)] = []
        var totalMediaBytes = 0
        for entryPath in entries.keys.sorted() where entryPath.hasPrefix(mediaDirectoryPrefix) {
            let relativePart = String(entryPath.dropFirst(mediaDirectoryPrefix.count))
            let validatedRel = try validateRelativeMediaPath(relativePart, rawForError: entryPath)
            if let fileData = entries[entryPath] {
                mediaFiles.append((relativePath: validatedRel, data: fileData))
                totalMediaBytes += fileData.count
            }
        }

        let preview = BackupPreview(
            schemaVersion: database.schemaVersion,
            appVersion: database.appVersion,
            exportedAt: database.exportedAt,
            vehicleCount: database.vehicles.count,
            odometerLogCount: database.vehicles.reduce(0) { $0 + $1.odometerLogs.count },
            componentCount: database.vehicles.reduce(0) { $0 + $1.components.count },
            deadlineCount: database.vehicles.reduce(0) { $0 + $1.deadlines.count },
            serviceLogCount: database.vehicles.reduce(0) { $0 + $1.serviceLogs.count },
            trackDayCount: database.vehicles.reduce(0) { $0 + $1.trackDays.count },
            trackSessionCount: database.vehicles.reduce(0) { total, vehicle in
                total + vehicle.trackDays.reduce(0) { $0 + $1.sessions.count }
            },
            setupCount: database.vehicles.reduce(0) { $0 + $1.setups.count },
            checklistCount: database.vehicles.reduce(0) { $0 + $1.checklists.count },
            checklistItemCount: database.vehicles.reduce(0) { total, vehicle in
                total + vehicle.checklists.reduce(0) { $0 + $1.items.count }
            },
            mediaAttachmentCount: database.mediaAttachments.count,
            mediaFileCount: mediaFiles.count,
            totalMediaBytes: totalMediaBytes
        )

        return ValidatedBackupPayload(
            database: database,
            mediaFiles: mediaFiles,
            preview: preview
        )
    }

    @MainActor
    static func deleteAllModels(in modelContext: ModelContext) throws {
        // Delete via fetched instances rather than `modelContext.delete(model:)` batch deletes,
        // which fail with Core Data 134050 on inverse nullify relationships (`MediaAttachment/vehicle`).
        try deleteAllInstances(of: Vehicle.self, in: modelContext)
        try modelContext.save()

        // Sweep any unattached records in leaf-to-parent order.
        try deleteAllInstances(of: MediaAttachment.self, in: modelContext)
        try deleteAllInstances(of: ChecklistItem.self, in: modelContext)
        try deleteAllInstances(of: TrackChecklist.self, in: modelContext)
        try deleteAllInstances(of: TrackSession.self, in: modelContext)
        try deleteAllInstances(of: TrackDay.self, in: modelContext)
        try deleteAllInstances(of: ServiceLog.self, in: modelContext)
        try deleteAllInstances(of: DocumentDeadline.self, in: modelContext)
        try deleteAllInstances(of: MaintenanceComponent.self, in: modelContext)
        try deleteAllInstances(of: OdometerLog.self, in: modelContext)
        try deleteAllInstances(of: VehicleSetup.self, in: modelContext)
        if modelContext.hasChanges {
            try modelContext.save()
        }
    }

    @MainActor
    private static func deleteAllInstances<T: PersistentModel>(
        of modelType: T.Type,
        in modelContext: ModelContext
    ) throws {
        for instance in try modelContext.fetch(FetchDescriptor<T>()) {
            modelContext.delete(instance)
        }
    }

    @MainActor
    private static func insertRestoredModels(
        from database: BackupDatabaseDTO,
        into modelContext: ModelContext
    ) throws {
        var vehicleByID: [UUID: Vehicle] = [:]
        var serviceLogByID: [UUID: ServiceLog] = [:]
        var trackSessionByID: [UUID: TrackSession] = [:]

        for vehicleDTO in database.vehicles {
            let vehicle = Vehicle(
                id: vehicleDTO.id,
                name: vehicleDTO.name,
                type: vehicleDTO.type,
                trackUsageMode: vehicleDTO.trackUsageMode,
                brand: vehicleDTO.brand,
                model: vehicleDTO.model,
                year: vehicleDTO.year,
                licensePlate: vehicleDTO.licensePlate,
                vin: vehicleDTO.vin,
                registrationDate: vehicleDTO.registrationDate,
                purchaseDate: vehicleDTO.purchaseDate,
                usageUnit: vehicleDTO.usageUnit,
                currentCounter: vehicleDTO.currentCounter,
                accentHexColor: vehicleDTO.accentHexColor,
                visualStyle: vehicleDTO.visualStyle,
                silhouetteCategory: vehicleDTO.silhouetteCategory,
                heroImagePath: vehicleDTO.heroImagePath,
                registrationDocumentPath: vehicleDTO.registrationDocumentPath,
                activeSetupID: vehicleDTO.activeSetupID,
                technicalNotes: vehicleDTO.technicalNotes,
                isInSeasonalStorage: vehicleDTO.isInSeasonalStorage,
                seasonalStorageStartedAt: vehicleDTO.seasonalStorageStartedAt,
                seasonalStorageIntervals: vehicleDTO.seasonalStorageIntervals,
                createdAt: vehicleDTO.createdAt
            )
            modelContext.insert(vehicle)
            vehicleByID[vehicle.id] = vehicle

            for logDTO in vehicleDTO.odometerLogs {
                let log = OdometerLog(
                    id: logDTO.id,
                    vehicle: vehicle,
                    value: logDTO.value,
                    recordedAt: logDTO.recordedAt,
                    source: logDTO.source,
                    note: logDTO.note
                )
                modelContext.insert(log)
                if !vehicle.odometerLogs.contains(where: { $0.id == log.id }) {
                    vehicle.odometerLogs.append(log)
                }
            }

            for componentDTO in vehicleDTO.components {
                let component = MaintenanceComponent(
                    id: componentDTO.id,
                    vehicle: vehicle,
                    name: componentDTO.name,
                    category: componentDTO.category,
                    triggerMode: componentDTO.triggerMode,
                    usageInterval: componentDTO.usageInterval,
                    timeIntervalMonths: componentDTO.timeIntervalMonths,
                    lastResetCounter: componentDTO.lastResetCounter,
                    lastResetDate: componentDTO.lastResetDate,
                    isPaused: componentDTO.isPaused,
                    accumulatedUsageBeforePause: componentDTO.accumulatedUsageBeforePause,
                    trackWearMultiplier: componentDTO.trackWearMultiplier,
                    trackWearBonusUsage: componentDTO.trackWearBonusUsage,
                    maxHeatCycles: componentDTO.maxHeatCycles,
                    currentHeatCycles: componentDTO.currentHeatCycles,
                    tireCompound: componentDTO.tireCompound,
                    usesTireWarmers: componentDTO.usesTireWarmers,
                    dominantWearSide: componentDTO.dominantWearSide,
                    warningThresholdPct: componentDTO.warningThresholdPct,
                    partNumber: componentDTO.partNumber,
                    technicalSpec: componentDTO.technicalSpec,
                    purchaseURL: componentDTO.purchaseURL,
                    isActive: componentDTO.isActive
                )
                modelContext.insert(component)
                if !vehicle.components.contains(where: { $0.id == component.id }) {
                    vehicle.components.append(component)
                }
            }

            for deadlineDTO in vehicleDTO.deadlines {
                let deadline = DocumentDeadline(
                    id: deadlineDTO.id,
                    vehicle: vehicle,
                    kind: deadlineDTO.kind,
                    title: deadlineDTO.title,
                    expiryDate: deadlineDTO.expiryDate,
                    counterLimit: deadlineDTO.counterLimit,
                    recurrenceMonths: deadlineDTO.recurrenceMonths,
                    estimatedCost: deadlineDTO.estimatedCost,
                    isSuspended: deadlineDTO.isSuspended,
                    suspendedAt: deadlineDTO.suspendedAt,
                    totalSuspendedDays: deadlineDTO.totalSuspendedDays,
                    policyOrContractNumber: deadlineDTO.policyOrContractNumber,
                    providerName: deadlineDTO.providerName,
                    documentAttachmentPath: deadlineDTO.documentAttachmentPath,
                    archivedDocuments: deadlineDTO.archivedDocuments ?? [],
                    notifyDaysBefore: deadlineDTO.notifyDaysBefore,
                    notes: deadlineDTO.notes
                )
                modelContext.insert(deadline)
                if !vehicle.deadlines.contains(where: { $0.id == deadline.id }) {
                    vehicle.deadlines.append(deadline)
                }
            }

            for logDTO in vehicleDTO.serviceLogs {
                let serviceLog = ServiceLog(
                    id: logDTO.id,
                    vehicle: vehicle,
                    category: logDTO.category,
                    title: logDTO.title,
                    date: logDTO.date,
                    counterAtService: logDTO.counterAtService,
                    performedBy: logDTO.performedBy,
                    workshopName: logDTO.workshopName,
                    partsCost: logDTO.partsCost,
                    laborCost: logDTO.laborCost,
                    totalCost: logDTO.totalCost,
                    resetComponentIDs: logDTO.resetComponentIDs,
                    resetComponentUsages: logDTO.resetComponentUsages ?? [],
                    resetComponentWearFractions: logDTO.resetComponentWearFractions ?? [],
                    checkedComponentIDs: logDTO.checkedComponentIDs ?? [],
                    checkedComponentUsages: logDTO.checkedComponentUsages ?? [],
                    checkedComponentWearFractions: logDTO.checkedComponentWearFractions ?? [],
                    symptomDescription: logDTO.symptomDescription,
                    downtimeDays: logDTO.downtimeDays,
                    warrantyType: logDTO.warrantyType,
                    claimNumber: logDTO.claimNumber,
                    coveredValueEstimate: logDTO.coveredValueEstimate,
                    notes: logDTO.notes
                )
                modelContext.insert(serviceLog)
                serviceLogByID[serviceLog.id] = serviceLog
                if !vehicle.serviceLogs.contains(where: { $0.id == serviceLog.id }) {
                    vehicle.serviceLogs.append(serviceLog)
                }
            }

            for dayDTO in vehicleDTO.trackDays {
                let trackDay = TrackDay(
                    id: dayDTO.id,
                    vehicle: vehicle,
                    circuitName: dayDTO.circuitName,
                    date: dayDTO.date,
                    trackUsageAmount: dayDTO.trackUsageAmount,
                    ambientTempC: dayDTO.ambientTempC,
                    trackTempC: dayDTO.trackTempC,
                    weatherCondition: dayDTO.weatherCondition,
                    appliedSetupID: dayDTO.appliedSetupID,
                    registrationCost: dayDTO.registrationCost,
                    logisticsCost: dayDTO.logisticsCost,
                    multiplierApplied: dayDTO.multiplierApplied,
                    notes: dayDTO.notes,
                    circuitID: dayDTO.circuitID,
                    circuitLayoutID: dayDTO.circuitLayoutID,
                    circuitLengthMeters: dayDTO.circuitLengthMeters,
                    usageManualOverride: dayDTO.usageManualOverride ?? false,
                    appliedOdometerLogID: dayDTO.appliedOdometerLogID,
                    appliedComponentIDs: dayDTO.appliedComponentIDs ?? [],
                    appliedComponentBonuses: dayDTO.appliedComponentBonuses ?? [],
                    appliedComponentResetDates: dayDTO.appliedComponentResetDates ?? []
                )
                modelContext.insert(trackDay)
                if !vehicle.trackDays.contains(where: { $0.id == trackDay.id }) {
                    vehicle.trackDays.append(trackDay)
                }

                for sessionDTO in dayDTO.sessions {
                    let session = TrackSession(
                        id: sessionDTO.id,
                        trackDay: trackDay,
                        sessionNumber: sessionDTO.sessionNumber,
                        recordedAt: sessionDTO.recordedAt,
                        frontPressureHotBar: sessionDTO.frontPressureHotBar,
                        rearPressureHotBar: sessionDTO.rearPressureHotBar,
                        frontPressureReturnBar: sessionDTO.frontPressureReturnBar,
                        rearPressureReturnBar: sessionDTO.rearPressureReturnBar,
                        manualBestLapSeconds: sessionDTO.manualBestLapSeconds,
                        countedAsHeatCycle: sessionDTO.countedAsHeatCycle,
                        riderFeedback: sessionDTO.riderFeedback,
                        setupDeltaNotes: sessionDTO.setupDeltaNotes,
                        lapCount: sessionDTO.lapCount,
                        durationMinutes: sessionDTO.durationMinutes
                    )
                    modelContext.insert(session)
                    trackSessionByID[session.id] = session
                    if !trackDay.sessions.contains(where: { $0.id == session.id }) {
                        trackDay.sessions.append(session)
                    }
                }
            }

            for setupDTO in vehicleDTO.setups {
                let setup = VehicleSetup(
                    id: setupDTO.id,
                    vehicle: vehicle,
                    name: setupDTO.name,
                    circuitName: setupDTO.circuitName,
                    isRoadBaseline: setupDTO.isRoadBaseline,
                    forkCompressionClicks: setupDTO.forkCompressionClicks,
                    forkReboundClicks: setupDTO.forkReboundClicks,
                    forkPreloadTurns: setupDTO.forkPreloadTurns,
                    forkHeightMm: setupDTO.forkHeightMm,
                    shockCompressionClicks: setupDTO.shockCompressionClicks,
                    shockReboundClicks: setupDTO.shockReboundClicks,
                    shockPreloadTurns: setupDTO.shockPreloadTurns,
                    targetColdFrontBar: setupDTO.targetColdFrontBar,
                    targetColdRearBar: setupDTO.targetColdRearBar,
                    targetHotFrontBar: setupDTO.targetHotFrontBar,
                    targetHotRearBar: setupDTO.targetHotRearBar,
                    frontSprocketTeeth: setupDTO.frontSprocketTeeth,
                    rearSprocketTeeth: setupDTO.rearSprocketTeeth,
                    engineMap: setupDTO.engineMap,
                    tractionControlLevel: setupDTO.tractionControlLevel,
                    engineBrakeLevel: setupDTO.engineBrakeLevel,
                    antiWheelieLevel: setupDTO.antiWheelieLevel,
                    notes: setupDTO.notes,
                    updatedAt: setupDTO.updatedAt
                )
                modelContext.insert(setup)
                if !vehicle.setups.contains(where: { $0.id == setup.id }) {
                    vehicle.setups.append(setup)
                }
            }

            for checklistDTO in vehicleDTO.checklists {
                let checklist = TrackChecklist(
                    id: checklistDTO.id,
                    vehicle: vehicle,
                    title: checklistDTO.title,
                    phase: checklistDTO.phase
                )
                modelContext.insert(checklist)
                if !vehicle.checklists.contains(where: { $0.id == checklist.id }) {
                    vehicle.checklists.append(checklist)
                }

                for itemDTO in checklistDTO.items {
                    let item = ChecklistItem(
                        id: itemDTO.id,
                        checklist: checklist,
                        title: itemDTO.title,
                        torqueSpecNm: itemDTO.torqueSpecNm,
                        isChecked: itemDTO.isChecked,
                        sortOrder: itemDTO.sortOrder
                    )
                    modelContext.insert(item)
                    if !checklist.items.contains(where: { $0.id == item.id }) {
                        checklist.items.append(item)
                    }
                }
            }
        }

        for attachmentDTO in database.mediaAttachments {
            let ownerVehicle = attachmentDTO.vehicleID.flatMap { vehicleByID[$0] }
            let ownerServiceLog = attachmentDTO.serviceLogID.flatMap { serviceLogByID[$0] }
            let ownerTrackSession = attachmentDTO.trackSessionID.flatMap { trackSessionByID[$0] }

            let attachment = MediaAttachment(
                id: attachmentDTO.id,
                relativePath: attachmentDTO.relativePath,
                caption: attachmentDTO.caption,
                createdAt: attachmentDTO.createdAt,
                vehicle: ownerVehicle,
                serviceLog: ownerServiceLog,
                trackSession: ownerTrackSession
            )
            modelContext.insert(attachment)

            if let ownerVehicle, !ownerVehicle.attachments.contains(where: { $0.id == attachment.id }) {
                ownerVehicle.attachments.append(attachment)
            }
            if let ownerServiceLog, !ownerServiceLog.attachments.contains(where: { $0.id == attachment.id }) {
                ownerServiceLog.attachments.append(attachment)
            }
            if let ownerTrackSession, !ownerTrackSession.attachments.contains(where: { $0.id == attachment.id }) {
                ownerTrackSession.attachments.append(attachment)
            }
        }

        // Backups from before Phase 3.1 carry no circuit list: keep the circuits already on the phone.
        if let userCircuits = database.userCircuits {
            // Layouts without a circuit (left by an old bug) are not removed by the cascade: remove every layout first (3.1 AUDIT L4).
            try deleteAllInstances(of: UserCircuitLayout.self, in: modelContext)
            try deleteAllInstances(of: UserCircuit.self, in: modelContext)
            for circuitDTO in userCircuits {
                let circuit = UserCircuit(
                    id: circuitDTO.id,
                    presetID: circuitDTO.presetID,
                    name: circuitDTO.name,
                    locality: circuitDTO.locality,
                    province: circuitDTO.province,
                    regionKey: circuitDTO.regionKey,
                    website: circuitDTO.website,
                    createdAt: circuitDTO.createdAt,
                    updatedAt: circuitDTO.updatedAt
                )
                modelContext.insert(circuit)
                for layoutDTO in circuitDTO.layouts {
                    let layout = UserCircuitLayout(
                        id: layoutDTO.id,
                        circuit: circuit,
                        layoutID: layoutDTO.layoutID,
                        name: layoutDTO.name,
                        lengthMeters: layoutDTO.lengthMeters,
                        sortOrder: layoutDTO.sortOrder
                    )
                    modelContext.insert(layout)
                    if !circuit.layouts.contains(where: { $0.id == layout.id }) {
                        circuit.layouts.append(layout)
                    }
                }
            }
        }
    }

    nonisolated private static func validateRelativeMediaPath(
        _ raw: String,
        rawForError: String
    ) throws -> String {
        guard !raw.isEmpty,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !raw.hasPrefix("/"),
              !raw.hasSuffix("/"),
              !raw.contains("\\"),
              !raw.contains("\0")
        else {
            throw BackupManagerError.unsafeMediaPath(rawForError)
        }

        let segments = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard !segments.isEmpty else {
            throw BackupManagerError.unsafeMediaPath(rawForError)
        }
        for segment in segments {
            if segment.isEmpty || segment == "." || segment == ".." {
                throw BackupManagerError.unsafeMediaPath(rawForError)
            }
        }
        return segments.map(String.init).joined(separator: "/")
    }

    nonisolated private static func defaultTemporaryArchiveURL(for date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let timestamp = formatter.string(from: date)
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("Overstint-Backup-\(timestamp).zip", isDirectory: false)
    }
}
