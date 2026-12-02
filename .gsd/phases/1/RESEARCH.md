# Phase 1 Research — Project Infrastructure, Localization, CI & Swift 6 Concurrency

> **Phase**: 1 — Project Skeleton, Domain Core, Tests & CI-First Bootstrap
> **Date**: 2026-12-02
> **Scope**: REQ-01, REQ-02, REQ-03, REQ-04, REQ-05, REQ-06, REQ-07, REQ-08, REQ-09, REQ-10 (`.gsd/ROADMAP.md:21`)

---

## 1. XcodeGen `project.yml` Configuration (iOS 26.0, Swift 6, String Catalogs, Unsigned CI)

### Recommended Structure
Aligned with `.gsd/REQUIREMENTS.md:7` (REQ-01) and `.gsd/DECISIONS.md:10-23` (ADR-002, ADR-003):

```yaml
name: Overstint

options:
  bundleIdPrefix: com.local
  deploymentTarget:
    iOS: "26.0"
  developmentLanguage: en
  createIntermediateGroups: true

settings:
  base:
    SWIFT_VERSION: "6.0"
    SWIFT_STRICT_CONCURRENCY: complete
    SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated
    DEVELOPMENT_LANGUAGE: en
    LOCALIZATION_PREFERS_STRING_CATALOGS: YES
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"
    TARGETED_DEVICE_FAMILY: "1,2"
    ENABLE_USER_SCRIPT_SANDBOXING: YES

targets:
  Overstint:
    type: application
    platform: iOS
    deploymentTarget: "26.0"
    sources:
      - path: Overstint
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.local.overstint
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_CFBundleDisplayName: Overstint
        INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES
        INFOPLIST_KEY_UILaunchScreen_Generation: YES
        INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone: "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"
        INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad: "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"
        INFOPLIST_KEY_NSCameraUsageDescription: "Overstint uses the camera to photograph vehicles, tires, and service invoices."
        INFOPLIST_KEY_NSPhotoLibraryUsageDescription: "Overstint accesses your photo library to select vehicle photos and service invoices."
        INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription: "Overstint saves exported vehicle cutouts and documents to your photo library."
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor
        CODE_SIGN_STYLE: Automatic
        DEVELOPMENT_TEAM: ""

  OverstintTests:
    type: bundle.unit-test
    platform: iOS
    deploymentTarget: "26.0"
    sources:
      - path: OverstintTests
    dependencies:
      - target: Overstint
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.local.overstint.tests
        GENERATE_INFOPLIST_FILE: YES
        CODE_SIGN_STYLE: Automatic
        DEVELOPMENT_TEAM: ""

schemes:
  Overstint:
    build:
      targets:
        Overstint: all
        OverstintTests: [test]
    run:
      config: Debug
    test:
      config: Debug
      targets:
        - OverstintTests
    archive:
      config: Release
```

### Critical Gotchas & Rationale
1. **`knownRegions` without `.lproj` folders**:
   - XcodeGen does **not** have a top-level `options.knownRegions` property; it normally infers `knownRegions` by scanning for `*.lproj` folders.
   - With pure String Catalogs (`.xcstrings`), there are no `.lproj` folders in source control. Setting `options.developmentLanguage: en` plus `DEVELOPMENT_LANGUAGE: en` in `settings.base` aligns the Xcode project's development region with `sourceLanguage: "en"` in both `.xcstrings` files. At build time, `xcodebuild` compiles all languages present inside `Localizable.xcstrings` and `InfoPlist.xcstrings` (`en` and `it`) into `Overstint.app/en.lproj` and `Overstint.app/it.lproj` automatically.
2. **`GENERATE_INFOPLIST_FILE: YES` vs. XcodeGen `info:` block**:
   - Avoid using XcodeGen's `info: { path: ... }` block alongside `GENERATE_INFOPLIST_FILE: YES`, because XcodeGen's `info:` block writes a physical `Info.plist` file to disk and sets `INFOPLIST_FILE`.
   - Using `GENERATE_INFOPLIST_FILE: YES` with `INFOPLIST_KEY_*` build settings keeps the repository free of manual `Info.plist` files while still allowing `InfoPlist.xcstrings` to override/localize `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription`, and `CFBundleDisplayName` in both `en` and `it`.
