---
phase: 1
plan: 2
wave: 2
depends_on:
  - "1"
files_modified:
  - Resources/InfoPlist.xcstrings
  - Resources/Localizable.xcstrings
  - Sources/App/LocalizationHelper.swift
  - scripts/validate-local.py
  - scripts/validate-local.ps1
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "Resources/InfoPlist.xcstrings and Resources/Localizable.xcstrings strictly conform to Apple String Catalog v1.0 with 100% translated en and it entries"
    - "L10n helper supports both runtime active locale lookup and explicit en/it sub-bundle resolution for deterministic unit tests and PDF generation"
    - "Local validation scripts scripts/validate-local.py and scripts/validate-local.ps1 verify project.yml, workflows, String Catalog JSON/parity/format-specifiers, and architecture guardrails on Windows and CI"
  artifacts:
    - "Resources/InfoPlist.xcstrings"
    - "Resources/Localizable.xcstrings"
    - "Sources/App/LocalizationHelper.swift"
    - "scripts/validate-local.py"
    - "scripts/validate-local.ps1"
  key_links:
    - "L10n resolves keys present in Resources/Localizable.xcstrings via Bundle.main or explicit .lproj sub-bundles"
    - "scripts/validate-local.py and scripts/validate-local.ps1 validate project.yml from Plan 1.1 and both .xcstrings files from Plan 1.2"
---

# Plan 1.2: Bilingual String Catalogs, `L10n` Helper & Validation Scripts

<objective>
Create the native bilingual (`en` base + `it`) String Catalogs, the Swift localization resolution helper (`L10n`), and the Windows/CI local validation scripts.

Purpose: Enforce 100% bilingual parity from day one (REQ-03, REQ-04) and allow Windows local validation + CI pre-flight verification before Xcode compilation.
Output: `Resources/InfoPlist.xcstrings`, `Resources/Localizable.xcstrings`, `Sources/App/LocalizationHelper.swift`, `scripts/validate-local.py`, `scripts/validate-local.ps1`.
</objective>

<context>
Load these files for context:
- .gsd/SPEC.md
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- project.yml
</context>

<tasks>

