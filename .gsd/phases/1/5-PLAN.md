---
phase: 1
plan: 5
wave: 3
depends_on:
  - "2"
  - "3"
  - "4"
files_modified:
  - Sources/App/AppRouter.swift
  - Sources/App/OverstintApp.swift
  - Sources/Domain/WearEngine.swift
  - Sources/Domain/ProjectionEngine.swift
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "OverstintApp configures SwiftData ModelContainer with all 11 @Model types and renders a native 4-tab Liquid Glass TabView using Localizable.xcstrings keys"
    - "WearEngine computes effective weighted usage delta u (respecting pause and trackWearBonusUsage), U, T, C percentages, dominant trigger, and traffic-light status as pure Sendable functions"
    - "ProjectionEngine calculates daily velocity over a 180-day moving window excluding vehicle seasonal storage intervals and enforces >= 2 logs spanning >= 7 active days"
  artifacts:
    - "Sources/App/AppRouter.swift"
    - "Sources/App/OverstintApp.swift"
    - "Sources/Domain/WearEngine.swift"
    - "Sources/Domain/ProjectionEngine.swift"
  key_links:
    - "OverstintApp registers all 11 SwiftData models created in Plans 1.3 and 1.4 and injects AppRouter"
    - "WearEngine and ProjectionEngine accept Sendable value snapshots and provide non-isolated @Model adapters"
---

# Plan 1.5: App Shell (`OverstintApp`, `AppRouter`) & Wear/Projection Engines

<objective>
Wire the root SwiftUI + SwiftData entry point (`OverstintApp`, `AppRouter`) with its 4-tab Liquid Glass skeleton and implement the pure-Swift `WearEngine` and `ProjectionEngine`.

Purpose: Establish the executable app shell and deliver mathematically sound wear tracking (REQ-06) and moving-average projections excluding seasonal storage (REQ-07).
Output: `AppRouter.swift`, `OverstintApp.swift`, `WearEngine.swift`, `ProjectionEngine.swift`.
</objective>

<context>
Load these files for context:
- .gsd/SPEC.md
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- Sources/App/LocalizationHelper.swift
- Sources/Models/Enums.swift
- Sources/Models/Vehicle.swift
- Sources/Models/OdometerLog.swift
- Sources/Models/MaintenanceComponent.swift
</context>

<tasks>

<task type="auto">
  <name>Create AppRouter.swift and OverstintApp.swift (4-tab Liquid Glass TabView + SwiftData schema)</name>
  <files>
    Sources/App/AppRouter.swift
    Sources/App/OverstintApp.swift
  </files>
  <action>
    1. `Sources/App/AppRouter.swift`:
       - `@MainActor @Observable final class AppRouter`
       - `enum AppTab: String, CaseIterable, Sendable, Hashable { case dashboard, garage, analytics, settings }`
       - Observable navigation state: `var selectedTab: AppTab = .dashboard`, `var selectedVehicleID: UUID?`, `var isShowingAddVehicle = false`, `var isShowingQuickOdometer = false`, `var isShowingAddServiceLog = false`.

    2. `Sources/App/OverstintApp.swift`:
       - `@main struct OverstintApp: App`
       - Create `sharedModelContainer: ModelContainer` registering all 11 `@Model` types:
         `Vehicle.self`, `OdometerLog.self`, `MaintenanceComponent.self`, `DocumentDeadline.self`, `ServiceLog.self`, `TrackDay.self`, `TrackSession.self`, `VehicleSetup.self`, `TrackChecklist.self`, `ChecklistItem.self`, `MediaAttachment.self`.
       - Hold `@State private var router = AppRouter()`.
       - Render native iOS 26 `TabView(selection: $router.selectedTab)` with 4 `Tab(...)` items (`tab.dashboard`, `tab.garage`, `tab.analytics`, `tab.settings`), each wrapping a `NavigationStack` and clean localized `ContentUnavailableView` placeholder (`placeholder.*.title` / `placeholder.*.subtitle` resolved via `L10n.string(...)` or `LocalizedStringKey`).
       - Attach `.modelContainer(sharedModelContainer)` and `.environment(router)` on the `WindowGroup` root view.

    AVOID: Leaving any hardcoded English/Italian string literal in `OverstintApp.swift`, adding `WidgetKit` / extensions, or making `OverstintApp` `@MainActor` inconsistently (`App` protocol body is `@MainActor` already in SwiftUI, while `AppRouter` is explicitly `@MainActor`).
  </action>
  <verify>
    powershell -NoProfile -Command "$r = Get-Content Sources/App/AppRouter.swift -Raw; $a = Get-Content Sources/App/OverstintApp.swift -Raw; if ($r -notmatch '@MainActor' -or $r -notmatch '@Observable') { throw 'Invalid AppRouter' }; foreach ($m in @('Vehicle.self','OdometerLog.self','MaintenanceComponent.self','DocumentDeadline.self','ServiceLog.self','TrackDay.self','TrackSession.self','VehicleSetup.self','TrackChecklist.self','ChecklistItem.self','MediaAttachment.self')) { if ($a -notmatch [regex]::Escape($m)) { throw \"Missing $m in ModelContainer\" } }; Write-Host 'Plan 1.5 Task 1 OK'"
  </verify>
  <done>
    `AppRouter.swift` and `OverstintApp.swift` register all 11 SwiftData models and present a 100% localized 4-tab Liquid Glass `TabView`.
  </done>
