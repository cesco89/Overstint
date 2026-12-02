# STATE.md — Project Memory

> **Project**: Overstint
> **Current Phase**: 1 (Project Skeleton, Domain Core, Tests & CI-First Bootstrap)
> **Milestone**: v1.0
> **Last Updated**: 2026-12-02

## Current Position
- **Phase**: 1
- **Task**: Planning complete (9 plans across 5 waves, plan-checker PASS)
- **Status**: Ready for execution

## Active Constraints Reminder
- Windows local dev → XcodeGen (`project.yml`) → GitHub Actions (`macos-latest` / `macos-26`) → SideStore (`Overstint-unsigned.ipa`).
- Single Bundle ID `com.local.overstint`, zero App Extensions, iOS 26.0–27, Swift 6 strict concurrency (`SWIFT_DEFAULT_ACTOR_ISOLATION: nonisolated`).
- 100% bilingual `en` (base) + `it` via String Catalogs; never leave hardcoded user-facing strings.
- Never use `ImageCreator` (use `.imagePlaygroundSheet` only).

## Next Steps
1. `/execute 1` — Execute all 9 Phase 1 plans across 5 waves (ending with interactive GitHub CI-First bootstrap).
