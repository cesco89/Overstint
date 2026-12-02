---
phase: 1
plan: 1
wave: 1
depends_on: []
files_modified:
  - .gitignore
  - project.yml
  - Resources/Assets.xcassets/Contents.json
  - Resources/Assets.xcassets/AppIcon.appiconset/Contents.json
  - Resources/Assets.xcassets/AccentColor.colorset/Contents.json
  - .github/workflows/ci-test.yml
  - .github/workflows/build-ipa.yml
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "XcodeGen configuration defines single app target Overstint (com.local.overstint, iOS 26.0, Swift 6 strict concurrency, zero App Extensions) and test target OverstintTests"
    - "Generated .xcodeproj and build artifacts are excluded by .gitignore"
    - "GitHub Actions workflows ci-test.yml and build-ipa.yml use macos-latest, xcodegen, dynamic iOS 26+ simulator lookup, and unsigned archive/IPA packaging"
  artifacts:
    - ".gitignore"
    - "project.yml"
    - "Resources/Assets.xcassets/Contents.json"
    - "Resources/Assets.xcassets/AppIcon.appiconset/Contents.json"
    - "Resources/Assets.xcassets/AccentColor.colorset/Contents.json"
    - ".github/workflows/ci-test.yml"
    - ".github/workflows/build-ipa.yml"
  key_links:
    - "project.yml wires Sources + Resources to Overstint target and Tests to OverstintTests target with Overstint dependency"
    - "ci-test.yml and build-ipa.yml both run scripts/validate-local.py and xcodegen generate on Overstint scheme"
---

# Plan 1.1: Project Skeleton, XcodeGen Configuration, Assets & CI Workflows

<objective>
Establish the foundational XcodeGen project definition, clean Git ignore rules, Apple Asset Catalog skeleton, and GitHub Actions CI/CD workflows for Overstint.

Purpose: Enable reproducible macOS builds and automated Swift Testing on GitHub Actions without storing or editing `.xcodeproj/project.pbxproj` on Windows (ADR-001, ADR-002, ADR-003).
Output: `.gitignore`, `project.yml`, `Resources/Assets.xcassets/*`, `.github/workflows/ci-test.yml`, and `.github/workflows/build-ipa.yml`.
</objective>

<context>
Load these files for context:
- .gsd/SPEC.md
- .gsd/REQUIREMENTS.md
- .gsd/DECISIONS.md
- .gsd/phases/1/RESEARCH.md
</context>

<tasks>

