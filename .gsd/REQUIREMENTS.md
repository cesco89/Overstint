# REQUIREMENTS.md — Overstint

## Project Infrastructure & CI-First Pipeline

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-01 | `project.yml` (XcodeGen) defines single app target `Overstint` (`com.local.overstint`, iOS 26.0, Swift 6, zero extensions) and test target `OverstintTests`, with `en` base language and `knownRegions: [en, it]`. | SPEC Goal 6 | Pending |
| REQ-02 | `.github/workflows/ci-test.yml` generates project via XcodeGen and runs all unit tests on iOS simulator on every push/PR; `.github/workflows/build-ipa.yml` builds unsigned release `Overstint-unsigned.ipa` on `workflow_dispatch` or `v*` tags. | SPEC Goal 6 | Pending |
| REQ-03 | Local Windows validation script checks `Localizable.xcstrings` and `InfoPlist.xcstrings` JSON integrity and 100% `en`/`it` translation parity, plus `project.yml` syntax. | SPEC Goal 6 | Pending |
| REQ-04 | `Localizable.xcstrings` and `InfoPlist.xcstrings` cover 100% of user-facing strings, notifications, presets, privacy prompts, and PDF text in both `en` and `it`, verified by `LocalizationTests`. | SPEC Constraints | Pending |

## Data Models & Pure Domain Engines

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-05 | SwiftData models implement `Vehicle` (including seasonal storage state), `OdometerLog`, `MaintenanceComponent` (dual trigger, pause, track wear multiplier/bonus, heat cycles), `DocumentDeadline` (with policy suspension), `ServiceLog` (3-in-1), `TrackDay`, `TrackSession`, `VehicleSetup`, `TrackChecklist`/`ChecklistItem`, and `MediaAttachment`. | SPEC Goal 1–3 | Pending |
| REQ-06 | `WearEngine` computes effective weighted usage $\Delta u$ (respecting pause and `trackWearBonusUsage` without altering real odometer), usage % $U$, time % $T$, heat-cycle % $C$, dominant trigger, and traffic-light status (`.paused`, `.ok`, `.warning`, `.overdue`). | SPEC Goal 1, 3 | Pending |
| REQ-07 | `ProjectionEngine` computes daily usage velocity over a 180-day moving window (excluding vehicle seasonal storage intervals) and estimates earliest due date when $\ge 2$ logs span $\ge 7$ active days. | SPEC Goal 1 | Pending |
| REQ-08 | `BureaucracyEngine` handles automatic inspection scheduling (default 4+2y Italian end-of-month rule, freely editable), insurance pause/resume date extension, warranty coverage check (date + counter limit), and disables road bureaucracy defaults for `.trackOnly` vehicles. | SPEC Goal 2 | Pending |
| REQ-09 | `PresetFactory` generates localized (`en`/`it`) default maintenance components, road baseline setup, and track checklists tailored to vehicle type and `TrackUsageMode`. | SPEC Goal 1, 3 | Pending |
| REQ-10 | `TrackEngine` applies idempotent track wear multipliers ($\Delta u_{\text{extra}} = k_{\text{track}} \cdot (m - 1)$), increments tire heat cycles per session, and computes compact localized Setup Diffs against the vehicle's Road Baseline. | SPEC Goal 3 | Pending |

## Onboarding, Studio Visuals & Garage

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-11 | 4-step `AddVehicleWizardView` configures identity, usage mode (`Road Only` / `Mixed` / `Track Only`), visual style, maintenance plan (with optional AI advisor), bureaucracy/warranty (1-tap skip for `Track Only`), and summary/notifications. | SPEC Goal 1, 2 | Pending |
| REQ-12 | Studio visual pipeline supports on-device `Vision` subject cutout (`VNGenerateForegroundInstanceMaskRequest` saved as <= 1024px PNG in `LocalMediaStore`), optional `.imagePlaygroundSheet` (never `ImageCreator`), and dynamic-color SwiftUI vector silhouettes. | SPEC Goal 4 | Pending |
| REQ-13 | `GarageListView` and `VehicleDetailView` provide `Wear`, `Logbook`, `Deadlines & Specs`, and conditional `Track & Setup` tabs, plus seasonal tire-set swap/pause, vehicle seasonal storage toggle, insurance pause/resume sheet, and component detail view displaying part numbers, torque specs, purchase links, and automatic **Last Cost Paid** history. | SPEC Goal 1, 2 | Pending |

