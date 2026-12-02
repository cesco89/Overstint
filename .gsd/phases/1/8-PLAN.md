---
phase: 1
plan: 8
wave: 4
depends_on:
  - "5"
  - "6"
files_modified:
  - Tests/TrackEngineTests.swift
  - Tests/PresetFactoryTests.swift
  - Tests/LocalizationTests.swift
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "TrackEngineTests validates track multiplier bonus Delta_u_extra = k_track * (m - 1), idempotency via multiplierApplied, paused skip, heat cycles, and bilingual Setup Diffs"
    - "PresetFactoryTests validates road vs mixed vs track-only presets across car/motorcycle/scooter, unit scaling, Road Baseline setup, and Track Checklists in en and it"
    - "LocalizationTests verifies compiled en.lproj and it.lproj inside Bundle.main have 100% key parity, non-empty translations, required InfoPlist privacy keys, and parameterized formatting in both languages"
  artifacts:
    - "Tests/TrackEngineTests.swift"
    - "Tests/PresetFactoryTests.swift"
    - "Tests/LocalizationTests.swift"
  key_links:
    - "LocalizationTests inspects compiled Localizable.strings and InfoPlist.strings inside Overstint.app bundle via Bundle.main"
    - "TrackEngineTests and PresetFactoryTests test bilingual outputs across AppLanguage.en and AppLanguage.it"
---

# Plan 1.8: Unit Tests — TrackEngine, PresetFactory & LocalizationTests

<objective>
Create Swift Testing suites for `TrackEngine`, `PresetFactory`, and compiled app bundle `LocalizationTests`.

Purpose: Guarantee idempotent track wear & setup diff accuracy (REQ-10), bilingual preset integrity (REQ-09), and 100% `en`/`it` compiled String Catalog verification in Xcode CI (REQ-04).
Output: `Tests/TrackEngineTests.swift`, `Tests/PresetFactoryTests.swift`, `Tests/LocalizationTests.swift`.
</objective>

<context>
Load these files for context:
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- Sources/App/LocalizationHelper.swift
- Sources/Domain/TrackEngine.swift
- Sources/Domain/PresetFactory.swift
- Resources/Localizable.xcstrings
- Resources/InfoPlist.xcstrings
</context>

<tasks>

<task type="auto">
  <name>Create Tests/TrackEngineTests.swift</name>
  <files>
    Tests/TrackEngineTests.swift
  </files>
  <action>
    Create `Tests/TrackEngineTests.swift` using `import Testing`, `import Foundation`, `import SwiftData`, and `@testable import Overstint`.

    Cover these test cases:
    1. Exact multiplier formula: `k_track = 150`, `m = 4.0` -> `extraTrackWear == 450`.
    2. Model adapter `@MainActor` test with a fresh per-test in-memory `ModelContainer` registering all 11 `@Model` classes (never a partial schema, as `Vehicle` references all child models):
       - Applying a `TrackDay` (`trackUsageAmount: 150`) increments `vehicle.currentCounter` by `+150` (not `+600`), records an `OdometerLog` with `source == .trackDay`, adds `+450` to active non-paused component's `trackWearBonusUsage`, and sets `trackDay.multiplierApplied = true`.
       - Calling `applyTrackDay` a second time is idempotent (`currentCounter` and `trackWearBonusUsage` do NOT double!).
    3. Guard cases: paused component, inactive component, `multiplier <= 1.0`, `trackUsageAmount <= 0`, and `.roadOnly` vehicle mode all produce `0` extra bonus.
    4. Heat-cycle increments: `countedAsHeatCycle == true` increments active non-paused tire components by `+1` and skips non-tire/paused components; `countedAsHeatCycle == false` changes nothing.
    5. Setup Diff vs Road Baseline:
       - Identical setups return `[]`.
       - Divergent setups emit only changed fields with signed numeric deltas (`-4`, `+2`) and `A → B` transitions in BOTH `.en` and `.it` (confirming English vs Italian labels differ appropriately and contain no raw dot keys!), plus `bar` vs `psi` unit output.

    AVOID: Assuming English-only simulator language in Setup Diff assertions; pass explicit `language: .en` and `language: .it` so both translations are verified in every CI run.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Tests/TrackEngineTests.swift -Raw; if ($t -notmatch 'import Testing' -or $t -notmatch '@testable import Overstint' -or ([regex]::Matches($t, '@Test')).Count -lt 6) { throw 'Insufficient tests in TrackEngineTests.swift' }; Write-Host 'Plan 1.8 Task 1 OK'"
  </verify>
  <done>
    `TrackEngineTests.swift` validates multiplier math, idempotency, pause/inactive/roadOnly guards, heat cycles, and bilingual Setup Diffs.
  </done>
</task>

