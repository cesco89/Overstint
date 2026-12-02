# Overstint

**Overstint** is a 100% local, privacy-first iOS 26–27 application built with Swift 6, SwiftUI (Liquid Glass), and SwiftData for multi-vehicle maintenance, bureaucracy tracking, and opt-in track-day / paddock management (cars, motorcycles, scooters, and track machines).

## Architecture Highlights

- **Single-Target SideStore Architecture**: Single Bundle Identifier (`com.local.overstint`) with **zero App Extensions**, keeping free Apple ID sideloading clean and offline-first.
- **XcodeGen as Single Source of Truth**: The Xcode project is generated deterministically from `project.yml` (`Overstint` app target + `OverstintTests` unit test target, iOS `26.0` deployment target). Generated `.xcodeproj` files are excluded via `.gitignore`.
- **Swift 6 Strict Concurrency**: Configured with `SWIFT_VERSION: "6.0"`, `SWIFT_STRICT_CONCURRENCY: complete`, and `SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated`.
- **Native Bilingual Localization (`en` / `it`)**: 100% of user-facing strings and Info.plist keys are managed in Apple String Catalogs (`Resources/Localizable.xcstrings` and `Resources/InfoPlist.xcstrings`) with English (`en`) as base language and Italian (`it`) translations.
- **On-Device & Offline-First**: All persistence is local in SwiftData, with zero remote backend, accounts, or cloud sync.

## Repository Layout

```text
.
├── project.yml                         # XcodeGen project definition
├── Resources/
│   ├── Assets.xcassets/                # AppIcon and AccentColor
│   ├── Localizable.xcstrings           # Bilingual (en / it) UI & domain strings
│   └── InfoPlist.xcstrings             # Bilingual (en / it) app & permission strings
├── Sources/
│   ├── App/                            # App entry point, routing, localization helpers
│   ├── Models/                         # SwiftData @Model entities & domain enums
│   └── Domain/                         # Pure-Swift engines (Wear, Projection, Bureaucracy, Track, Presets)
├── Tests/                              # Swift Testing suites
├── scripts/
│   ├── validate-local.ps1              # Windows PowerShell pre-flight validator
│   └── validate-local.py               # Python 3 stdlib pre-flight validator (Windows & CI)
└── .github/workflows/
    ├── ci-test.yml                     # macOS XcodeGen + iOS Simulator unit test pipeline
    └── build-ipa.yml                   # Unsigned SideStore IPA release pipeline
```

## Local Validation (Windows)

Because iOS compilation runs on GitHub Actions `macos-latest`, always run pre-flight validation locally before pushing:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1
```

If Python 3 is installed, you can also run the cross-platform validator used by CI:

```powershell
python scripts/validate-local.py
```

These scripts verify required files, `project.yml` settings, workflow YAML hygiene (no tabs), `.gitignore` rules, `en`/`it` parity and format-specifier matching in `.xcstrings` catalogs, and Swift 6 / iOS 27 source guardrails.

## GitHub Actions CI & Unsigned SideStore Build

- **Automated Tests (`.github/workflows/ci-test.yml`)**: Triggered on pushes and pull requests to `main` (and `workflow_dispatch`). Runs `scripts/validate-local.py`, generates `Overstint.xcodeproj` via `xcodegen generate`, boots an available iOS 26+ iPhone simulator on `macos-latest`, and executes `OverstintTests` (`CODE_SIGNING_ALLOWED=NO`).
- **Unsigned IPA Build (`.github/workflows/build-ipa.yml`)**: Triggered manually (`workflow_dispatch`) or by pushing a `v*` tag. Generates `Overstint.xcodeproj`, creates an unsigned Release archive (`CODE_SIGNING_ALLOWED=NO`), packages `Overstint-unsigned.ipa`, and uploads it as the `Overstint-unsigned` workflow artifact for installation via SideStore.
