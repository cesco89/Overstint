---
phase: 1
plan: 3
wave: 2
depends_on:
  - "1"
files_modified:
  - Sources/Models/Enums.swift
  - Sources/Models/Vehicle.swift
  - Sources/Models/OdometerLog.swift
  - Sources/Models/MaintenanceComponent.swift
  - Sources/Models/DocumentDeadline.swift
  - Sources/Models/MediaAttachment.swift
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "All core enums implement String, Codable, CaseIterable, Sendable, Hashable"
    - "Vehicle includes seasonal storage tracking (isInSeasonalStorage, seasonalStorageStartedAt, seasonalStorageIntervals) and cascade delete relationships"
    - "MaintenanceComponent models dual triggers, pause accumulator, track wear multiplier/bonus, and tire heat cycles"
    - "DocumentDeadline models bureaucracy kinds, counter limits, and insurance policy suspension fields"
  artifacts:
    - "Sources/Models/Enums.swift"
    - "Sources/Models/Vehicle.swift"
    - "Sources/Models/OdometerLog.swift"
    - "Sources/Models/MaintenanceComponent.swift"
    - "Sources/Models/DocumentDeadline.swift"
    - "Sources/Models/MediaAttachment.swift"
  key_links:
    - "Every child @Model declares an optional parent property matching the @Relationship(deleteRule: .cascade, inverse: ...) on Vehicle"
    - "No @Model class conforms to Sendable or @unchecked Sendable"
---

# Plan 1.3: Domain Enums & Core Garage/Maintenance/Bureaucracy SwiftData Models

<objective>
Implement all shared domain enums plus the core SwiftData `@Model` entities for vehicles (including seasonal storage state), odometer logs, cyclical maintenance components, bureaucracy/warranty deadlines, and media attachments.

Purpose: Establish the persistent data schema (REQ-05) with explicit SwiftData inverse relationships and strict Swift 6 concurrency compliance.
Output: `Enums.swift`, `Vehicle.swift`, `OdometerLog.swift`, `MaintenanceComponent.swift`, `DocumentDeadline.swift`, `MediaAttachment.swift`.
</objective>

<context>
Load these files for context:
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- c:\Users\Francesco\Downloads\piano_d_azione_e_specifica_tecnica_overstint.md
</context>

<tasks>

<task type="auto">
  <name>Create Sources/Models/Enums.swift with all domain enums</name>
  <files>
    Sources/Models/Enums.swift
  </files>
  <action>
    Create `Sources/Models/Enums.swift` containing all domain enumerations conforming to `String, Codable, CaseIterable, Sendable, Hashable`:
    - `VehicleType`: `.car`, `.motorcycle`, `.scooter`, `.other`
    - `TrackUsageMode`: `.roadOnly`, `.mixedRoadAndTrack`, `.trackOnly`
    - `UsageUnit`: `.kilometers`, `.miles`, `.hours`, `.cycles`
    - `VehicleVisualStyle`: `.cutoutPhoto`, `.illustratedAI`, `.silhouette`
    - `SilhouetteCategory`: `.sedan`, `.hatchback`, `.suv`, `.wagon`, `.sportCar`, `.nakedMoto`, `.touringMoto`, `.sportMoto`, `.scooter`, `.generic`
    - `CounterLogSource`: `.manual`, `.serviceLog`, `.trackDay`
    - `ComponentCategory`: `.serviceTagliando`, `.brakePadsFront`, `.brakePadsRear`, `.tiresFront`, `.tiresRear`, `.tireSetSummer`, `.tireSetWinter`, `.chainDrive`, `.brakeFluid`, `.suspensionFork`, `.suspensionShock`, `.valveClearance`, `.clutch`, `.battery`, `.sparkPlugs`, `.timingBelt`, `.custom`
    - `TriggerMode`: `.usageOnly`, `.timeOnly`, `.bothFirstWins`
    - `TireWearSide`: `.left`, `.right`, `.balanced`
    - `WearStatus`: `.paused`, `.ok`, `.warning`, `.overdue`
    - `WearTriggerType`: `.usage`, `.time`, `.heatCycles`
    - `DeadlineKind`: `.revisione`, `.assicurazione`, `.bollo`, `.warrantyManufacturer`, `.warrantyExtended`, `.custom`
    - `ServiceCategory`: `.ordinary`, `.unexpectedRepair`, `.warranty`
    - `PerformerType`: `.diy`, `.workshop`, `.authorizedDealer`
    - `WarrantyClaimType`: `.legalManufacturer`, `.extended`, `.officialRecall`
    - `TrackWeather`: `.sunny`, `.cloudy`, `.damp`, `.wet`
    - `ChecklistPhase`: `.preTrack`, `.postTrack`

    Also add `localizationKey: String` computed properties on user-displayable enums mapping directly to keys defined in `Resources/Localizable.xcstrings` (`enum.*`, `unit.*`).

    AVOID: Hardcoding single-language English or Italian display labels inside `Enums.swift`; expose `localizationKey` only so UI and engines localize cleanly via `L10n`.
  </action>
  <verify>
    powershell -NoProfile -Command "$c = Get-Content Sources/Models/Enums.swift -Raw; foreach ($e in @('enum VehicleType','enum TrackUsageMode','enum UsageUnit','enum ComponentCategory','enum TriggerMode','enum WearStatus','enum DeadlineKind','enum ServiceCategory','enum TrackWeather','enum ChecklistPhase')) { if ($c -notmatch $e) { throw \"Missing $e\" } }; Write-Host 'Plan 1.3 Task 1 OK'"
  </verify>
  <done>
    All 17 domain enums exist in `Enums.swift`, conform to `String, Codable, CaseIterable, Sendable, Hashable`, and expose localization keys.
  </done>
