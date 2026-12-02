---
phase: 1
plan: 9
wave: 5
depends_on:
  - "7"
  - "8"
files_modified:
  - README.md
autonomous: false
gap_closure: false
user_setup:
  - service: github
    why: "Host the Overstint repository and run CI tests on macOS GitHub Actions runners (ADR-001)"
    dashboard_config:
      - task: "Create empty repository named Overstint under GitHub account cesco89 (DO NOT check Add a README, .gitignore, or License)"
        location: "https://github.com/new"
must_haves:
  truths:
    - "Local validation script passes 100% with zero warnings or errors across project.yml, workflows, and bilingual .xcstrings catalogs"
    - "Git local repository is on branch main with zero .xcodeproj or temporary files staged/committed"
    - "GitHub repository cesco89/Overstint exists and .github/workflows/ci-test.yml executes and passes on macos-latest"
  artifacts:
    - "README.md"
  key_links:
    - "Local git remote origin connects to GitHub repository Overstint and triggers .github/workflows/ci-test.yml on push to main"
---

# Plan 1.9: Pre-Flight Documentation, Git Bootstrap & CI-First Verification

<objective>
Finalize Phase 1 repository hygiene (`README.md`), run the full local pre-flight validation suite, prepare the clean `main` branch commit, and guide the user (`cesco89`) interactively through creating the GitHub repository, pushing `main`, and confirming `ci-test.yml` passes on `macos-latest`.

Purpose: Activate the CI-First feedback loop at the end of Phase 1 (ADR-001) so every subsequent phase compiles and passes automated Swift Testing on real macOS Xcode 26 runners.
Output: `README.md`, clean `main` commit, live GitHub Actions `ci-test.yml` green run.
</objective>

<context>
Load these files for context:
- .gsd/SPEC.md
- .gsd/DECISIONS.md
- .gsd/ROADMAP.md
- scripts/validate-local.ps1
- .github/workflows/ci-test.yml
</context>

<tasks>

<task type="auto">
  <name>Create README.md, run pre-flight validation, and commit main branch locally</name>
  <files>
    README.md
  </files>
  <action>
    1. Create a concise `README.md` documenting:
       - Overstint overview (100% local iOS 26–27 Swift 6 / SwiftUI Liquid Glass / SwiftData multi-vehicle maintenance & track-day manager).
       - Architecture highlights (single Bundle ID `com.local.overstint`, zero App Extensions, XcodeGen `project.yml`, bilingual `en`/`it` String Catalogs).
       - Local Windows validation commands (`powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1` and `python scripts/validate-local.py`).
       - GitHub Actions CI (`ci-test.yml`) and unsigned SideStore build (`build-ipa.yml`).
    2. Run `scripts/validate-local.ps1` (and `python scripts/validate-local.py` if Python is installed) to confirm 100% pre-flight pass.
    3. Verify Git readiness (`git branch -M main`, check `git status` contains zero `.xcodeproj`/`DerivedData`/`.ipa`, check `git config user.name` and `git config user.email`):
       - If Git `user.name` and `user.email` are configured, stage all files (`git add .`) and create a clean commit (`git commit -m "chore(phase-1): bootstrap Overstint skeleton, models, domain engines, and tests"`).
       - If `user.name` or `user.email` is not set yet, do NOT invent fake values; stage files or keep working tree clean and surface exact `git config` commands in the checkpoint step.

    AVOID: Force-pushing, inventing unconfigured Git credentials, committing `.xcodeproj`/build artifacts, or claiming CI passed before the user pushes and confirms `ci-test.yml`.
  </action>
  <verify>
    powershell -ExecutionPolicy Bypass -File scripts/validate-local.ps1; $st = git status --short; if ($st -match '\.xcodeproj|DerivedData|\.ipa') { throw 'Forbidden build artifact detected' }; git branch --show-current
  </verify>
  <done>
    `README.md` exists, `scripts/validate-local.ps1` passes with exit code 0, branch `main` has zero forbidden artifacts, and commit/Git-config status is verified.
  </done>
</task>

<task type="checkpoint:human-verify" gate="blocking">
  <name>CI-First Bootstrap: Create GitHub repo, push main, and verify ci-test.yml passes on macos-latest</name>
  <what-built>
    Complete Phase 1 codebase: `project.yml`, `.gitignore`, `README.md`, `Assets.xcassets`, bilingual `Localizable.xcstrings` + `InfoPlist.xcstrings` (`en`/`it`), `scripts/validate-local.*`, `.github/workflows/ci-test.yml` & `build-ipa.yml`, 11 SwiftData models, `OverstintApp` + `AppRouter`, 5 pure-Swift domain engines (`WearEngine`, `ProjectionEngine`, `BureaucracyEngine`, `TrackEngine`, `PresetFactory`), and 6 Swift Testing suites (`WearEngineTests`, `ProjectionEngineTests`, `BureaucracyEngineTests`, `TrackEngineTests`, `PresetFactoryTests`, `LocalizationTests`).
  </what-built>
  <how-to-verify>
    Guide the user (`cesco89`) step-by-step through the CI-First GitHub bootstrap:
    1. If `git config user.name` / `user.email` was not configured locally, run the exact `git config` commands provided and commit.
    2. Open https://github.com/new signed in as `cesco89`:
       - Repository name: `Overstint`
       - Visibility: Private (or Public, user preference)
       - IMPORTANT: Leave **"Add a README file"**, **".gitignore"**, and **"License"** UNCHECKED!
    3. Connect remote and push `main`:
       - `git remote add origin https://github.com/cesco89/Overstint.git` (or SSH if configured)
       - `git push -u origin main`
    4. Open the **Actions** tab on `https://github.com/cesco89/Overstint/actions` and watch **CI Test** (`ci-test.yml`) run on `macos-latest`.
    5. Confirm whether `ci-test.yml` turned green (or paste any error log here so any Xcode 26 / Swift 6 compiler or test issue is fixed immediately before advancing to Phase 2).
  </how-to-verify>
  <resume-signal>
    Reply with "CI green" once ci-test.yml passes on GitHub Actions, or paste the failure log if anything failed on macos-latest.
  </resume-signal>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] `scripts/validate-local.ps1` exits 0 locally on Windows.
- [ ] `cesco89/Overstint` exists on GitHub with `main` pushed and `ci-test.yml` green on `macos-latest`.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
- [ ] CI-First workflow active and green on macOS runner
</success_criteria>
