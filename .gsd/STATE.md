# STATE.md — Project Memory

> **Project**: Overstint
> **Current Phase**: Not started (ready for Phase 1)
> **Milestone**: v1.0
> **Last Updated**: 2026-12-02

## Current Position
- GSD initialized and project specification finalized.
- Git repository initialized locally.
- Ready to run `/plan 1` (or `/discuss-phase 1`) for Phase 1: Project Skeleton, Domain Core, Tests & CI-First Bootstrap.

## Active Constraints Reminder
- Windows local dev → XcodeGen (`project.yml`) → GitHub Actions (`macos-latest`) → SideStore (`Overstint-unsigned.ipa`).
- Single Bundle ID `com.local.overstint`, zero App Extensions, iOS 26.0–27, Swift 6 strict concurrency.
- 100% bilingual `en` (base) + `it` via String Catalogs; never leave hardcoded user-facing strings.
- Never use `ImageCreator` (use `.imagePlaygroundSheet` only).

## Next Action
- Run `/plan 1` to create Phase 1 execution plans.
