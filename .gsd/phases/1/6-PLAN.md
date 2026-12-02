---
phase: 1
plan: 6
wave: 3
depends_on:
  - "2"
  - "3"
  - "4"
files_modified:
  - Sources/Domain/BureaucracyEngine.swift
  - Sources/Domain/TrackEngine.swift
  - Sources/Domain/PresetFactory.swift
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "BureaucracyEngine calculates the 4+2y Italian end-of-month inspection rule, insurance pause/resume extension, warranty date+counter verification, and suppresses road defaults for .trackOnly"
    - "TrackEngine enforces idempotent track wear multiplier bonus Delta_u_extra = k_track * (m - 1), increments tire heat cycles per session, and generates localized Setup Diffs vs Road Baseline"
    - "PresetFactory builds localized (en/it) maintenance component presets, Road Baseline setup, and Track Ready / Back to Road checklists with Nm torque specs"
  artifacts:
    - "Sources/Domain/BureaucracyEngine.swift"
    - "Sources/Domain/TrackEngine.swift"
    - "Sources/Domain/PresetFactory.swift"
  key_links:
    - "PresetFactory and TrackEngine resolve all user-facing names, diff labels, and checklist items via L10n and Localizable.xcstrings keys"
    - "All three engines expose pure Sendable value structs plus @Model convenience adapters"
---

# Plan 1.6: BureaucracyEngine, TrackEngine & Bilingual PresetFactory

<objective>
Implement the remaining pure-Swift domain engines: `BureaucracyEngine`, `TrackEngine`, and `PresetFactory`.

Purpose: Deliver Italian 4+2y inspection & insurance pause/warranty logic (REQ-08), idempotent track wear multipliers/heat cycles/Setup Diffs (REQ-10), and bilingual vehicle presets (REQ-09).
Output: `Sources/Domain/BureaucracyEngine.swift`, `Sources/Domain/TrackEngine.swift`, `Sources/Domain/PresetFactory.swift`.
</objective>

<context>
Load these files for context:
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- Sources/App/LocalizationHelper.swift
- Sources/Models/Enums.swift
- Sources/Models/Vehicle.swift
- Sources/Models/MaintenanceComponent.swift
- Sources/Models/DocumentDeadline.swift
- Sources/Models/TrackDay.swift
- Sources/Models/TrackSession.swift
- Sources/Models/VehicleSetup.swift
- Sources/Models/TrackChecklist.swift
</context>

<tasks>