<task type="auto">
  <name>Create Resources/InfoPlist.xcstrings and Resources/Localizable.xcstrings (en + it)</name>
  <files>
    Resources/InfoPlist.xcstrings
    Resources/Localizable.xcstrings
  </files>
  <action>
    Create both Apple String Catalog files strictly conforming to schema `version: "1.0"` and `sourceLanguage: "en"`, with `"extractionState": "manual"` and `"state": "translated"` on every `"en"` and `"it"` `stringUnit`.

    1. `Resources/InfoPlist.xcstrings`:
       Include translated `"en"` and `"it"` entries for:
       - `CFBundleDisplayName` (`Overstint` / `Overstint`)
       - `NSCameraUsageDescription`
       - `NSPhotoLibraryUsageDescription`
       - `NSPhotoLibraryAddUsageDescription`

    2. `Resources/Localizable.xcstrings`:
       Include complete `"en"` and `"it"` translations for all Phase 1 user-facing keys:
       - App & Tabs: `app.name`, `tab.dashboard`, `tab.garage`, `tab.analytics`, `tab.settings`
       - Phase 1 root placeholders: `placeholder.dashboard.title`, `placeholder.dashboard.subtitle`, `placeholder.garage.title`, `placeholder.garage.subtitle`, `placeholder.analytics.title`, `placeholder.analytics.subtitle`, `placeholder.settings.title`, `placeholder.settings.subtitle`
       - Common actions & labels: `common.save`, `common.cancel`, `common.delete`, `common.edit`, `common.done`, `common.ok`, `common.none`, `common.active`, `common.paused`, `common.expired`
       - Units: `unit.km`, `unit.mi`, `unit.hours`, `unit.cycles`, `unit.clicks`, `unit.turns`, `unit.mm`, `unit.bar`, `unit.psi`, `unit.days`
       - Enums:
         - `enum.vehicle_type.car`, `motorcycle`, `scooter`, `other`
         - `enum.track_mode.road_only`, `mixed_road_and_track`, `track_only`
         - `enum.usage_unit.kilometers`, `miles`, `hours`, `cycles`
         - `enum.service_category.ordinary`, `unexpected_repair`, `warranty`
         - `enum.deadline_kind.revisione`, `assicurazione`, `bollo`, `warranty_manufacturer`, `warranty_extended`, `custom`
         - `enum.weather.sunny`, `cloudy`, `damp`, `wet`
         - `enum.wear_status.ok`, `warning`, `overdue`, `paused`
       - Wear & Bureaucracy strings (using `%@` / `%lld` consistently across `en` and `it`!):
         - `wear.trigger.usage_remaining` (e.g. `"%@ %@ left"` / `"%@ %@ rimanenti"`)
         - `wear.trigger.usage_overdue` (e.g. `"Overdue by %@ %@"` / `"Superato di %@ %@"`)
         - `wear.trigger.time_remaining` (e.g. `"Due in %lld days"` / `"Scade tra %lld giorni"`)
         - `wear.trigger.time_overdue` (e.g. `"Overdue by %lld days"` / `"Scaduto da %lld giorni"`)
         - `wear.trigger.heat_cycles` (e.g. `"%lld/%lld heat cycles"` / `"%lld/%lld cicli termici"`)
         - `bureaucracy.title.inspection`, `bureaucracy.title.insurance`, `bureaucracy.title.road_tax`, `bureaucracy.title.warranty_manufacturer`, `bureaucracy.title.warranty_extended`
       - PresetFactory localized keys:
         - `preset.component.service_tagliando`, `brake_pads_front`, `brake_pads_rear`, `tires_front`, `tires_rear`, `tire_set_summer`, `tire_set_winter`, `chain_drive`, `brake_fluid`, `suspension_fork`, `suspension_shock`, `valve_clearance`, `clutch`, `battery`, `spark_plugs`, `timing_belt`, `custom`
         - `preset.setup.road_baseline` (`"Road Baseline"` / `"Base Strada"`)
         - `preset.checklist.track_ready.title` (`"Track Ready"` / `"Pronto Pista"`)
         - `preset.checklist.back_to_road.title` (`"Back to Road"` / `"Rientro Strada"`)
         - `preset.checklist.item.tire_pressure`, `preset.checklist.item.axle_nuts`, `preset.checklist.item.brake_caliper_bolts`, `preset.checklist.item.oil_drain_filter`, `preset.checklist.item.chain_tension`, `preset.checklist.item.mirrors_plate`, `preset.checklist.item.road_pressures`, `preset.checklist.item.lights_signals`, `preset.checklist.item.road_setup_restore`, `preset.checklist.item.wheel_lug_torque`
       - TrackEngine Setup Diff keys (`track.diff.*` labels + format templates like `"%@: %@ %@"` or specific delta strings for clicks/turns/mm/pressure/sprockets/electronics):
         - `track.diff.fork_compression`, `track.diff.fork_rebound`, `track.diff.fork_preload`, `track.diff.fork_height`
         - `track.diff.shock_compression`, `track.diff.shock_rebound`, `track.diff.shock_preload`
         - `track.diff.cold_front_pressure`, `track.diff.cold_rear_pressure`, `track.diff.hot_front_pressure`, `track.diff.hot_rear_pressure`
         - `track.diff.sprockets`, `track.diff.engine_map`, `track.diff.traction_control`, `track.diff.engine_brake`, `track.diff.anti_wheelie`
         - `track.diff.format.delta_unit` (`"%@: %@ %@"`, `"%@: %@ %@"`) and `track.diff.format.value_transition` (`"%@: %@ → %@"`, `"%@: %@ → %@"`)

    AVOID: Leaving any key with `"state": "new"`, empty `"value"`, missing `"it"`/`"en"` entry, or mismatched format specifiers (`%@` vs `%lld`), because `LocalizationTests` and local validation will fail.
  </action>
  <verify>
    powershell -NoProfile -Command "foreach ($f in @('Resources/InfoPlist.xcstrings','Resources/Localizable.xcstrings')) { $j = Get-Content $f -Raw | ConvertFrom-Json; if ($j.version -ne '1.0' -or $j.sourceLanguage -ne 'en') { throw \"Bad header in $f\" } }; Write-Host 'Plan 1.2 Task 1 OK'"
  </verify>
  <done>
    Both `.xcstrings` files parse as valid JSON v1.0 with `sourceLanguage: "en"` and complete `en` + `it` entries for all Phase 1 UI, domain engines, presets, and privacy prompts.
  </done>
</task>

