---
phase: 1
plan: 7
wave: 4
depends_on:
  - "5"
  - "6"
files_modified:
  - Tests/WearEngineTests.swift
  - Tests/ProjectionEngineTests.swift
  - Tests/BureaucracyEngineTests.swift
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "WearEngineTests validates usage/time/heat-cycle triggers, dominantTrigger, traffic-light status thresholds, paused freeze, trackWearBonusUsage, and negative/zero guards"
    - "ProjectionEngineTests validates 180-day moving velocity, merged seasonal storage interval exclusion, < 2 logs / < 7 active days guardrails, and earliest due date selection"
    - "BureaucracyEngineTests validates Italian 4+2y end-of-month inspection rules (including leap years), .trackOnly suppression, insurance pause/resume extension, and warranty date+counter bounds"
  artifacts:
    - "Tests/WearEngineTests.swift"
    - "Tests/ProjectionEngineTests.swift"
    - "Tests/BureaucracyEngineTests.swift"
  key_links:
    - "Tests import Testing and @testable import Overstint"
    - "Any test touching SwiftData ModelContainer creates a fresh isStoredInMemoryOnly container on @MainActor"
---

# Plan 1.7: Unit Tests — WearEngine, ProjectionEngine & BureaucracyEngine

<objective>
Create comprehensive Swift Testing suites covering `WearEngine`, `ProjectionEngine`, and `BureaucracyEngine`, including boundary conditions, negative inputs, and in-memory SwiftData adapter tests.

Purpose: Empirically verify mathematical accuracy and edge-case safety of the core maintenance, projection, and bureaucracy engines (REQ-06, REQ-07, REQ-08) in CI.
Output: `Tests/WearEngineTests.swift`, `Tests/ProjectionEngineTests.swift`, `Tests/BureaucracyEngineTests.swift`.
</objective>

<context>
Load these files for context:
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- Sources/Domain/WearEngine.swift
- Sources/Domain/ProjectionEngine.swift
- Sources/Domain/BureaucracyEngine.swift
</context>

<tasks>

<task type="auto">
  <name>Create Tests/WearEngineTests.swift</name>
  <files>
    Tests/WearEngineTests.swift
  </files>
  <action>
    Create `Tests/WearEngineTests.swift` using `import Testing`, `import Foundation`, `import SwiftData`, and `@testable import Overstint`.

    Cover these test cases using `#expect` / `#require`:
    1. Usage-only evaluation: `.ok` below threshold (`0.50`), `.warning` at `0.85` (`warningThresholdPct`), `.overdue` at `1.00` and `1.20`.
    2. Negative counter regression guard: `currentVehicleCounter < lastResetCounter` clamps delta to `0` (`effectiveUsage == 0`).
    3. Zero/nil interval guard: `usageInterval = 0` or `nil`, `timeIntervalMonths = 0`, `maxHeatCycles = 0` produce no `NaN` or `inf` and default safely.
    4. Time-only evaluation: `Calendar` month addition across 12/24 months, overdue beyond `dueDate`, and `referenceDate < lastResetDate` clamping `T` to `0`.
    5. Dual trigger (`.bothFirstWins`): usage dominant case vs time dominant case (`dominantTrigger` switches accurately).
    6. Heat-cycle trigger: `maxHeatCycles = 6`, `currentHeatCycles = 5` yields `C = 5/6` (`0.833...`) and triggers `.overdue` at `6/6` with `.heatCycles` dominant even if road km are low.
    7. Paused state (`isPaused = true`): status is `.paused` even when `U >= 1.0`, `accumulatedUsageBeforePause` stays frozen despite vehicle counter advancing, and `WearEngine.pause` / `resume` / `reset` adapters work cleanly with an in-memory `ModelContainer` on `@MainActor`.
    8. `trackWearBonusUsage` adds to `effectiveUsage` without changing `vehicle.currentCounter`.

    AVOID: Sharing a `ModelContainer` across `@Test` methods, registering only a partial SwiftData `Schema` (which crashes because `Vehicle` declares cascade relationships to all child `@Model` types — always register all 11 `@Model` classes in a per-test `isStoredInMemoryOnly: true` container), or using `XCTAssert*` APIs; use Swift Testing (`@Suite`, `@Test`, `#expect`, `#require`) on `@MainActor`.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Tests/WearEngineTests.swift -Raw; if ($t -notmatch 'import Testing' -or $t -notmatch '@testable import Overstint' -or ([regex]::Matches($t, '@Test')).Count -lt 7) { throw 'Insufficient tests in WearEngineTests.swift' }; Write-Host 'Plan 1.7 Task 1 OK'"
  </verify>
  <done>
    `WearEngineTests.swift` contains >= 7 Swift Testing cases validating positive, boundary, paused, heat-cycle, and negative cases.
  </done>
</task>