</task>

<task type="auto">
  <name>Implement pure-Swift WearEngine.swift</name>
  <files>
    Sources/Domain/WearEngine.swift
  </files>
  <action>
    Create `Sources/Domain/WearEngine.swift` as a stateless `enum WearEngine: Sendable` with immutable `Sendable` value types and pure functions:
    1. `struct WearInput: Sendable, Hashable`:
       - `currentVehicleCounter: Double`
       - `lastResetCounter: Double`
       - `lastResetDate: Date`
       - `triggerMode: TriggerMode`
       - `usageInterval: Double?`
       - `timeIntervalMonths: Int?`
       - `isPaused: Bool`
       - `accumulatedUsageBeforePause: Double`
       - `trackWearBonusUsage: Double`
       - `maxHeatCycles: Int?`
       - `currentHeatCycles: Int`
       - `warningThresholdPct: Double`
       - `usageUnit: UsageUnit`
    2. `struct WearEvaluation: Sendable, Hashable`:
       - `effectiveUsage: Double` ($\Delta u$)
       - `usageProgress: Double?` ($U$)
       - `timeProgress: Double?` ($T$)
       - `heatCycleProgress: Double?` ($C$)
       - `criticalIndex: Double` ($\max$ of enabled constraints; `0` if none)
       - `dominantTrigger: WearTriggerType?`
       - `status: WearStatus`
       - `remainingUsage: Double?`
       - `remainingDays: Int?`
       - `timeDueDate: Date?`
       - `remainingHeatCycles: Int?`
       - Localized summary helper `dominantTriggerSummary(language: AppLanguage? = nil, bundle: Bundle = .main) -> String?` (resolving `wear.trigger.*` via `L10n`).
    3. Exact calculation rules (`evaluate(_ input: WearInput, referenceDate: Date = .now, calendar: Calendar = .current) -> WearEvaluation`):
       - If `input.isPaused`: `effectiveUsage = max(0, input.accumulatedUsageBeforePause) + max(0, input.trackWearBonusUsage)`.
       - Else: `effectiveUsage = max(0, input.accumulatedUsageBeforePause) + max(0, input.currentVehicleCounter - input.lastResetCounter) + max(0, input.trackWearBonusUsage)`.
       - `U`: when `input.triggerMode != .timeOnly`, `let interval = input.usageInterval, interval > 0`: `U = effectiveUsage / interval`, `remainingUsage = max(0, interval - effectiveUsage)`.
       - `T`: when `input.triggerMode != .usageOnly`, `let months = input.timeIntervalMonths, months > 0`:
         - `dueDate = calendar.date(byAdding: .month, value: months, to: input.lastResetDate) ?? input.lastResetDate`
         - `totalSeconds = max(86_400, dueDate.timeIntervalSince(input.lastResetDate))`
         - `elapsedSeconds = max(0, referenceDate.timeIntervalSince(input.lastResetDate))`
         - `T = elapsedSeconds / totalSeconds`
         - `remainingDays = calendar.dateComponents([.day], from: calendar.startOfDay(for: referenceDate), to: calendar.startOfDay(for: dueDate)).day`
       - `C`: when `let maxCycles = input.maxHeatCycles, maxCycles > 0`:
         - `C = Double(max(0, input.currentHeatCycles)) / Double(maxCycles)`
         - `remainingHeatCycles = max(0, maxCycles - max(0, input.currentHeatCycles))`
       - Choose `dominantTrigger` & `criticalIndex` as the maximum among available `(U, .usage)`, `(T, .time)`, `(C, .heatCycles)`.
       - Status: `.paused` if `input.isPaused`, else `.overdue` if `criticalIndex >= 1.0`, else `.warning` if `criticalIndex >= input.warningThresholdPct`, else `.ok`.
    4. Model adapters & pause/resume/reset helpers:
       - `evaluate(component: MaintenanceComponent, currentCounter: Double, usageUnit: UsageUnit, referenceDate: Date = .now, calendar: Calendar = .current) -> WearEvaluation`
       - `pause(component: MaintenanceComponent, currentCounter: Double)` (freezes `accumulatedUsageBeforePause += max(0, currentCounter - component.lastResetCounter)`, sets `isPaused = true`)
       - `resume(component: MaintenanceComponent, currentCounter: Double)` (sets `lastResetCounter = currentCounter`, `isPaused = false`)
       - `reset(component: MaintenanceComponent, at counter: Double, date: Date)` (sets `lastResetCounter = counter`, `lastResetDate = date`, `accumulatedUsageBeforePause = 0`, `trackWearBonusUsage = 0`, `currentHeatCycles = 0`).

    AVOID: Division by zero when `usageInterval <= 0`, `timeIntervalMonths <= 0`, or `maxHeatCycles <= 0`, and avoid negative usage deltas if a counter was corrected downward.
  </action>
  <verify>
    powershell -NoProfile -Command "$w = Get-Content Sources/Domain/WearEngine.swift -Raw; foreach ($sym in @('enum WearEngine','struct WearInput','struct WearEvaluation','static func evaluate','static func pause','static func resume','static func reset')) { if ($w -notmatch $sym) { throw \"Missing $sym\" } }; Write-Host 'Plan 1.5 Task 2 OK'"
  </verify>
  <done>
    `WearEngine.swift` implements pure `Sendable` evaluation with dual/heat-cycle triggers, pause/resume freezing, track bonus support, and zero-division guards.
  </done>
