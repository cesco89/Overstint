# Overstint

Local-first maintenance, paperwork and track-day companion for your motorcycles, scooters and cars.

[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-blue)](LICENSE)
[![Latest release](https://img.shields.io/github/v/release/cesco89/Overstint)](https://github.com/cesco89/Overstint/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/cesco89/Overstint/ci-test.yml?branch=main&event=workflow_dispatch&label=CI)](https://github.com/cesco89/Overstint/actions/workflows/ci-test.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![iOS 26+](https://img.shields.io/badge/iOS-26%2B-000000?logo=apple&logoColor=white)
![Top language](https://img.shields.io/github/languages/top/cesco89/Overstint)

**Overstint** is a 100% local, privacy-first, Apple-native app built with **Swift 6**, **SwiftUI (Liquid Glass)** and **SwiftData**. It tracks multi-vehicle maintenance, bureaucracy and documents, and offers an opt-in track-day / paddock module for motorcycles, scooters, cars and track machines. Fully localized in English and Italian.

---

## Features

- **Garage and wear tracking**: multi-vehicle garage with a dual-trigger wear engine and a traffic-light dashboard.
- **Logbook, bureaucracy and document vault**: service history, inspection/insurance/road tax/warranties and offline documents.
- **Track and paddock**: opt-in session logger, setup editor with diff vs. road baseline, comparisons and checklists.
- **Analytics, PDF and backup**: Swift Charts analytics, resale dossier PDF, full `.zip` backup and local notifications.
- **On-device Apple Intelligence (optional)**: OCR auto-fill and assistants, with manual fallbacks everywhere.

<details>
<summary>Garage and wear tracking</summary>

- **Motorcycles, scooters, cars and track machines**: guided 4-step onboarding wizard (motorcycles first) with automatic component presets and road baseline setup.
- **Studio vehicle visuals**: on-device `Vision` subject cutout, optional `.imagePlaygroundSheet` artwork, or dynamic-color vector silhouettes.
- **Dual-trigger wear engine**: tracks every component by usage (`km`, `mi`, `hours`, `cycles`), calendar time or tire heat cycles, whichever comes first; editable current wear, component deletion, seasonal tire-set swap/pause, vehicle seasonal storage and 180-day moving-average due-date projections.
- **Traffic-light dashboard and quick odometer**: Overdue / Upcoming / Healthy overview with 1-tap anti-typo odometer updates.

</details>

<details>
<summary>Logbook, bureaucracy and document vault</summary>

- **4-category service logbook**: Ordinary Service, General Maintenance, Unexpected Repair and Warranty, with batch component resets, active-warranty warnings, photo attachments, per-component last cost paid and filter chips.
- **Bureaucracy and cost tracking**: Inspection (Revisione 4+2y rule), Insurance (with policy pause/resume extension), Road Tax (Bollo) and Warranties, with costs aggregated into Analytics.
- **Offline document vault and quick wallet**: store PDF or photo copies of the registration certificate, insurance certificate, road tax receipt and inspection. Renewals archive previous certificates and history; open any document offline in 1 tap from the vehicle's Quick Documents button.

</details>

<details>
<summary>Track and paddock</summary>

Unlocked per vehicle for `Mixed Road + Track` and `Track Only` machines:

- **Track hub and pit mode session logger**: high-contrast, large-target logging with unit-aware hot/return tire pressures (`bar`/`psi`), temperatures (`°C`/`°F`), manual best lap, tire photos and heat-cycle tracking.
- **Accelerated wear multipliers**: idempotent track wear multipliers that never alter the real odometer.
- **16-parameter setup editor**: suspension, `0.1`-step tire pressures, electronics, share/clone setup, live gearing delta vs. road baseline and a front and rear sag calculator (static + dynamic).
- **Track day comparison and repeat day**: compare two track days side by side or duplicate one in 1 tap.
- **Paddock checklists**: `Track Ready` and `Back to Road` with Nm torque specifications.

</details>

<details>
<summary>Analytics, PDF and backup</summary>

- **Swift Charts analytics**: category breakdown, monthly spend trends, cost/unit KPIs and DIY/warranty savings estimates.
- **Resale dossier PDF**: bilingual (`en`/`it`) vehicle logbook PDF with a cover page, odometer chronology, on-time maintenance rate and full service history.
- **Full `.zip` backup and restore**: database, preferences, images, attachments and archived documents in one portable archive, with preview validation.
- **Local notifications**: offline scheduling capped at 60 pending alerts (seasonal-storage and policy-suspension aware) plus an optional odometer reminder.

</details>

<details>
<summary>On-device Apple Intelligence (optional)</summary>

- `FoundationModels` + `Vision` OCR auto-fill editable fields from Italian/EU registration certificates (`(A)` plate, `(B)` date, `(D.1)` brand, `(D.3)` model, `(E)` VIN) and insurance/road-tax PDFs or photos.
- Invoice OCR, natural-language Quick Entry, Setup Advisor, Pre-Circuit Briefing and Garage Insights, all on device, with manual fallbacks when Apple Intelligence is unavailable.

</details>

---

## Requirements

- iPhone or iPad on iOS / iPadOS 26 or later.
- Apple Intelligence is optional: without it, every feature falls back to manual entry.

## Install

Download **`Overstint-v<version>.ipa`** (e.g. `Overstint-v1.0.2.ipa`) from the [latest release](https://github.com/cesco89/Overstint/releases/latest), then sideload it with one of the methods below. Overstint uses a single bundle ID (`com.local.overstint`) with zero app extensions, so it needs only 1 App ID.

### LiveContainer (recommended)

LiveContainer runs apps as guests inside itself, so Overstint does not count toward the free account's 3-app limit or the 10 App IDs per week limit.

1. Install LiveContainer: either "LiveContainer + SideStore" (uses one free slot; with iloader or Impactor choose "LiveContainer+SideStore"; on Windows iTunes is needed) or standalone through SideStore/AltStore.
2. Trust the developer profile: Settings > General > VPN & Device Management.
3. Set up JIT-less signing: in SideStore sign in, connect LocalDevVPN, then My Apps > Refresh All; in LiveContainer Settings tap "Import Certificate from AltStore/SideStore", then "JIT-Less Mode Diagnose" > "Test JIT-Less Mode" (it must pass).
4. In LiveContainer tap **+** (top right), pick the downloaded `Overstint-v<version>.ipa`, then tap Overstint to run it.

To update, install the newer IPA the same way. Note: guest app data is not sandboxed from other LiveContainer guest apps.
See https://github.com/LiveContainer/LiveContainer and https://livecontainer.github.io/docs/installation .

### SideStore (alternative)

1. Install SideStore with iloader (USB, Apple Account, "Install SideStore (Stable)").
2. Trust the profile, and enable Developer Mode if asked.
3. Connect LocalDevVPN, sign in and refresh.
4. In My Apps tap **+** and pick the IPA.

Free account limits: 3 active apps including SideStore, 10 App IDs per 7 days, refresh within 7 days.
See https://docs.sidestore.io/docs/installation/install and https://docs.sidestore.io/docs/faq .

Sideloading steps change often: when in doubt, the linked official documentation wins.

## Privacy

No servers, no accounts, no analytics, no iCloud/CloudKit. AI and OCR run on device. Your data leaves the device only when you export it yourself (PDF, shared setup or `.zip` backup).

## Building from source

Requires a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen): run `xcodegen generate`, open `Overstint.xcodeproj` and build the `Overstint` scheme. The source of each release is the matching `v*` tag.

### Architecture

- **Platform**: iOS 26.0+ (`arm64`), Swift 6 (`SWIFT_STRICT_CONCURRENCY: complete`, `SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated`, `SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`).
- **Localization**: English (`en`, base) + Italian (`it`) via String Catalogs (`Resources/Localizable.xcstrings`, `Resources/InfoPlist.xcstrings`).
- **Project generation**: defined exclusively via XcodeGen (`project.yml`); `.xcodeproj` is generated in CI and gitignored.

### Repository layout

```text
.
├── LICENSE                             # GNU GPL v3
├── CONTRIBUTING.md                     # Contribution guide and workflow
├── project.yml                         # XcodeGen project definition (single source of truth)
├── Resources/
│   ├── Assets.xcassets/                # AppIcon, AccentColor & AuthorPhoto
│   ├── Localizable.xcstrings           # Bilingual (en / it) UI & domain strings
│   └── InfoPlist.xcstrings             # Bilingual (en / it) app & privacy strings
├── Sources/
│   ├── App/                            # App entry, root Liquid Glass TabView, router, preferences
│   ├── Models/                         # SwiftData @Model entities & enums
│   ├── Domain/                         # Pure-Swift engines (Wear, Projection, Bureaucracy, Track, Analytics, Presets)
│   ├── Services/                       # On-device AI (FoundationModels + Vision), PDF/ZIP Export, LocalMediaStore, Notifications
│   └── UI/                             # Modular SwiftUI views (Dashboard, Garage, Onboarding, ServiceLog, Analytics, Track)
├── Tests/                              # Swift Testing suites
├── scripts/
│   ├── validate-local.py               # Cross-platform pre-flight validator (Windows & CI)
│   ├── validate-local.ps1              # Windows PowerShell pre-flight validator
│   └── verify-ipa.py                   # Unsigned IPA structural verifier
└── .github/workflows/
    ├── ci-test.yml                     # macOS XcodeGen + iOS Simulator unit tests + zero-warning gate
    └── build-ipa.yml                   # Unsigned Release IPA build, self-check & GitHub Release publisher
```

### Local validation and CI

```powershell
# Run pre-flight localization, YAML, and Swift 6 guardrail checks locally
python scripts/validate-local.py
powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1

# Verify a downloaded IPA locally
python scripts/verify-ipa.py build/release/Overstint-v1.0.2.ipa --expect-version 1.0.2 --expect-build 3
```

- **`.github/workflows/ci-test.yml`**: validates catalogs, generates `Overstint.xcodeproj`, boots an iOS 26+ simulator on `macos-latest`, runs all Swift Testing suites and enforces a strict zero-warning gate.
- **`.github/workflows/build-ipa.yml`**: reads the version and build from `project.yml`, builds the unsigned Release archive, packages `Overstint-v<version>.ipa`, verifies it via `scripts/verify-ipa.py`, uploads the workflow artifact and publishes it to GitHub Releases on every `v*` tag (the tag must match `MARKETING_VERSION`).

## How it was built

Overstint was written with the help of Google Antigravity, Claude Code and the GSD (Get Shit Done) skill: https://github.com/toonight/get-shit-done-for-antigravity (MIT). The framework and planning files are kept local and are intentionally not in this repository; see [CONTRIBUTING.md](CONTRIBUTING.md) to set it up.

## Contributing

Bug reports, ideas and pull requests are welcome.
Read [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow, the project rules and how to validate your changes.

## Authors

- Francesco Rigamonti - [GitHub @cesco89](https://github.com/cesco89) · [Instagram @term0_](https://instagram.com/term0_)
- Co-author: SGA - [@sga95](https://github.com/sga95)

Credits are also shown in the app: Settings > About Overstint.

## License

Copyright (C) 2026 Francesco Rigamonti and contributors

Overstint is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY; see the [LICENSE](LICENSE) file for details.

Full text: https://www.gnu.org/licenses/gpl-3.0.html
