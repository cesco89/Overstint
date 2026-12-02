# ROADMAP.md — Overstint

> **Current Phase**: Not started
> **Milestone**: v1.0
> **Workflow Strategy**: CI-First (GitHub Actions `ci-test.yml` activated at the end of Phase 1 so every subsequent phase is compiled and tested on macOS before advancing).

## Must-Haves (from SPEC)
- [ ] Zero-friction multi-vehicle wear tracking with dual triggers, tire-set pause, vehicle seasonal storage, and moving-average projections.
- [ ] Complete 3-in-1 service logbook (with last-cost history per component), bureaucracy (4+2y inspection, insurance pause/resume), and warranty tracking.
- [ ] Opt-in Track & Paddock module with Pit Mode UI, wear multipliers, heat cycles, Setup Diff vs. Road Baseline, and Nm checklists.
- [ ] 100% on-device bilingual AI (`FoundationModels` + `Vision`) and Studio Visuals (cutout + `.imagePlaygroundSheet` + silhouettes) with manual fallbacks.
- [ ] Deterministic local notifications (<= 60 + optional odometer reminder), Swift Charts analytics, auto/manual currency & unit settings, Resale Dossier PDF, and `.zip` backup/restore.
- [ ] 100% `en` + `it` String Catalog localization verified locally on Windows and in CI.
- [ ] SideStore-ready `Overstint-unsigned.ipa` built on GitHub Actions (`macos-latest`) with zero App Extensions.

## Phases

### Phase 1: Project Skeleton, Domain Core, Tests & CI-First Bootstrap
**Status**: ⬜ Not Started
**Objective**: Establish the `XcodeGen` project (`project.yml`), `.gitignore`, bilingual String Catalogs (`en` + `it`), Windows local validation script, GitHub Actions workflows (`ci-test.yml`, `build-ipa.yml`), all SwiftData models, core pure-Swift domain engines (`WearEngine`, `ProjectionEngine`, `BureaucracyEngine`, `TrackEngine`, `PresetFactory`), full unit test suite (including `LocalizationTests`), and connect the GitHub repository so CI compiles and passes on `macos-latest` immediately.
**Requirements**: REQ-01, REQ-02, REQ-03, REQ-04, REQ-05, REQ-06, REQ-07, REQ-08, REQ-09, REQ-10

### Phase 2: Onboarding Wizard, Studio Vehicle Visuals & Garage
**Status**: ⬜ Not Started
**Objective**: Build the 4-step `AddVehicleWizardView`, `LocalMediaStore`, `VehicleCutoutService` (`Vision`), `.imagePlaygroundSheet` integration, `VehicleSilhouettes`, `VehicleHeroCard`, `GarageListView`, `VehicleDetailView` (Wear, Deadlines & Specs, tire-set pause/swap, vehicle seasonal storage, insurance pause/resume), and `ComponentDetailView` (specs, part numbers, torque, and Last Cost Paid history).
**Requirements**: REQ-11, REQ-12, REQ-13

### Phase 3: Traffic-Light Dashboard, Quick Odometer & 3-in-1 Service Logbook
**Status**: ⬜ Not Started
**Objective**: Deliver the daily-driver UX: `DashboardView` ("Traffic Light" priority sections + vehicle filter), `QuickOdometerSheet` with anti-typo validation, global `AddServiceLogView` (`Ordinary`, `Unexpected Repair`, `Warranty`) with batch component resets and warranty warnings, `ServiceLogDetailView`, and filterable `Logbook` tab.
**Requirements**: REQ-14, REQ-15

### Phase 4: On-Device Bilingual AI (`FoundationModels` + `Vision` OCR)
**Status**: ⬜ Not Started
**Objective**: Implement protocol-abstracted `LocalAIService` (locale-aware `it`/`en`, availability guard, CI-testable mocks), `SetupAdvisorAI` (onboarding), `InvoiceParserAI` (`Vision` OCR IT/EN -> `@Generable`), and `QuickEntryAI` (natural language -> `ServiceLog` + component matching) with seamless manual fallbacks.
**Requirements**: REQ-16, REQ-17

### Phase 5: Notifications, Analytics, Resale Dossier PDF, Backup `.zip` & Settings
**Status**: ⬜ Not Started
**Objective**: Build `NotificationScheduler` (deterministic <= 60 cap + seasonal storage/suspension awareness + optional periodic odometer reminder), `AnalyticsView` (Swift Charts + KPIs + `GarageInsightsAI`), `PDFLogbookExporter` (localized with Resale Dossier cover page), `BackupManager` (`.zip` export/import + `BackupRoundtripTests`), and `SettingsBackupView` (auto/manual currency, `bar`/`psi`, `°C`/`°F`, per-app language shortcut).
**Requirements**: REQ-18, REQ-19, REQ-20, REQ-21, REQ-22

### Phase 6: Track & Paddock Module (Opt-In per Vehicle)
**Status**: ⬜ Not Started
**Objective**: Deliver the complete paddock experience for `Mixed Road + Track` and `Track Only` vehicles: `TrackHubView`, `TrackDayDetailView`, Pit Mode `SessionLoggerSheet` (high contrast, large touch targets, unit-aware pressures/temps, tire photos, `PaddockAssistantAI` voice/text note + pre-circuit briefing), `SetupEditorDiffView` (instant Diff vs. Road Baseline), `TrackChecklistView` (`Track Ready` / `Back to Road` with Nm torque specs), plus Track Season integration in `AnalyticsView` and `BackupManager`.
**Requirements**: REQ-23

### Phase 7: Apple HIG Polish, Bilingual Audit & Swift 6 Verification
**Status**: ⬜ Not Started
**Objective**: Achieve first-party Apple quality across `en` and `it`: full `Localizable.xcstrings` & `InfoPlist.xcstrings` audit, Liquid Glass navigation polish, Light/Dark mode & Dynamic Type pass, `sensoryFeedback`, `ContentUnavailableView`, accessibility labels, and zero Swift 6 warnings in `ci-test.yml`.
**Requirements**: REQ-24

### Phase 8: Release Build & Interactive SideStore Handover
**Status**: ⬜ Not Started
**Objective**: Run final pre-flight verification, trigger `build-ipa.yml` (manual dispatch / `v1.0.0` release tag), verify `Overstint-unsigned.ipa` artifact generation, and guide the user step-by-step through downloading and installing **Overstint** on their iPhone via SideStore.
**Requirements**: REQ-25
