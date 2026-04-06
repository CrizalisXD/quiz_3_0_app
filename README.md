# quiz_3_0_app — Engineering README (Safety Net)

This README establishes a stable, reproducible baseline for development and testing. It mirrors AGENTS.md rules and lists the exact commands to verify the project health locally.

## Project Baseline (2026‑04‑06)
- Source of truth for stability:
  - Unit/Widget/Golden tests: `flutter test`
  - macOS smoke tests: `integration_test/infra_startup_smoke_test.dart` and `integration_test/app_smoke_test.dart` run via helper script.
- Today’s verified baseline:
  - `flutter test` — green
  - `tool/macos_integration_smoke.sh macos` — green

## Prerequisites
- Flutter SDK: stable channel (tested with Flutter 3.38.x)
- macOS with Xcode for desktop/iOS toolchains
- Android SDK/Chrome are optional for this baseline

Quick environment check:
```
flutter doctor -v
```

## Install Dependencies
```
flutter pub get
```

## Test Matrix
- Fast baseline:
```
flutter test
```
- macOS integration smoke (runs files separately to avoid flakiness):
```
tool/macos_integration_smoke.sh macos
```
- Forbidden as default (keep CI stable):
  - `flutter test integration_test -d macos`
  - Parallel multi‑file integration runs
  - Broad verbose diagnosis loops без сужения области

## Data & Persistence Policy (Compatibility Notes)
- Short term: SharedPreferences remains the boundary for small settings/flags only.
- Game state (progress, sessions, rewards) will migrate to a proper store (Isar/Hive/Drift) in future PRs.
- Introduce a schema version key in local storage:
  - Key: `appDataSchemaVersion`
  - Semantics: gates migrations and safe reads of legacy JSON.
- Domain code should work with typed models; JSON/Map allowed only at persistence boundaries.
- This PR does not change runtime data format — it documents the policy to reduce future risk.

## Repository Conventions (Minimum)
- Branch prefix: `codex/` (e.g., `codex/pr1_readme_safety_net_2026_04`).
- Small, reviewable PRs; each ends with updated README/docs when behavior changes.
- Always include in PR description:
  1) Root cause
  2) Files changed
  3) Exact verify commands
  4) External/blocking factors

## Troubleshooting
- Android SDK missing: non‑blocking for macOS baseline.
- Chrome missing: non‑blocking unless targeting web.
- If macOS smoke fails due to Flutter cache permissions, rerun via project helper (it will request the right permissions in CI/dev environments):
```
tool/macos_integration_smoke.sh macos
```

## File Map (quick)
- Tests: `test/` and `integration_test/`
- Smoke runner: `tool/macos_integration_smoke.sh`
- Project rules: `AGENTS.md`
- Navigation registry: `lib/core/navigation/nav_routes.dart` (tests enforce consistency)
- Navigation doc: `docs/Navigation.md`