## Dashboard & Service Logging

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-14 | `DashboardView` ("Traffic Light") filters by all/single vehicle, prioritizes Overdue / Upcoming / Healthy (collapsible) items, and offers 1-tap `QuickOdometerSheet` with anti-typo validation and immediate wear/notification recalculation. | SPEC Goal 1 | Pending |
| REQ-15 | Global `AddServiceLogView` (3-in-1: `Ordinary`, `Unexpected Repair`, `Warranty`) supports batch component reset (clearing track bonus, pause accumulator, heat cycles), active-warranty warning on unexpected repairs, photo attachments, and filterable `Logbook` timeline. | SPEC Goal 2 | Pending |

## On-Device Bilingual AI

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-16 | `LocalAIService` abstracts `FoundationModels` behind `@Sendable` protocols for CI testability, checks `SystemLanguageModel.default.availability`, injects active language (`it`/`en`) into all prompts, and degrades cleanly to manual flows. | SPEC Goal 4 | Pending |
| REQ-17 | `SetupAdvisorAI`, `InvoiceParserAI` (`Vision` OCR `["it-IT", "en-US", "en-GB"]` -> `@Generable` `ParsedInvoiceData`), `QuickEntryAI`, `PaddockAssistantAI`, and `GarageInsightsAI` operate 100% offline in the active app language. | SPEC Goal 4 | Pending |

## Notifications, Analytics, PDF, Backup & Preferences

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-18 | `NotificationScheduler` performs deterministic wipe-and-reschedule (`overstint.alert.*`), prioritizes and caps pending local notifications at 60 (respecting paused components, suspended policies, and vehicle seasonal storage), and supports an optional periodic **"Update Odometer" reminder**. | SPEC Goal 5 | Pending |
| REQ-19 | `AnalyticsView` renders native Swift Charts (Ordinary vs. Unexpected vs. Bureaucracy vs. toggleable Track Season, spend over time), KPIs (total spend, cost/km or hour, DIY/warranty savings), and optional `GarageInsightsAI` card. | SPEC Goal 5 | Pending |
| REQ-20 | `PDFLogbookExporter` generates a localized (`en`/`it`) Vehicle Logbook PDF featuring a **Resale Dossier cover page** (cutout vehicle photo, chronological odometer history, on-time maintenance rate, warranty interventions) followed by full service records. | SPEC Goal 5 | Pending |
| REQ-21 | `BackupManager` exports and restores a complete `.zip` archive (versioned `database.json` + `media/` folder) with preview validation and automated `BackupRoundtripTests`. | SPEC Goal 5 | Pending |
| REQ-22 | `SettingsBackupView` provides automatic locale-detected **Currency**, **Pressure Unit** (`bar`/`psi`), and **Temperature Unit** (`°C`/`°F`) with manual overrides, iOS per-app language shortcut, notification preferences, AI/Vision status, and backup controls. | SPEC Goal 5 | Pending |

## Track & Paddock Module (Opt-In)

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-23 | `TrackHubView`, `TrackDayDetailView`, `SessionLoggerSheet` (Pit Mode: high contrast, >= 48–52pt touch targets, pressure/temp unit-aware, manual best lap, tire photos, AI voice/text note), `SetupEditorDiffView` (instant diff vs. Road Baseline), and `TrackChecklistView` (`Track Ready` / `Back to Road` with Nm torque specs). | SPEC Goal 3 | Pending |

## Quality Audit & SideStore Handover

| ID | Requirement | Source | Status |
|----|-------------|--------|--------|
| REQ-24 | Full Apple HIG audit (Liquid Glass navigation layer, Light/Dark mode, Dynamic Type, `sensoryFeedback`, `ContentUnavailableView`, zero Swift 6 warnings, 100% `LocalizationTests` pass). | SPEC Goal 6 | Pending |
| REQ-25 | Interactive handover guiding the user to run `build-ipa.yml`, download `Overstint-unsigned.ipa`, and install it on iPhone via SideStore. | SPEC Goal 6 | Pending |