<task type="auto">
  <name>Implement pure-Swift BureaucracyEngine.swift</name>
  <files>
    Sources/Domain/BureaucracyEngine.swift
  </files>
  <action>
    Create `Sources/Domain/BureaucracyEngine.swift` as a stateless `enum BureaucracyEngine: Sendable`:
    1. **Road bureaucracy suppression for `.trackOnly`**:
       - `static func shouldGenerateRoadDeadlines(for mode: TrackUsageMode) -> Bool` (`mode != .trackOnly`).
       - `struct DeadlineDraft: Sendable, Hashable` (`kind`, `title`, `expiryDate`, `recurrenceMonths`, `notifyDaysBefore`).
       - `static func defaultRoadDeadlineDrafts(registrationDate: Date?, trackUsageMode: TrackUsageMode, referenceDate: Date = .now, language: AppLanguage? = nil, bundle: Bundle = .main, calendar: Calendar = .current) -> [DeadlineDraft]`:
         Returns `[]` if `trackUsageMode == .trackOnly`. Otherwise includes localized inspection draft (if `registrationDate != nil`) using `suggestedNextInspectionDate`, plus optional insurance/road tax drafts if requested or helper constructors.
    2. **Italian 4+2y Inspection Rule**:
       - `static func endOfMonth(for date: Date, calendar: Calendar = .current) -> Date` (last calendar day of `date`'s month, handling leap-year February accurately).
       - `static func firstInspectionDate(registrationDate: Date, calendar: Calendar = .current) -> Date` (adds 4 years, returns `endOfMonth`).
       - `static func nextRenewalInspectionDate(from previousInspectionDate: Date, recurrenceMonths: Int = 24, calendar: Calendar = .current) -> Date` (adds `recurrenceMonths`, returns `endOfMonth`).
       - `static func suggestedNextInspectionDate(registrationDate: Date, referenceDate: Date = .now, calendar: Calendar = .current) -> Date` (starts at `firstInspectionDate`; while `calendar.startOfDay(for: candidate) < calendar.startOfDay(for: referenceDate)`, advances by +24 months end-of-month).
    3. **Insurance Pause / Resume**:
       - `struct PolicyResumeProposal: Sendable, Hashable`: `suspendedDays: Int`, `proposedExpiryDate: Date`, `newTotalSuspendedDays: Int`.
       - `static func proposePolicyResume(currentExpiryDate: Date, suspendedAt: Date, resumeDate: Date, previousTotalSuspendedDays: Int, calendar: Calendar = .current) -> PolicyResumeProposal`:
         Computes `suspendedDays = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: suspendedAt), to: calendar.startOfDay(for: resumeDate)).day ?? 0)`, adds `suspendedDays` to `currentExpiryDate`, and increments `previousTotalSuspendedDays + suspendedDays`.
       - Model adapters: `pausePolicy(deadline: DocumentDeadline, at suspendedAt: Date)` (only mutates if `!deadline.isSuspended`, setting `isSuspended = true` and `suspendedAt = suspendedAt`), `resumePolicy(deadline: DocumentDeadline, at resumeDate: Date, customExpiryDate: Date? = nil, calendar: Calendar = .current) -> PolicyResumeProposal?`.
    4. **Warranty Coverage Verification**:
       - `struct WarrantySnapshot: Sendable, Hashable`: `kind: DeadlineKind`, `expiryDate: Date`, `counterLimit: Double?`.
       - `struct WarrantyStatus: Sendable, Hashable`: `isCovered: Bool`, `expiredByDate: Bool`, `expiredByUsage: Bool`, `daysRemaining: Int?`, `usageRemaining: Double?`.
       - `static func evaluateWarranty(expiryDate: Date, counterLimit: Double?, currentCounter: Double, referenceDate: Date = .now, calendar: Calendar = .current) -> WarrantyStatus`:
         Checks `calendar.startOfDay(for: referenceDate) <= calendar.startOfDay(for: expiryDate)` AND (`counterLimit == nil || currentCounter <= counterLimit!`).
       - `static func hasActiveWarranty(snapshots: [WarrantySnapshot], currentCounter: Double, referenceDate: Date = .now, calendar: Calendar = .current) -> Bool` (filters `.warrantyManufacturer`, `.warrantyExtended`).

    AVOID: Returning road bureaucracy deadlines when `trackUsageMode == .trackOnly` or using fixed `365 * 4` day arithmetic instead of `Calendar` end-of-month rules (which breaks on leap years).
  </action>
  <verify>
    powershell -NoProfile -Command "$b = Get-Content Sources/Domain/BureaucracyEngine.swift -Raw; foreach ($sym in @('enum BureaucracyEngine','firstInspectionDate','proposePolicyResume','evaluateWarranty','shouldGenerateRoadDeadlines')) { if ($b -notmatch $sym) { throw \"Missing $sym\" } }; Write-Host 'Plan 1.6 Task 1 OK'"
  </verify>
  <done>
    `BureaucracyEngine.swift` implements 4+2y end-of-month inspection scheduling, `.trackOnly` suppression, insurance pause/resume extension, and warranty date+counter validation.
  </done>
</task>

<task type="auto">
  <name>Implement pure-Swift TrackEngine.swift (multipliers, heat cycles & Setup Diff)</name>
  <files>
    Sources/Domain/TrackEngine.swift
  </files>
  <action>
    Create `Sources/Domain/TrackEngine.swift` as a stateless `enum TrackEngine: Sendable`:
    1. **Track Wear Multiplier (Idempotent)**:
       - `static func extraTrackWear(trackUsageAmount: Double, multiplier: Double, isActive: Bool, isPaused: Bool, trackUsageMode: TrackUsageMode) -> Double`:
         Returns `0` if `trackUsageMode == .roadOnly`, `!isActive`, `isPaused`, `trackUsageAmount <= 0`, or `multiplier <= 1.0`; otherwise `trackUsageAmount * (multiplier - 1.0)`.
       - `static func applyTrackDay(_ trackDay: TrackDay, to vehicle: Vehicle)` (model adapter):
         - Guard `vehicle.trackUsageMode != .roadOnly`.
         - Always safe idempotency guard: `guard !trackDay.multiplierApplied else { return }`.
         - If `trackDay.trackUsageAmount > 0`:
           - Updates `vehicle.currentCounter += trackDay.trackUsageAmount` and creates/appends `OdometerLog(vehicle: vehicle, value: vehicle.currentCounter, recordedAt: trackDay.date, source: .trackDay, note: trackDay.circuitName)`.
           - Loops over `vehicle.components` and adds `extraTrackWear(...)` to `component.trackWearBonusUsage`.
         - Marks `trackDay.multiplierApplied = true`.
    2. **Tire Heat Cycles**:
       - `static func isTireComponentCategory(_ category: ComponentCategory) -> Bool` (`[.tiresFront, .tiresRear, .tireSetSummer, .tireSetWinter].contains(category)`).
       - `static func applyHeatCycleIfNeeded(countedAsHeatCycle: Bool, to components: [MaintenanceComponent])`:
         - If `countedAsHeatCycle`, increments `currentHeatCycles += 1` on each component where `isActive && !isPaused && (isTireComponentCategory(category) || maxHeatCycles != nil)`.
    3. **Setup Diff vs Road Baseline**:
       - `enum PressureUnitPreference: String, Sendable, CaseIterable { case bar, psi }`
       - `struct SetupSnapshot: Sendable, Hashable` mirroring every tunable field of `VehicleSetup` (with `init(setup: VehicleSetup)`).
       - `struct SetupDiffItem: Sendable, Hashable, Identifiable`: `id: String` (field key), `label: String`, `formattedSummary: String`, `baselineDisplay: String`, `targetDisplay: String`.
       - `static func computeSetupDiff(target: SetupSnapshot, baseline: SetupSnapshot, pressureUnit: PressureUnitPreference = .bar, language: AppLanguage? = nil, bundle: Bundle = .main) -> [SetupDiffItem]`:
         - Compares all 16 suspension, target pressure, gearing (`frontSprocketTeeth / rearSprocketTeeth`), and electronics fields between `target` and `baseline`.
         - Emits an item ONLY when `target` value differs from `baseline` value.
         - Formats numeric deltas with explicit `+` / `-` sign (`+2`, `-4`) when both values exist (e.g., `"Fork Compression: -4 clicks"` / `"Forcella Compressione: -4 click"`), and clean `A → B` transitions when strings or optional additions/removals differ.
         - Uses `L10n` (`track.diff.*` and `unit.*`) so diffs render in either `"en"` or `"it"`.

    AVOID: Re-applying `trackWearBonusUsage` if `multiplierApplied == true`, altering `vehicle.currentCounter` by the multiplied amount instead of actual `trackUsageAmount`, or mutating paused/inactive components.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Sources/Domain/TrackEngine.swift -Raw; foreach ($sym in @('enum TrackEngine','extraTrackWear','applyTrackDay','applyHeatCycleIfNeeded','struct SetupSnapshot','struct SetupDiffItem','computeSetupDiff')) { if ($t -notmatch $sym) { throw \"Missing $sym\" } }; Write-Host 'Plan 1.6 Task 2 OK'"
  </verify>
  <done>
    `TrackEngine.swift` implements idempotent track multiplier application, heat-cycle increments, and localized bilingual Setup Diff calculation.
  </done>
</task>

<task type="auto">
  <name>Implement bilingual PresetFactory.swift</name>
  <files>
    Sources/Domain/PresetFactory.swift
  </files>
  <action>
    Create `Sources/Domain/PresetFactory.swift` as a stateless `enum PresetFactory: Sendable`:
    1. Pure `Sendable` blueprint structs:
       - `struct ComponentPreset: Sendable, Hashable` (category, localizedName, triggerMode, usageInterval, timeIntervalMonths, isPaused, trackWearMultiplier, maxHeatCycles, usesTireWarmers, warningThresholdPct)
       - `struct ChecklistItemPreset: Sendable, Hashable` (localizedTitle, torqueSpecNm, sortOrder)
       - `struct ChecklistPreset: Sendable, Hashable` (localizedTitle, phase, items)
       - `struct SetupPreset: Sendable, Hashable` (localizedName, isRoadBaseline)
       - `struct VehiclePresetBundle: Sendable, Hashable` (`components: [ComponentPreset]`, `roadBaselineSetup: SetupPreset?`, `checklists: [ChecklistPreset]`)
    2. `static func makePresets(vehicleType: VehicleType, trackUsageMode: TrackUsageMode, usageUnit: UsageUnit, language: AppLanguage? = nil, bundle: Bundle = .main) -> VehiclePresetBundle`:
       - Generates tailored component sets for:
         - `.car` (includes summer + initially paused winter tire sets for `.roadOnly`/`.mixedRoadAndTrack`, oil, front/rear pads, brake fluid, battery; adapts to `.trackOnly` if chosen).
         - `.motorcycle` (oil, chain drive, front/rear pads, front/rear tires, brake fluid; applies track multipliers e.g. `4.0` oil/pads, `6.0` tires + `maxHeatCycles` for `.mixedRoadAndTrack`; switches to engine-hour / slick heat-cycle intervals for `.trackOnly`).
         - `.scooter` (oil, CVT/timing belt, front/rear pads, front/rear tires, brake fluid).
         - `.other` (oil/service, brake pads, tires, battery).
       - Scales distance intervals appropriately when `usageUnit == .miles` (e.g., `15,000 km -> 10,000 mi`) and switches to hour-based intervals when `usageUnit == .hours`!
       - When `trackUsageMode != .roadOnly`, generates `roadBaselineSetup` (`preset.setup.road_baseline`, `isRoadBaseline: true`) and two `TrackChecklist` presets: `.preTrack` (`preset.checklist.track_ready.title`) and `.postTrack` (`preset.checklist.back_to_road.title`) with localized items and `torqueSpecNm` strings (e.g. `"63 Nm"`, `"100 Nm"`, `"25 Nm"`).
    3. Model instantiation helper `static func populateVehicle(_ vehicle: Vehicle, language: AppLanguage? = nil, bundle: Bundle = .main, referenceDate: Date = .now)` creating `MaintenanceComponent`, `VehicleSetup`, `TrackChecklist`/`ChecklistItem` models and setting `vehicle.activeSetupID = baseline.id`.

    AVOID: Hardcoding English or Italian text inside `PresetFactory.swift`; every component title, setup name, and checklist item MUST resolve through `L10n.string(...)`.
  </action>
  <verify>
    powershell -NoProfile -Command "$pf = Get-Content Sources/Domain/PresetFactory.swift -Raw; foreach ($sym in @('enum PresetFactory','struct ComponentPreset','struct VehiclePresetBundle','static func makePresets','static func populateVehicle')) { if ($pf -notmatch $sym) { throw \"Missing $sym\" } }; Write-Host 'Plan 1.6 Task 3 OK'"
  </verify>
  <done>
    `PresetFactory.swift` builds localized bilingual presets tailored to `VehicleType`, `TrackUsageMode`, and `UsageUnit` with Road Baseline setups and Nm checklists for track-capable vehicles.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1` passes cleanly.
- [ ] All three domain engines are stateless `Sendable` enums with pure `Sendable` interfaces and zero hardcoded UI strings.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