<task type="auto">
  <name>Create Tests/ProjectionEngineTests.swift</name>
  <files>
    Tests/ProjectionEngineTests.swift
  </files>
  <action>
    Create `Tests/ProjectionEngineTests.swift` using `import Testing`, `import Foundation`, `import SwiftData`, and `@testable import Overstint`.

    Cover these test cases:
    1. Steady daily usage velocity over 30 active days (`+100 km/day` -> `3,000 km` remaining -> `30 days` until due date).
    2. Insufficient sample count (`0` or `1` log in 180-day window) -> `hasReliableVelocity == false`, `dailyVelocity == nil`, `usageEstimatedDueDate == nil`, while `timeDueDate` still propagates to `earliestDueDate`.
    3. Insufficient active day span (`< 7` active days): both raw `< 7` days (e.g., 4 days) AND hidden `< 7` active days (e.g., 20 calendar days with 15 days of seasonal storage leaving 5 active days) -> `hasReliableVelocity == false`, `dailyVelocity == nil`.
    4. Seasonal storage exclusion: 60 calendar days between logs with 30 days of winter storage -> `activeDays == 30`, velocity doubles vs unpaused span!
    5. Overlapping seasonal storage intervals merged cleanly without double-subtracting days; open interval (`endDate == nil`, `isVehicleInSeasonalStorage == true`) clips cleanly at `referenceDate` and suppresses `usageEstimatedDueDate` while stored.
    6. Zero/negative usage progression (`last.value <= first.value`) -> `usageEstimatedDueDate == nil`.
    7. Logs older than 180 days excluded from the 180-day moving window.
    8. `earliestDueDate` selects whichever arrives sooner between `usageEstimatedDueDate` and `timeDueDate`, and returns `nil` when `isComponentPaused == true`.
    9. `@MainActor` SwiftData adapter test (`ProjectionEngine.project(vehicle:component:...)`) with a fresh per-test in-memory `ModelContainer` registering all 11 `@Model` classes.

    AVOID: Hardcoding timezone-sensitive assertions without a fixed Gregorian `Calendar(identifier: .gregorian)` + UTC `TimeZone(secondsFromGMT: 0)` in date math tests so CI and local tests match deterministically.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Tests/ProjectionEngineTests.swift -Raw; if ($t -notmatch 'import Testing' -or $t -notmatch '@testable import Overstint' -or ([regex]::Matches($t, '@Test')).Count -lt 8) { throw 'Insufficient tests in ProjectionEngineTests.swift' }; Write-Host 'Plan 1.7 Task 2 OK'"
  </verify>
  <done>
    `ProjectionEngineTests.swift` contains >= 8 Swift Testing cases validating 180-day windowing, seasonal storage exclusion, overlapping intervals, insufficient spans, and earliest due selection.
  </done>
</task>

<task type="auto">
  <name>Create Tests/BureaucracyEngineTests.swift</name>
  <files>
    Tests/BureaucracyEngineTests.swift
  </files>
  <action>
    Create `Tests/BureaucracyEngineTests.swift` using `import Testing`, `import Foundation`, `import SwiftData`, and `@testable import Overstint`.

    Cover these test cases:
    1. Italian 4+2y inspection rule:
       - Registration `2022-05-14` -> first inspection `2026-05-31`.
       - Leap year handling: `2020-02-29` -> `2024-02-29`, and `2021-02-10` -> `2025-02-28`.
       - Renewal from `2026-05-31` (+24 months) -> `2028-05-31`; `2024-02-29` (+24 months) -> `2026-02-28`.
       - `suggestedNextInspectionDate` steps forward +2y when vehicle was registered > 4 years ago.
    2. `.trackOnly` profile suppresses road bureaucracy defaults (`defaultRoadDeadlineDrafts` returns empty array).
    3. Insurance pause & resume:
       - Pausing sets `isSuspended = true` and preserves `suspendedAt` on repeat pause calls.
       - Resuming after 45 suspended days proposes `expiryDate + 45 days` and accumulates `totalSuspendedDays == 45`.
       - Negative span guard (`resumeDate < suspendedAt`) clamps suspended days to `0`.
    4. Warranty coverage checks:
       - Active when both date (`referenceDate <= expiryDate`) and counter (`currentCounter <= counterLimit`) hold.
       - Expired by date (`referenceDate > expiryDate`) even if counter is below limit.
       - Expired by counter (`currentCounter > counterLimit`) even if date is before expiry.
       - Unlimited counter (`counterLimit == nil`) tracks date only.
       - `hasActiveWarranty` ignores `.revisione`/`.assicurazione` and checks only `.warrantyManufacturer` / `.warrantyExtended`.

    AVOID: Using local `Date()` (`Date.now`) without deterministic fixed reference dates in tests, because tests can become flaky across midnight or month boundaries.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Tests/BureaucracyEngineTests.swift -Raw; if ($t -notmatch 'import Testing' -or $t -notmatch '@testable import Overstint' -or ([regex]::Matches($t, '@Test')).Count -lt 7) { throw 'Insufficient tests in BureaucracyEngineTests.swift' }; Write-Host 'Plan 1.7 Task 3 OK'"
  </verify>
  <done>
    `BureaucracyEngineTests.swift` contains >= 7 Swift Testing cases validating 4+2y end-of-month math, `.trackOnly` suppression, policy suspension, and warranty limits.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1` passes cleanly.
- [ ] All 3 test files use Swift Testing (`import Testing`), `@testable import Overstint`, fixed reference dates, and cover edge & negative cases.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