<task type="auto">
  <name>Create Tests/PresetFactoryTests.swift</name>
  <files>
    Tests/PresetFactoryTests.swift
  </files>
  <action>
    Create `Tests/PresetFactoryTests.swift` using `import Testing`, `import Foundation`, `import SwiftData`, and `@testable import Overstint`.

    Cover these test cases:
    1. `.car` + `.roadOnly`: includes summer and winter tire sets where winter tire set starts `isPaused == true`, and `roadBaselineSetup == nil`, `checklists.isEmpty`.
    2. `.motorcycle` + `.mixedRoadAndTrack`: includes track wear multipliers (`> 1.0`) on oil/pads/tires, generates `roadBaselineSetup` (`isRoadBaseline == true`), and generates both `.preTrack` and `.postTrack` checklists with `torqueSpecNm` entries.
    3. `.trackOnly` (with `.hours`): uses hour-based usage intervals, `trackWearMultiplier == 1.0`, heat-cycle limits on slick tires, and checklists.
    4. Unit scaling for `.miles` vs `.kilometers` produces valid positive intervals.
    5. Bilingual parity: `makePresets` in `.en` and `.it` produces identical component/checklist counts with distinct localized English vs Italian titles and zero raw dot-prefixed keys (`"preset."`).
    6. `@MainActor` `populateVehicle` SwiftData integration test (using a fresh per-test in-memory `ModelContainer` registering all 11 `@Model` classes) verifies persisted `components`, `setups`, `checklists`, and `vehicle.activeSetupID`.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Tests/PresetFactoryTests.swift -Raw; if ($t -notmatch 'import Testing' -or $t -notmatch '@testable import Overstint' -or ([regex]::Matches($t, '@Test')).Count -lt 5) { throw 'Insufficient tests in PresetFactoryTests.swift' }; Write-Host 'Plan 1.8 Task 2 OK'"
  </verify>
  <done>
    `PresetFactoryTests.swift` verifies vehicle/mode presets, unit scaling, Nm checklists, bilingual output, and SwiftData population.
  </done>
</task>

<task type="auto">
  <name>Create Tests/LocalizationTests.swift to validate compiled bundle catalogs</name>
  <files>
    Tests/LocalizationTests.swift
  </files>
  <action>
    Create `Tests/LocalizationTests.swift` using `import Testing`, `import Foundation`, and `@testable import Overstint` to inspect the REAL compiled resources inside `Bundle.main` (`Overstint.app`):

    1. Verify both `Bundle.main.path(forResource: "en", ofType: "lproj")` and `"it"` exist.
    2. Load compiled `Localizable.strings` from both `.lproj` folders (`NSDictionary(contentsOfFile:) as? [String: String]`):
       - Assert both dictionaries are non-empty.
       - Assert `Set(enDict.keys) == Set(itDict.keys)` (100% key parity!).
       - Assert zero values in either language are empty/whitespace-only or equal to a raw key namespace (`key.contains(".") && value == key`).
    3. Verify compiled `InfoPlist` privacy localizations for all 4 required keys (`CFBundleDisplayName`, `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription`):
       - Load `it.lproj/InfoPlist.strings` and assert all 4 keys exist and are non-empty.
       - Load `en.lproj/InfoPlist.strings` (and if Xcode omitted `en.lproj/InfoPlist.strings` because English is development language merged into `Info.plist`, fall back to `Bundle.main.infoDictionary` strings for those 4 keys — if `en.lproj/InfoPlist.strings` exists, also assert `Set(enInfo.keys) == Set(itInfo.keys)`).
    4. Verify `L10n.string` and `L10n.format` resolve non-empty distinct translations in `.en` and `.it` for representative keys (`tab.dashboard`, `wear.trigger.time_remaining`, `track.diff.fork_compression`, `preset.checklist.track_ready.title`).

    AVOID: Trying to read raw `.xcstrings` files from `Bundle.main` at test time, because `xcodebuild` compiles `.xcstrings` into binary `.strings` inside `en.lproj`/`it.lproj` and does not copy `.xcstrings` JSON into the `.app` bundle.
  </action>
  <verify>
    powershell -NoProfile -Command "$t = Get-Content Tests/LocalizationTests.swift -Raw; if ($t -notmatch 'import Testing' -or $t -notmatch 'Localizable\.strings' -or $t -notmatch 'InfoPlist\.strings' -or $t -notmatch 'NSCameraUsageDescription') { throw 'Invalid LocalizationTests.swift' }; Write-Host 'Plan 1.8 Task 3 OK'"
  </verify>
  <done>
    `LocalizationTests.swift` validates compiled `en.lproj` and `it.lproj` `Localizable.strings` + `InfoPlist.strings` parity, non-emptiness, and `L10n` runtime formatting.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1` passes cleanly.
- [ ] All 6 test files (`WearEngineTests`, `ProjectionEngineTests`, `BureaucracyEngineTests`, `TrackEngineTests`, `PresetFactoryTests`, `LocalizationTests`) exist under `Tests/` and compile against `Overstint`.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