<task type="auto">
  <name>Create .gitignore and XcodeGen project.yml</name>
  <files>
    .gitignore
    project.yml
  </files>
  <action>
    Create `.gitignore` and `project.yml` in the repository root.

    1. `.gitignore`:
       - Exclude Xcode generated projects & workspaces (`*.xcodeproj/`, `*.xcworkspace/`, `xcuserdata/`, `DerivedData/`, `build/`, `*.ipa`, `*.xcarchive/`, `*.xcresult/`).
       - Exclude macOS/Windows/editor noise (`.DS_Store`, `Thumbs.db`, `desktop.ini`, `*.swp`, `.swiftpm/`).
       - Do NOT ignore `.gsd/`, `Sources/`, `Resources/`, `Tests/`, `scripts/`, or `.github/`.

    2. `project.yml`:
       - Exact project identity: `name: Overstint`, `options.bundleIdPrefix: com.local`, `options.deploymentTarget.iOS: "26.0"`, `options.developmentLanguage: en`, `options.createIntermediateGroups: true`.
       - `settings.base`:
         - `SWIFT_VERSION: "6.0"`
         - `SWIFT_STRICT_CONCURRENCY: complete`
         - `SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated`
         - `DEVELOPMENT_LANGUAGE: en`
         - `LOCALIZATION_PREFERS_STRING_CATALOGS: YES`
         - `MARKETING_VERSION: "1.0.0"`
         - `CURRENT_PROJECT_VERSION: "1"`
         - `TARGETED_DEVICE_FAMILY: "1,2"`
         - `ENABLE_USER_SCRIPT_SANDBOXING: YES`
       - Target `Overstint` (`type: application`, `platform: iOS`, `deploymentTarget: "26.0"`):
         - `sources:` `- path: Sources` and `- path: Resources`
         - `settings.base`:
           - `PRODUCT_BUNDLE_IDENTIFIER: com.local.overstint`
           - `GENERATE_INFOPLIST_FILE: YES`
           - `INFOPLIST_KEY_CFBundleDisplayName: Overstint`
           - `INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES`
           - `INFOPLIST_KEY_UILaunchScreen_Generation: YES`
           - `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone: "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"`
           - `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad: "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"`
           - `INFOPLIST_KEY_NSCameraUsageDescription: "Overstint uses the camera to photograph vehicles, tires, and service invoices."`
           - `INFOPLIST_KEY_NSPhotoLibraryUsageDescription: "Overstint accesses your photo library to select vehicle photos and service invoices."`
           - `INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription: "Overstint saves exported vehicle cutouts and documents to your photo library."`
           - `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`
           - `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor`
           - `CODE_SIGN_STYLE: Automatic`
           - `DEVELOPMENT_TEAM: ""`
       - Target `OverstintTests` (`type: bundle.unit-test`, `platform: iOS`, `deploymentTarget: "26.0"`):
         - `sources:` `- path: Tests`
         - `dependencies:` `- target: Overstint`
         - `settings.base`:
           - `PRODUCT_BUNDLE_IDENTIFIER: com.local.overstint.tests`
           - `GENERATE_INFOPLIST_FILE: YES`
           - `CODE_SIGN_STYLE: Automatic`
           - `DEVELOPMENT_TEAM: ""`
       - Explicit `schemes.Overstint` block configuring `build`, `run`, `test` (`targets: [OverstintTests]`), and `archive`.

    AVOID: Using an `info:` block in `project.yml` alongside `GENERATE_INFOPLIST_FILE: YES`, adding any App Extension target, adding `options.knownRegions` (unsupported XcodeGen option), or using tabs in YAML because these break XcodeGen generation or violate SideStore single-target constraints.
    USE: Pure spaces (2-space indentation), `SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated`, and `GENERATE_INFOPLIST_FILE: YES` with `INFOPLIST_KEY_*` settings so `InfoPlist.xcstrings` localizes cleanly.
  </action>
  <verify>
    powershell -NoProfile -Command "$yml = Get-Content project.yml -Raw; if ($yml -match \"`t\") { throw 'Tabs in project.yml' }; foreach ($k in @('name: Overstint','com.local.overstint','SWIFT_VERSION: \"6.0\"','SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated','OverstintTests','path: Sources','path: Resources','path: Tests')) { if ($yml -notmatch [regex]::Escape($k)) { throw \"Missing $k\" } }; $gi = Get-Content .gitignore -Raw; if ($gi -notmatch '\*\.xcodeproj') { throw 'Missing .xcodeproj ignore' }; Write-Host 'Plan 1.1 Task 1 OK'"
  </verify>
  <done>
    `.gitignore` excludes `.xcodeproj`/`DerivedData`/`build`/`*.ipa`, and `project.yml` defines `Overstint` + `OverstintTests` + `schemes.Overstint` with zero tabs and Swift 6 nonisolated strict concurrency.
  </done>
</task>