</task>

<task type="auto">
  <name>Create Vehicle.swift (with seasonal storage) and OdometerLog.swift</name>
  <files>
    Sources/Models/Vehicle.swift
    Sources/Models/OdometerLog.swift
  </files>
  <action>
    1. In `Sources/Models/Vehicle.swift`:
       - Define `struct SeasonalStorageInterval: Codable, Sendable, Hashable, Identifiable` with `id: UUID`, `startDate: Date`, `endDate: Date?` (plus helper `durationOverlap(from:to:)` or stored bounds).
       - Define `@Model final class Vehicle`:
         - `id: UUID`
         - `name: String`, `type: VehicleType`, `trackUsageMode: TrackUsageMode`
         - `brand: String`, `model: String`, `year: Int`
         - `licensePlate: String?`, `vin: String?`, `registrationDate: Date?`
         - `usageUnit: UsageUnit`, `currentCounter: Double`
         - `accentHexColor: String`, `visualStyle: VehicleVisualStyle`, `silhouetteCategory: SilhouetteCategory`
         - `heroImagePath: String?`, `activeSetupID: UUID?`, `technicalNotes: String`
         - Seasonal storage state: `isInSeasonalStorage: Bool = false`, `seasonalStorageStartedAt: Date? = nil`, `seasonalStorageIntervals: [SeasonalStorageInterval] = []`
         - `createdAt: Date`
         - Cascade `@Relationship` properties with explicit `inverse:` keypaths:
           - `odometerLogs: [OdometerLog] = []` (`inverse: \OdometerLog.vehicle`)
           - `components: [MaintenanceComponent] = []` (`inverse: \MaintenanceComponent.vehicle`)
           - `deadlines: [DocumentDeadline] = []` (`inverse: \DocumentDeadline.vehicle`)
           - `serviceLogs: [ServiceLog] = []` (`inverse: \ServiceLog.vehicle`)
           - `trackDays: [TrackDay] = []` (`inverse: \TrackDay.vehicle`)
           - `setups: [VehicleSetup] = []` (`inverse: \VehicleSetup.vehicle`)
           - `checklists: [TrackChecklist] = []` (`inverse: \TrackChecklist.vehicle`)
           - `attachments: [MediaAttachment] = []` (`inverse: \MediaAttachment.vehicle`)
         - Full designated `init(...)` with sensible defaults.

    2. In `Sources/Models/OdometerLog.swift`:
       - Define `@Model final class OdometerLog`:
         - `id: UUID`, `vehicle: Vehicle?`, `value: Double`, `recordedAt: Date`, `source: CounterLogSource`, `note: String?`.

    AVOID: Adding `Sendable` or `@unchecked Sendable` to `@Model` classes or omitting optional back-references on child models, because SwiftData `@Model` classes are mutable reference types and Swift 6 strict concurrency / SwiftData runtime faults require non-Sendable `@Model` classes with explicit inverses.
  </action>
  <verify>
    powershell -NoProfile -Command "$v = Get-Content Sources/Models/Vehicle.swift -Raw; $o = Get-Content Sources/Models/OdometerLog.swift -Raw; if ($v -notmatch 'struct SeasonalStorageInterval' -or $v -notmatch 'isInSeasonalStorage' -or $v -match 'Sendable.*class Vehicle') { throw 'Invalid Vehicle.swift' }; if ($o -notmatch '@Model final class OdometerLog') { throw 'Invalid OdometerLog.swift' }; Write-Host 'Plan 1.3 Task 2 OK'"
  </verify>
  <done>
    `Vehicle.swift` and `OdometerLog.swift` implement all required attributes, seasonal storage intervals, and cascade relationship inverses without marking `@Model` classes `Sendable`.
  </done>
