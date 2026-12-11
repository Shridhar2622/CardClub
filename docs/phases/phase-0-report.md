# Phase 0 Report: Foundation

- **Phase:** 0 — Foundation
- **Branch:** `phase-0-foundation`
- **Status:** Awaiting sign-off
- **Date:** 2026-12-11

## 1. What Was Built

- **Git repository & branches:** Initialized `main` with foundational docs and `.gitignore`, then branched `phase-0-foundation`.
- **Dart pub workspace:** Added root `pubspec.yaml` (`cardclub_workspace`) and root `analysis_options.yaml` (strict type checks + `avoid_print` and core lints).
- **Four pure-Dart package skeletons:**
  - `packages/shared_models`
  - `packages/card_engine`
  - `packages/game_engine`
  - `packages/networking`
  Each has `resolution: workspace`, zero Flutter dependencies/imports, a placeholder library file, and a passing smoke test.
- **Empty Flutter app (`apps/cardclub`):** Created with `flutter create --org com.cardclub --platforms android --project-name cardclub apps/cardclub`, wired into the workspace (`resolution: workspace`), provisional Android `applicationId` set to `com.cardclub.app` in `apps/cardclub/android/app/build.gradle.kts`, and empty feature directories created under `lib/features/{role_select,lobby,table_view,hand_view}` (`.gitkeep`).
- **CI workflow:** Added `.github/workflows/ci.yml` to run `flutter pub get`, `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `flutter analyze --fatal-infos`, `dart test` across all 4 packages, and `flutter test` on `apps/cardclub`.
- **Foundational docs:** Preserved `AGENTS.md`, `docs/adr/0001-architecture.md`, `docs/protocol.md`, `docs/phases/phase-0-plan.md`, and updated `docs/PHASES.md`.

## 2. Deviations from Plan

- **Android `applicationId`:** Set `applicationId = "com.cardclub.app"` per your confirmation (instead of the `flutter create` default `com.cardclub.cardclub`).
- **CI execution:** `.github/workflows/ci.yml` is written and all its commands were verified locally, but live GitHub Actions execution has not run yet because the repository is local-only for now.

## 3. Verification Results

All checks were run after the final edit:

| Check | Result | Notes |
|---|---|---|
| `dart format --output=none --set-exit-if-changed .` | Passed | 10 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 1/1 (`Counter increments smoke test`) |
| `dart test packages/shared_models` | Passed | 1/1 (`shared_models smoke test`) |
| `dart test packages/card_engine` | Passed | 1/1 (`card_engine smoke test`) |
| `dart test packages/game_engine` | Passed | 1/1 (`game_engine smoke test`) |
| `dart test packages/networking` | Passed | 1/1 (`networking smoke test`) |

## 4. Known Issues / Notes

- **CI remote pending:** Once you create a GitHub repository and push `phase-0-foundation` (or `main`), GitHub Actions will execute `.github/workflows/ci.yml` remotely.
- **No ADRs added beyond `0001-architecture.md`:** No additional architectural decisions were needed in Phase 0.

## 5. Manual Checklist for Sign-Off

- [ ] Review the repo structure and `.github/workflows/ci.yml`.
- [ ] Confirm Phase 0 is approved before starting Phase 1 (Network spike).