<task type="auto">
  <name>Create Sources/App/LocalizationHelper.swift</name>
  <files>
    Sources/App/LocalizationHelper.swift
  </files>
  <action>
    Create `Sources/App/LocalizationHelper.swift` defining:
    - `enum AppLanguage: String, CaseIterable, Sendable, Hashable { case en, it }`
    - `enum L10n: Sendable` containing `nonisolated` static localization helpers:
      - `static func bundle(for language: AppLanguage?, baseBundle: Bundle = .main) -> Bundle`:
        If `language != nil`, locate `baseBundle.path(forResource: language.rawValue, ofType: "lproj")` and return `Bundle(path: path) ?? baseBundle`; otherwise return `baseBundle`.
      - `static func locale(for language: AppLanguage?) -> Locale`:
        Returns `language.map { Locale(identifier: $0.rawValue) } ?? .current`.
      - `static func string(_ key: String, language: AppLanguage? = nil, bundle: Bundle = .main) -> String`:
        Resolves `self.bundle(for: language, baseBundle: bundle).localizedString(forKey: key, value: nil, table: nil)`.
      - `static func format(_ key: String, language: AppLanguage? = nil, bundle: Bundle = .main, _ arguments: CVarArg...) -> String`:
        Resolves the format template via `string(key, language: language, bundle: bundle)` and evaluates `String(format: template, locale: locale(for: language), arguments: arguments)`.
      - `static func activeAppLanguage(locale: Locale = .current) -> AppLanguage`:
        Maps `locale.language.languageCode?.identifier` starting with `"it"` to `.it`, else `.en`.

    AVOID: Marking `L10n` `@MainActor` or relying solely on `String(localized:)` without `.lproj` bundle resolution, because pure-Swift domain engines and `LocalizationTests` need deterministic `en`/`it` lookups on nonisolated contexts regardless of simulator OS language.
  </action>
  <verify>
    powershell -NoProfile -Command "$c = Get-Content Sources/App/LocalizationHelper.swift -Raw; if ($c -notmatch 'enum L10n' -or $c -notmatch 'enum AppLanguage' -or $c -notmatch 'forResource:.*lproj') { throw 'Missing L10n API' }; Write-Host 'Plan 1.2 Task 2 OK'"
  </verify>
  <done>
    `LocalizationHelper.swift` compiles cleanly under Swift 6 `nonisolated` strict concurrency and resolves both `en` and `it` strings deterministically.
  </done>
</task>

<task type="auto">
  <name>Create Windows and CI validation scripts (scripts/validate-local.py and scripts/validate-local.ps1)</name>
  <files>
    scripts/validate-local.py
    scripts/validate-local.ps1
  </files>
  <action>
    Create both `scripts/validate-local.py` (pure Python 3 stdlib — zero third-party pip packages like PyYAML!) and `scripts/validate-local.ps1` (pure native Windows PowerShell 5.1+ — zero external dependencies!).

    Both scripts MUST validate:
    1. Required files exist: `.gitignore`, `project.yml`, `.github/workflows/ci-test.yml`, `.github/workflows/build-ipa.yml`, `Resources/Localizable.xcstrings`, `Resources/InfoPlist.xcstrings`, `Resources/Assets.xcassets/Contents.json`.
    2. `project.yml` and `.github/workflows/*.yml` contain zero tab characters (`\t`), and `project.yml` declares `com.local.overstint`, `iOS: "26.0"`, `SWIFT_VERSION: "6.0"`, `SWIFT_STRICT_CONCURRENCY: complete`, `Overstint`, `OverstintTests`, `Sources`, `Resources`, `Tests`, and NO `ImageCreator` or App Extension target types (`app-extension`).
    3. `.gitignore` ignores `*.xcodeproj`.
    4. `Resources/Localizable.xcstrings` and `Resources/InfoPlist.xcstrings`:
       - Valid JSON with `version == "1.0"`, `sourceLanguage == "en"`, non-empty `strings` dictionary.
       - Every key defines both `"en"` and `"it"` localizations with `state == "translated"` and non-empty `"value"` (supporting both `stringUnit` and `variations.plural.one` / `variations.plural.other`).
       - Format-specifier parity check: extracts printf/Swift format placeholders (`%(?:\d+\$)?(?:lld|ld|d|u|f|\.\d+f|@)`) from `"en"` and `"it"` values (sorted or positional multisets) and fails if they differ!
       - `InfoPlist.xcstrings` contains `CFBundleDisplayName`, `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription`.
    5. Source code guardrail scan across `Sources/` (when `.swift` files exist):
       - Flags any non-comment usage of `ImageCreator` (prohibited by SPEC/ADR-004).
       - Flags `@unchecked Sendable` on `@Model` classes.
    6. Prints clear summary (`Localizable keys: N`, `InfoPlist keys: M`) and exits `0` on pass, `1` on any error.

    Run `scripts/validate-local.ps1` (and `python scripts/validate-local.py` if python3 is present on PATH) in `<verify>`.
  </action>
  <verify>
    powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1
  </verify>
  <done>
    `scripts/validate-local.ps1` exits 0 on Windows confirming 100% `en`/`it` parity, valid format specifiers, valid `project.yml`, valid workflows, and zero banned APIs.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1` passes with exit code 0.
- [ ] Every key in `Localizable.xcstrings` and `InfoPlist.xcstrings` has non-empty `"translated"` values in both `en` and `it`.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