</task>

<task type="auto">
  <name>Implement pure-Swift ProjectionEngine.swift (180-day window & seasonal storage exclusion)</name>
  <files>
    Sources/Domain/ProjectionEngine.swift
  </files>
  <action>
    Create `Sources/Domain/ProjectionEngine.swift` as a stateless `enum ProjectionEngine: Sendable`:
    1. `struct OdometerSample: Sendable, Hashable`: `value: Double`, `recordedAt: Date`.
    2. `struct ProjectionInput: Sendable, Hashable`:
       - `samples: [OdometerSample]`
       - `storageIntervals: [SeasonalStorageInterval]`
       - `remainingUsage: Double?`
       - `timeDueDate: Date?`
       - `isComponentPaused: Bool`
       - `isVehicleInSeasonalStorage: Bool`
       - `referenceDate: Date`
       - `windowDays: Int = 180`
       - `minimumActiveDays: Double = 7.0`
       - `minimumSampleCount: Int = 2`
    3. `struct ProjectionResult: Sendable, Hashable`:
       - `dailyVelocity: Double?`
       - `activeDaysInWindow: Double`
       - `sampleCountInWindow: Int`
       - `usageEstimatedDueDate: Date?`
       - `timeDueDate: Date?`
       - `earliestDueDate: Date?`
       - `dominantEstimatedTrigger: WearTriggerType?`
       - `hasReliableVelocity: Bool`
    4. Exact algorithm (`project(_ input: ProjectionInput, calendar: Calendar = .current) -> ProjectionResult`):
       - Compute `windowStart = calendar.date(byAdding: .day, value: -input.windowDays, to: input.referenceDate) ?? input.referenceDate`.
       - Filter `input.samples` within `[windowStart, input.referenceDate]`, sorted ascending by `recordedAt`.
       - Merge overlapping `storageIntervals` (clipping any `endDate == nil` open interval to `input.referenceDate`, ignoring invalid intervals where `end <= start`) into sorted disjoint `[Date, Date]` ranges.
       - If `windowSamples.count >= input.minimumSampleCount`, let `first = windowSamples.first!`, `last = windowSamples.last!`:
         - `totalSpanDays = max(0, last.recordedAt.timeIntervalSince(first.recordedAt) / 86_400.0)`
         - `storageOverlapDays`: sum of `max(0, min(last.recordedAt, intervalEnd) - max(first.recordedAt, intervalStart)) / 86_400.0` over merged storage intervals.
         - `activeDays = max(0, totalSpanDays - storageOverlapDays)`
         - `deltaValue = last.value - first.value`
         - If `activeDays >= input.minimumActiveDays && deltaValue > 0`:
           `dailyVelocity = deltaValue / activeDays`, `hasReliableVelocity = true`.
       - Compute `usageEstimatedDueDate`:
         - Only if `!input.isComponentPaused && !input.isVehicleInSeasonalStorage`, `let velocity = dailyVelocity, velocity > 0`, `let remaining = input.remainingUsage`:
           - If `remaining <= 0`: `usageEstimatedDueDate = input.referenceDate`
           - Else: `usageEstimatedDueDate = input.referenceDate.addingTimeInterval((remaining / velocity) * 86_400.0)`
       - Compute `earliestDueDate` and `dominantEstimatedTrigger`:
         - If `input.isComponentPaused`: both are `nil` (paused components do not have an active due date).
         - Else pick the earlier date between `usageEstimatedDueDate` (`.usage`) and `input.timeDueDate` (`.time`).
    5. Convenience `@Model` adapter `project(vehicle: Vehicle, component: MaintenanceComponent, evaluation: WearEvaluation? = nil, referenceDate: Date = .now, calendar: Calendar = .current) -> ProjectionResult` extracting `[OdometerSample]` + active/historical `SeasonalStorageInterval`s (including an open interval starting at `vehicle.seasonalStorageStartedAt` if `vehicle.isInSeasonalStorage` is true!).

    AVOID: Double-subtracting overlapping seasonal storage intervals or projecting dates when fewer than 2 logs exist or active span `< 7` days.
  </action>
  <verify>
    powershell -NoProfile -Command "$p = Get-Content Sources/Domain/ProjectionEngine.swift -Raw; foreach ($sym in @('enum ProjectionEngine','struct ProjectionInput','struct ProjectionResult','static func project','mergedStorageIntervals|merge')) { if ($p -notmatch $sym) { throw \"Missing $sym\" } }; Write-Host 'Plan 1.5 Task 3 OK'"
  </verify>
  <done>
    `ProjectionEngine.swift` implements 180-day moving velocity, merged seasonal storage interval exclusion, `< 2 logs` / `< 7 active days` guardrails, and earliest due date selection.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1` passes cleanly.
- [ ] `OverstintApp`, `AppRouter`, `WearEngine`, and `ProjectionEngine` are implemented with zero `Sendable` violations.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