3. **Swift Testing (`import Testing`)**:
   - Target type `bundle.unit-test` natively supports Swift Testing in Xcode 26 / Swift 6 with zero extra dependencies or build flags.
   - Declaring `dependencies: [{ target: Overstint }]` causes XcodeGen to wire `TEST_HOST` and `BUNDLE_LOADER` automatically, so `Bundle.main` inside `OverstintTests` points to `Overstint.app` (required for testing compiled localization bundles).
4. **Unsigned CI builds**:
   - Keep `CODE_SIGN_STYLE: Automatic` and `DEVELOPMENT_TEAM: ""` in `project.yml`, and override signing on the `xcodebuild` CLI (`CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`) in CI workflows. This keeps the generated `.xcodeproj` valid for both unsigned CI and local Xcode inspection.
5. **Explicit `schemes:` block**:
   - Defining `schemes.Overstint` explicitly ensures `xcodebuild test -scheme Overstint` and `xcodebuild archive -scheme Overstint` work deterministically without relying on Xcode's implicit scheme auto-generation.

---

## 2. Apple String Catalogs (`.xcstrings`) Schema & `LocalizationTests` Strategy

### Exact JSON Schema (`version: "1.0"`)
Both `Overstint/Resources/Localizable.xcstrings` and `Overstint/Resources/InfoPlist.xcstrings` must conform strictly to Apple's String Catalog v1.0 JSON schema:

```json
{
  "sourceLanguage" : "en",
  "strings" : {
    "common.save" : {
      "comment" : "Primary save button label",
      "extractionState" : "manual",
      "localizations" : {
        "en" : {
          "stringUnit" : {
            "state" : "translated",
            "value" : "Save"
          }
        },
        "it" : {
          "stringUnit" : {
            "state" : "translated",
            "value" : "Salva"
          }
        }
      }
    }
  },
  "version" : "1.0"
}
```

