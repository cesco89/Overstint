# Contributing to Overstint

Thanks for your interest! Bug reports, ideas and pull requests are all welcome. Issues can be written in Italian or English.

## Prerequisites

- To build and test: macOS with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`xcodegen generate`, scheme `Overstint`).
- On Windows (no Swift toolchain): edit the sources, then run `python scripts/validate-local.py` (or `scripts/validate-local.ps1`). Compilation and tests run only on CI (`.github/workflows/ci-test.yml`): push a branch or open a pull request and read the CI log.

## Workflow (GSD)

Overstint is developed with the GSD (Get Shit Done) spec-driven workflow:

SPEC -> PLAN -> EXECUTE -> VERIFY -> COMMIT

Install GSD in your local clone from https://github.com/toonight/get-shit-done-for-antigravity (clone the template or use `/install`; it works with the Antigravity IDE or Claude Code). The framework folders and `.gsd/` are gitignored and stay local: never commit them.

## Branches and commits

- One branch per phase or feature, created from `main`.
- One commit per task, with messages in the form `type(scope): description`.
- Stage only the files of the task with `git add <file>`; never use `git add -A`.
- Run `python scripts/validate-local.py` before each commit; it must print `Validation PASSED`.
- Open the pull request against `main`. CI must be green and report `Zero project warnings.`
- Release IPAs are built only from `v*` tags.

## Project constraints

### Localization

- Every user-visible string lives in `Resources/Localizable.xcstrings` with en + it, accessed via `L10n.string` / `L10n.format`.
- Names, handles and URLs are not translated (`Text(verbatim:)`).
- Keep the catalog as is: CRLF in a Windows checkout, keys unsorted; insert entries without reformatting or sorting.
- `%lld` placeholders take `Int64(...)` arguments.
- Use `L10n.displayLocale(for:)` to show dates and numbers, `L10n.locale(for:)` only to parse.

### Swift 6

- Strict concurrency `complete`, default actor isolation `nonisolated`, warnings treated as errors.
- `@Model` types are never `@unchecked Sendable`.
- No closures or views inside a ternary expression.

### FoundationModels

- `@Generable` types stay internal.
- Every `LanguageModelSession` is bounded (timeout or cancellation through `OnDeviceAIRequest`).
- Never use `ImageCreator` (enforced by the validator).
- No `PhotosPicker` inside a `Menu`.

### Tests

- Swift Testing, synthetic fixtures only (no real plates, VINs, names or documents).
- No dependency on the simulator region.

### UI

- Apple Human Interface Guidelines, 44 pt touch targets, Dynamic Type, VoiceOver labels, dark mode.

### Privacy

- No network services, analytics or accounts.

## Co-authors in the About screen

At each release, refresh the static co-author list in `Sources/App/AboutInfo.swift` with:

```sh
gh api repos/cesco89/Overstint/contributors --jq '.[].login'
```

The owner is excluded from the list.

## License of contributions

By submitting a contribution you agree that it is licensed under the GNU General Public License v3 (or any later version) of this project (inbound = outbound). See [LICENSE](LICENSE).