</task>

<task type="auto">
  <name>Create MaintenanceComponent.swift, DocumentDeadline.swift, and MediaAttachment.swift</name>
  <files>
    Sources/Models/MaintenanceComponent.swift
    Sources/Models/DocumentDeadline.swift
    Sources/Models/MediaAttachment.swift
  </files>
  <action>
    1. `Sources/Models/MaintenanceComponent.swift`:
       - `@Model final class MaintenanceComponent` with all fields from spec Section 4.3:
         - `id: UUID`, `vehicle: Vehicle?`, `name: String`, `category: ComponentCategory`, `triggerMode: TriggerMode`
         - `usageInterval: Double?`, `timeIntervalMonths: Int?`
         - `lastResetCounter: Double`, `lastResetDate: Date`
         - Pause fields: `isPaused: Bool`, `accumulatedUsageBeforePause: Double`
         - Track & tire heat-cycle fields: `trackWearMultiplier: Double`, `trackWearBonusUsage: Double`, `maxHeatCycles: Int?`, `currentHeatCycles: Int`, `tireCompound: String?`, `usesTireWarmers: Bool`, `dominantWearSide: TireWearSide?`
         - Metadata: `warningThresholdPct: Double`, `partNumber: String?`, `technicalSpec: String?`, `purchaseURL: String?`, `isActive: Bool`
         - Full designated `init(...)` with safe defaults (`isPaused: false`, `accumulatedUsageBeforePause: 0`, `trackWearMultiplier: 1.0`, `trackWearBonusUsage: 0`, `currentHeatCycles: 0`, `usesTireWarmers: false`, `warningThresholdPct: 0.85`, `isActive: true`).

    2. `Sources/Models/DocumentDeadline.swift`:
       - `@Model final class DocumentDeadline` with all fields from spec Section 4.4:
         - `id: UUID`, `vehicle: Vehicle?`, `kind: DeadlineKind`, `title: String`, `expiryDate: Date`
         - `counterLimit: Double?`, `recurrenceMonths: Int?`, `estimatedCost: Double?`
         - Policy suspension: `isSuspended: Bool`, `suspendedAt: Date?`, `totalSuspendedDays: Int`
         - `policyOrContractNumber: String?`, `providerName: String?`, `notifyDaysBefore: [Int]`, `notes: String?`
         - Full designated `init(...)` (`isSuspended: false`, `totalSuspendedDays: 0`, `notifyDaysBefore: [30, 7]`).

    3. `Sources/Models/MediaAttachment.swift`:
       - `@Model final class MediaAttachment`:
         - `id: UUID`, `relativePath: String`, `caption: String?`, `createdAt: Date`
         - Optional inverse back-references: `vehicle: Vehicle?`, `serviceLog: ServiceLog?`, `trackSession: TrackSession?`
         - Full designated `init(...)`.

    AVOID: Using `@Attribute(.unique)` on `id` properties in SwiftData models because backup/restore replacement later is cleaner with standard UUID properties, and avoid non-optional parent properties (`var vehicle: Vehicle`) which crash SwiftData inverse initialization.
  </action>
  <verify>
    powershell -NoProfile -Command "foreach ($pair in @(@('Sources/Models/MaintenanceComponent.swift','trackWearBonusUsage'),@('Sources/Models/DocumentDeadline.swift','totalSuspendedDays'),@('Sources/Models/MediaAttachment.swift','relativePath'))) { $c = Get-Content $pair[0] -Raw; if ($c -notmatch $pair[1]) { throw \"Missing $($pair[1]) in $($pair[0])\" } }; Write-Host 'Plan 1.3 Task 3 OK'"
  </verify>
  <done>
    `MaintenanceComponent.swift`, `DocumentDeadline.swift`, and `MediaAttachment.swift` implement all required fields, defaults, and optional parent relationships.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] All 6 Swift files exist under `Sources/Models/`, contain zero `Sendable` conformances on `@Model` classes, and define complete designated initializers.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