<task type="auto">
  <name>Create Asset Catalog skeleton (AppIcon and AccentColor)</name>
  <files>
    Resources/Assets.xcassets/Contents.json
    Resources/Assets.xcassets/AppIcon.appiconset/Contents.json
    Resources/Assets.xcassets/AccentColor.colorset/Contents.json
  </files>
  <action>
    Create a valid Apple Asset Catalog in `Resources/Assets.xcassets/` that compiles cleanly with `actool` on Xcode 26 without missing PNG asset references:
    1. `Resources/Assets.xcassets/Contents.json`: standard `{ "info": { "author": "xcode", "version": 1 } }`.
    2. `Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`: standard Xcode universal 1024x1024 iOS icon entry `{ "images": [ { "idiom": "universal", "platform": "ios", "size": "1024x1024" } ], "info": { "author": "xcode", "version": 1 } }` with NO `"filename"` field yet so `actool` never fails looking for an unbundled PNG.
    3. `Resources/Assets.xcassets/AccentColor.colorset/Contents.json`: universal + dark appearance sRGB racing-amber/cobalt color values (e.g., vibrant racing orange-red or deep motorsport cobalt `#0A84FF` / `#FF5722` — use clean Apple-native sRGB racing blue/cobalt `R: 0.039, G: 0.518, B: 1.000` light and `R: 0.251, G: 0.612, B: 1.000` dark, or racing ember `#E84A27` — let's use crisp motorsport cobalt blue light/dark so light/dark contrast is strong and HIG-aligned).

    AVOID: Adding a `"filename": "AppIcon.png"` entry in `AppIcon.appiconset/Contents.json` without creating the PNG file, because `xcodebuild` / `actool` will fail with a missing asset error.
  </action>
  <verify>
    powershell -NoProfile -Command "foreach ($p in @('Resources/Assets.xcassets/Contents.json','Resources/Assets.xcassets/AppIcon.appiconset/Contents.json','Resources/Assets.xcassets/AccentColor.colorset/Contents.json')) { $null = Get-Content $p -Raw | ConvertFrom-Json }; Write-Host 'Plan 1.1 Task 2 OK'"
  </verify>
  <done>
    All 3 Asset Catalog JSON files parse cleanly as valid JSON and contain no broken filename references.
  </done>
</task>

<task type="auto">
  <name>Create GitHub Actions workflows ci-test.yml and build-ipa.yml</name>
  <files>
    .github/workflows/ci-test.yml
    .github/workflows/build-ipa.yml
  </files>
  <action>
    Create the two GitHub Actions workflow files aligned with `RESEARCH.md` Section 3 and REQ-02:

    1. `.github/workflows/ci-test.yml`:
       - Name: `CI Test`
       - Triggers: `push` (`branches: [main]`), `pull_request` (`branches: [main]`), `workflow_dispatch`.
       - Job `test` on `runs-on: macos-latest`:
         - `actions/checkout@v4`
         - Log Xcode & SDK info (`xcode-select -p`, `xcodebuild -version`)
         - Run local validator pre-check (`python3 scripts/validate-local.py`)
         - Ensure `xcodegen` installed (`command -v xcodegen >/dev/null || brew install xcodegen`) and run `xcodegen generate`
         - Dynamically discover and boot newest available iOS 26+ iPhone simulator UDID via `xcrun simctl list devices available -j` + inline `python3` script (exit non-zero if none found).
         - Run `xcodebuild test -project Overstint.xcodeproj -scheme Overstint -configuration Debug -destination "platform=iOS Simulator,id=${SIM_UDID}" -resultBundlePath build/TestResults.xcresult CODE_SIGNING_ALLOWED=NO`
         - Upload `build/TestResults.xcresult` via `actions/upload-artifact@v4` with `if: failure()`.

    2. `.github/workflows/build-ipa.yml`:
       - Name: `Build Unsigned IPA`
       - Triggers: `workflow_dispatch`, `push: tags: ['v*']`.
       - Job `build-ipa` on `runs-on: macos-latest`:
         - `actions/checkout@v4`
         - Log `xcode-select -p` and `xcodebuild -version`
         - Run `python3 scripts/validate-local.py`
         - `command -v xcodegen >/dev/null || brew install xcodegen` && `xcodegen generate`
         - Run `xcodebuild archive -project Overstint.xcodeproj -scheme Overstint -configuration Release -sdk iphoneos -destination "generic/platform=iOS" -archivePath build/Overstint.xcarchive CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO`
         - Package `Overstint-unsigned.ipa`:
           - `mkdir -p build/Payload`
           - `cp -R build/Overstint.xcarchive/Products/Applications/Overstint.app build/Payload/`
           - `(cd build && zip -qr ../Overstint-unsigned.ipa Payload)`
           - `unzip -l Overstint-unsigned.ipa | grep "Payload/Overstint.app/Info.plist"`
         - Upload `Overstint-unsigned.ipa` using `actions/upload-artifact@v4` (`name: Overstint-unsigned`, `path: Overstint-unsigned.ipa`).

    AVOID: Hardcoding simulator names like `iPhone 16` or `OS=26.2`, committing `.xcodeproj`, or forgetting `CODE_SIGNING_ALLOWED=NO` because CI runners change simulator names across Xcode releases and have no signing certificates.
  </action>
  <verify>
    powershell -NoProfile -Command "foreach ($w in @('.github/workflows/ci-test.yml','.github/workflows/build-ipa.yml')) { $txt = Get-Content $w -Raw; if ($txt -match \"`t\") { throw \"Tabs in $w\" }; if ($txt -notmatch 'macos-latest' -or $txt -notmatch 'xcodegen generate') { throw \"Invalid $w\" } }; Write-Host 'Plan 1.1 Task 3 OK'"
  </verify>
  <done>
    Both workflow YAML files exist without tabs, validate via `scripts/validate-local.py`, generate `Overstint.xcodeproj` via XcodeGen, dynamically pick an iOS 26+ simulator for tests, and build `Overstint-unsigned.ipa` for SideStore.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `.gitignore`, `project.yml`, `Resources/Assets.xcassets/*`, `.github/workflows/ci-test.yml`, and `.github/workflows/build-ipa.yml` exist and pass PowerShell syntax/key checks.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
