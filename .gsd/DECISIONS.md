# DECISIONS.md — Architecture Decision Records (ADR)

## ADR-001: CI-First Workflow on GitHub Actions from Phase 1
- **Date**: 2026-12-02
- **Status**: Accepted
- **Context**: Development happens on Windows without a local Mac or Xcode compiler, targeting Swift 6 and iOS 26–27 APIs.
- **Decision**: Connect the GitHub repository and enable `ci-test.yml` at the end of Phase 1 (instead of waiting until the final handover phase), paired with local Windows validation scripts for `Localizable.xcstrings` and `project.yml`.
- **Consequences**: Every phase is empirically compiled and tested on `macos-latest` before advancing; zero accumulated compiler debt at release time.

## ADR-002: XcodeGen as Single Source of Truth
- **Date**: 2026-12-02
- **Status**: Accepted
- **Context**: `.xcodeproj/project.pbxproj` cannot be safely maintained manually on Windows.
- **Decision**: Define the entire Xcode project via `project.yml` and regenerate `.xcodeproj` cleanly in CI; ignore `.xcodeproj` in `.gitignore`.
- **Consequences**: Clean diffs, reproducible builds, and deterministic target/localization configuration (`en` + `it`).

## ADR-003: SideStore-Ready Single-Target Architecture
- **Date**: 2026-12-02
- **Status**: Accepted
- **Context**: Free Apple IDs on SideStore are capped at 10 App IDs/week and lack APNs/iCloud/paid entitlements.
- **Decision**: Single Bundle ID `com.local.overstint`, zero App Extensions, local notifications only (`UNUserNotificationCenter`, capped at 60), 100% local SwiftData storage with `.zip` backup/restore.
- **Consequences**: Frictionless sideloading and 100% offline reliability (including at track paddocks).

## ADR-004: Protocol-Abstracted On-Device AI (`FoundationModels`)
- **Date**: 2026-12-02
- **Status**: Accepted
- **Context**: `FoundationModels` requires Apple Intelligence hardware and is unavailable on standard CI simulators.
- **Decision**: Wrap all `FoundationModels` calls behind `@Sendable` protocols in `LocalAIService` with explicit availability guards and locale-aware prompt instructions (`it`/`en`), and never use deprecated `ImageCreator` (only `.imagePlaygroundSheet`).
- **Consequences**: Business logic, parsing pipelines, and manual fallbacks are 100% testable in CI.

## ADR-005: Auto-Locale Preferences with Manual Overrides
- **Date**: 2026-12-02
- **Status**: Accepted
- **Context**: Overstint is natively bilingual (`en` + `it`) and used both on road and at track days.
- **Decision**: Automatically detect Currency, Pressure Unit (`bar`/`psi`), and Temperature Unit (`°C`/`°F`) from `Locale.current`, while allowing manual overrides in Settings.
- **Consequences**: Zero-config onboarding with full flexibility for riders/drivers using mixed gauges or traveling abroad.