#### Schema Rules for Windows Authoring (No Xcode GUI)
- **Root keys**: `sourceLanguage` (`"en"`), `strings` (dictionary), `version` (`"1.0"`).
- **`extractionState: "manual"`**: Mandatory for keys authored outside Xcode GUI so the build system never marks them `"stale"` or treats them as auto-extracted-only.
- **`state: "translated"`**: Every `"en"` and `"it"` `stringUnit` must use `"translated"` and a non-empty `"value"`.
- **Plurals (when needed)**: Use `variations.plural.one.stringUnit` and `variations.plural.other.stringUnit` inside the language object instead of `stringUnit`.
- **`InfoPlist.xcstrings` keys**: Must include `CFBundleDisplayName`, `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, and `NSPhotoLibraryAddUsageDescription` in both `en` and `it`.

### Reliable Inspection in `LocalizationTests` (Swift Testing) + Windows Script
**Key build-system fact**: During `xcodebuild`, `.xcstrings` files are **compiled** into binary `.strings` / `.stringsdict` files inside `Overstint.app/en.lproj/` and `Overstint.app/it.lproj/`. The raw `.xcstrings` JSON is **not** copied into the `.app` bundle.

Therefore, verification must operate at two complementary layers (matching `.gsd/REQUIREMENTS.md:9-10`, REQ-03 & REQ-04):

1. **Layer 1 — Windows Local Validation Script (`scripts/validate_project.ps1`)**:
   - Parses `Overstint/Resources/Localizable.xcstrings` and `Overstint/Resources/InfoPlist.xcstrings` directly as JSON.
   - Asserts `version == "1.0"` and `sourceLanguage == "en"`.
   - Asserts every key has both `"en"` and `"it"` localizations with `state == "translated"` and non-empty `value` (supporting both `stringUnit` and `variations.plural`).
   - Asserts format-specifier parity (`%@`, `%lld`, `%d`, `%.1f`, `%1$@`, etc.) between `"en"` and `"it"` values to prevent runtime crashes.
   - Validates `project.yml` syntax (YAML parse check / required keys check).

2. **Layer 2 — `LocalizationTests` in `OverstintTests` (Swift Testing on macOS CI)**:
   - Uses `Bundle.main` (hosted app bundle) to locate `en.lproj` and `it.lproj` via `Bundle.main.path(forResource: "en", ofType: "lproj")` and `"it"`.
   - Loads compiled `Localizable.strings` and `InfoPlist.strings` via `NSDictionary(contentsOfFile:) as? [String: String]` from both `.lproj` directories.
   - Asserts:
     - Both `en.lproj` and `it.lproj` exist in `Bundle.main`.
     - `Set(enLocalizable.keys) == Set(itLocalizable.keys)` and non-empty.
     - `Set(enInfoPlist.keys) == Set(itInfoPlist.keys)` and contains all required privacy keys (`NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription`).
     - Zero empty/whitespace-only values in either language.
     - Domain helper / `PresetFactory` keys resolve via `Bundle(path: enPath)?.localizedString(forKey:value:table:)` and `itPath` to real translated text (not falling back to raw key names).

---

## 3. GitHub Actions CI (`ci-test.yml` & `build-ipa.yml`)

### Runner & Xcode Selection
- As of late 2026, `macos-26` is GA on Apple Silicon (`arm64`) and is the default target of `macos-latest`, shipping with **Xcode 26** and iOS 26 simulators.
- Using `runs-on: macos-latest` matches `.gsd/SPEC.md:39,49` and `.gsd/ROADMAP.md:20`.
- Both workflows should log `xcode-select -p` and `xcodebuild -version` early for immediate diagnostics.

### `ci-test.yml` — Dynamic iOS 26+ Simulator Selection
Never hardcode fragile device names (`iPhone 16` / `iPhone 17`) or minor OS versions (`OS=26.2`). Instead, discover the newest available iOS 26+ iPhone simulator UDID at runtime via `xcrun simctl list devices available -j` and `python3`:

```bash
SIM_UDID=$(python3 - <<'PY'
import json, re, subprocess, sys

data = json.loads(subprocess.check_output(
    ["xcrun", "simctl", "list", "devices", "available", "-j"]
))
candidates = []
for runtime, devices in data.get("devices", {}).items():
    m = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", runtime)
    if not m:
        continue
    ver = (int(m.group(1)), int(m.group(2)))
    if ver[0] < 26:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            candidates.append((ver, d["name"], d["udid"]))

if not candidates:
    sys.exit("No available iOS 26+ iPhone simulator found")

candidates.sort(key=lambda x: (x[0], x[1]), reverse=True)
print(candidates[0][2])
PY
)
echo "Selected Simulator UDID: $SIM_UDID"
xcrun simctl boot "$SIM_UDID" || true
```

Then run tests with:

```bash
xcodebuild test \
  -project Overstint.xcodeproj \
  -scheme Overstint \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=${SIM_UDID}" \
  -resultBundlePath build/TestResults.xcresult \
  CODE_SIGNING_ALLOWED=NO
