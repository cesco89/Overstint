# Overstint

**Overstint** is a 100% local, privacy-first, Apple-native iOS 26–27 application built with **Swift 6**, **SwiftUI (Liquid Glass)**, and **SwiftData** for multi-vehicle maintenance tracking, bureaucracy & document management, and opt-in track-day / paddock engineering (motorcycles, scooters, cars, and track machines).

> **Download**: Grab the latest ready-to-sideload **`Overstint-unsigned.ipa`** directly from the [GitHub Releases](../../releases/latest) page and install it via **SideStore** or **LiveContainer** (single Bundle ID `com.local.overstint`, zero App Extensions).

---

## Key Features

### 1. Zero-Friction Multi-Vehicle Wear & Garage
- **Motorcycles, Scooters, Cars & Track Machines**: Guided 4-step onboarding wizard proposing motorcycles first, with automatic component presets and road baseline setup.
- **Studio Vehicle Visuals**: On-device `Vision` subject cutout (`VNGenerateForegroundInstanceMaskRequest`), optional `.imagePlaygroundSheet` artwork, or crisp dynamic-color vector silhouettes.
- **Real-Time Dual-Trigger Wear Engine**: Tracks every component by usage (`km`, `mi`, `hours`, `cycles`), calendar time, or tire heat cycles — whichever comes first — with editable current wear, component deletion (active & paused), seasonal tire-set swap/pause, vehicle seasonal storage (winter layup), and 180-day moving-average due-date projections.
- **Traffic-Light Dashboard & Quick Odometer**: At-a-glance Overdue / Upcoming / Healthy overview with 1-tap anti-typo odometer updates.

### 2. Complete Service Logbook, Bureaucracy & Offline Document Vault
- **4-Category Service Logbook**: Record *Ordinary Service*, *General Maintenance*, *Unexpected Repair*, and *Warranty* interventions with batch component resets, active-warranty warnings, photo attachments, automatic **Last Cost Paid** history per component, and scrollable filter chips.
- **Bureaucracy & Cost Tracking**: Manage *Inspection (Revisione 4+2y rule)*, *Insurance (with policy pause/resume extension)*, *Road Tax (Bollo)*, and *Warranties* — all with editable costs automatically aggregated into Analytics.
- **Offline Document Vault & 1-Tap Quick Wallet**: Upload and store **PDF or Photo** copies of your **Registration Certificate (Libretto di Circolazione)**, **Insurance Certificate**, **Road Tax Receipt**, and **Inspection** directly inside the app. Renewing a document automatically archives previous certificates and cost/expiry history so nothing is ever lost. Open any document offline in 1 tap from the vehicle's **Quick Documents** toolbar button.
- **Optional On-Device Apple Intelligence (`FoundationModels` + `Vision` OCR)**:
  - Auto-fills editable fields from Italian/EU registration certificates (`(A)` plate, `(B)` date, `(D.1)` brand, `(D.3)` model, `(E)` 17-char VIN) and insurance/road-tax PDFs or photos.
  - Invoice OCR, natural-language Quick Entry, Setup Advisor, Pre-Circuit Briefing, and Garage Insights — 100% on-device with seamless manual fallbacks when Apple Intelligence is unavailable.

### 3. Opt-In Track & Paddock Pro Module
Unlocked per vehicle for `Mixed Road + Track` and `Track Only` machines:
- **Track Hub & Pit Mode Session Logger**: High-contrast, large touch-target session logging with unit-aware hot/return tire pressures (`bar`/`psi`), temperatures (`°C`/`°F`), manual best lap, tire photos, and heat-cycle tracking.
- **Accelerated Wear Multipliers**: Applies idempotent track wear multipliers to components without altering the vehicle's real odometer.
- **16-Parameter Setup Editor & Live Diff vs. Road Baseline**: Suspension clicks/preload/fork height, `0.1`-step tire pressures, electronics, **Share Setup**, **Clone Setup**, live **Gearing % Delta vs. Road Baseline**, and an interactive **Front & Rear Sag Calculator (Static + Dynamic)**.
- **Track Day Comparison & Repeat Day**: Compare any two track days side-by-side (best lap delta, weather/asphalt temp, hot pressures, setup diff) or duplicate a track day in 1 tap.
- **Paddock Checklists**: `Track Ready` and `Back to Road` checklists with Nm torque specifications.

### 4. Analytics, PDF Resale Dossier & Full `.zip` Backup
- **Native Swift Charts Analytics**: Category breakdown (Ordinary, Unexpected Repair, Bureaucracy, toggleable Track Season), monthly spend trends, cost/unit KPIs, and DIY/warranty savings estimates.
- **Localized Resale Dossier PDF**: Export a bilingual (`en`/`it`) Vehicle Logbook PDF with a Resale Dossier cover page (vehicle cutout, odometer chronology, on-time maintenance rate, and full service history).
- **Full `.zip` Backup & Restore**: Exports the complete SwiftData database, user preferences, vehicle hero images, cutouts, attachments, and archived PDF/photo documents into a single portable `.zip` archive with preview validation and full restore.
- **Deterministic Local Notifications**: Offline `UNUserNotificationCenter` scheduling capped at 60 pending alerts (seasonal-storage and policy-suspension aware) plus an optional periodic odometer reminder.

---

## Installation (SideStore / LiveContainer)

1. Download **`Overstint-unsigned.ipa`** from the latest [GitHub Release](../../releases/latest).
2. Open **SideStore** (or **LiveContainer**) on your iPhone → tap **`+`** → select `Overstint-unsigned.ipa`.
3. Overstint uses a single Bundle ID (`com.local.overstint`) with **zero App Extensions**, consuming only **1 App ID** on a free Apple ID.

---

## Architecture & Development

- **Platform**: iOS 26.0–27 (`arm64`), Swift 6 (`SWIFT_STRICT_CONCURRENCY: complete`, `SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated`, `SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`).
- **Localization**: 100% bilingual **English (`en`, base)** + **Italian (`it`)** via Apple String Catalogs (`Resources/Localizable.xcstrings`, `Resources/InfoPlist.xcstrings`).
- **Project Generation**: Defined exclusively via **XcodeGen** (`project.yml`); `.xcodeproj` is generated cleanly in CI and gitignored.
- **Privacy**: Zero servers, zero accounts, zero analytics SDKs, zero iCloud/CloudKit dependencies.

### Repository Layout

```text
.
├── project.yml                         # XcodeGen project definition (single source of truth)
├── Resources/
│   ├── Assets.xcassets/                # AppIcon & AccentColor
│   ├── Localizable.xcstrings           # 100% bilingual (en / it) UI & domain strings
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

### Local Validation & CI

```powershell
# Run pre-flight localization, YAML, and Swift 6 guardrail checks locally
python scripts/validate-local.py
powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1

# Verify a downloaded IPA locally
python scripts/verify-ipa.py build/release/Overstint-unsigned.ipa --expect-version 1.0.1
```

- **`.github/workflows/ci-test.yml`**: Validates catalogs, generates `Overstint.xcodeproj`, boots an iOS 26+ simulator on `macos-latest`, runs all Swift Testing suites, and enforces a strict zero-warning gate.
- **`.github/workflows/build-ipa.yml`**: Builds the unsigned Release archive, packages `Overstint-unsigned.ipa`, verifies structure via `scripts/verify-ipa.py`, uploads the workflow artifact, and automatically publishes `Overstint-unsigned.ipa` to **GitHub Releases** on every `v*` tag.