```

### `build-ipa.yml` — Unsigned Release `.ipa` for SideStore
Aligned with `.gsd/REQUIREMENTS.md:8` (REQ-02) and `.gsd/SPEC.md:4,40,52`:
- Triggers: `workflow_dispatch` and `push: tags: ['v*']`.
- Steps:
  1. `actions/checkout@v4`
  2. `brew install xcodegen` -> `xcodegen generate`
  3. Unsigned Release archive for `iphoneos`:
     ```bash
     xcodebuild archive \
       -project Overstint.xcodeproj \
       -scheme Overstint \
       -configuration Release \
       -sdk iphoneos \
       -destination "generic/platform=iOS" \
       -archivePath build/Overstint.xcarchive \
       CODE_SIGN_IDENTITY="" \
       CODE_SIGNING_REQUIRED=NO \
       CODE_SIGNING_ALLOWED=NO
     ```
  4. Package `Overstint-unsigned.ipa`:
     ```bash
     mkdir -p build/Payload
     cp -R build/Overstint.xcarchive/Products/Applications/Overstint.app build/Payload/
     (cd build && zip -qr ../Overstint-unsigned.ipa Payload)
     unzip -l Overstint-unsigned.ipa | grep "Payload/Overstint.app/Info.plist"
     ```
  5. Upload artifact via `actions/upload-artifact@v4` (`name: Overstint-unsigned`, `path: Overstint-unsigned.ipa`).

---

## 4. Swift 6 Strict Concurrency Gotchas (SwiftData `@Model` + Domain Engines + Swift Testing)

### Gotcha 1: SwiftData `@Model` Classes Are Never `Sendable`
- `@Model` generates mutable reference-type backing storage (`PersistentModel`). Marking a `@Model` class `Sendable` or `@unchecked Sendable` is unsafe and causes data races or compiler diagnostics.
- **Solution**: Keep `@Model` classes un-annotated (`nonisolated`, non-`Sendable`). Extract immutable `Sendable` value-type snapshots (DTOs / input structs) whenever crossing actor boundaries or invoking domain engines.

### Gotcha 2: Xcode 26 `SWIFT_DEFAULT_ACTOR_ISOLATION` vs. SwiftData & Pure Engines
- Swift 6.2 / Xcode 26 introduced `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` as an optional project default.
- Because `PersistentModel` is explicitly `nonisolated`, mixing implicit `@MainActor` defaults with `@Model` classes and pure-Swift domain engines can trigger actor-isolated protocol conformance warnings or mismatched test-target isolation.
- **Solution**: Explicitly set `SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated` in `project.yml` (`settings.base`). Apply `@MainActor` explicitly only to SwiftUI views, `@Observable` UI stores/view-models, and SwiftData `mainContext` test suites.

### Gotcha 3: Pure-Swift Domain Engines Architecture
- Implement `WearEngine`, `ProjectionEngine`, `BureaucracyEngine`, `TrackEngine`, and `PresetFactory` as stateless `enum` namespaces (implicitly `Sendable` with zero mutable state) containing pure `static` functions that accept and return `Sendable` value types (e.g., `WearInput` -> `WearEvaluation`, `ProjectionInput` -> `ProjectionResult`, `SetupValues` -> `[SetupDiffItem]`).
- Add lightweight convenience extensions or static adapters that read from `@Model` instances on the caller's actor (e.g., `WearEngine.evaluate(component:currentUsage:referenceDate:)`), delegating to the pure `Sendable` core.
- **Benefits**:
  - 100% safe to call from `@MainActor` UI, background `ModelActor`s, `NotificationScheduler`, or `BackupManager`.
  - Pure engine unit tests run in parallel without `@MainActor` or `ModelContainer` overhead.
  - Works seamlessly with Swift Testing parameterized tests (`@Test(arguments: ...)` requires `Sendable` arguments — value structs satisfy this, `@Model` classes do not).

### Gotcha 4: SwiftData Persistence Tests in Swift Testing (`import Testing`)
- Swift Testing executes `@Test` functions in parallel by default.
- **Never** share a single `ModelContainer` across tests. Create a fresh in-memory container per test:
  ```swift
  let schema = Schema([Vehicle.self, OdometerLog.self, MaintenanceComponent.self, ...])
  let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
  let container = try ModelContainer(for: schema, configurations: [config])
  ```
- Annotate test suites/functions that touch `container.mainContext` with `@MainActor`.
- Always provide default values or full designated initializers on `@Model` classes and explicitly declare inverse relationships (`@Relationship(deleteRule: .cascade, inverse: \Child.parent)`) to avoid runtime SwiftData relationship faults during in-memory tests.

---

## Unknowns & Verification Points for First CI Run
1. **Exact `InfoPlist.strings` compilation with `GENERATE_INFOPLIST_FILE: YES` + `InfoPlist.xcstrings`**: Verify on the first `ci-test.yml` run that `Bundle.main` emits both `en.lproj/InfoPlist.strings` and `it.lproj/InfoPlist.strings` containing the localized privacy keys, and that `LocalizationTests` reads them cleanly.
2. **Exact `macos-latest` pre-installed `xcodegen` availability**: `brew install xcodegen` is idempotent/safe (`command -v xcodegen || brew install xcodegen`), avoiding wasted time if preinstalled while guaranteeing availability if absent.
