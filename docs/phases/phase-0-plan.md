# Phase 0 Plan: Foundation

- **Phase:** 0 — Foundation
- **Status:** Draft — awaiting approval
- **Branch:** `phase-0-foundation` (branched from `main`)

## 1. Goal

Establish the CardClub monorepo scaffold, Dart pub workspace, four empty packages (`shared_models`, `card_engine`, `game_engine`, `networking`), empty Flutter application (`apps/cardclub`), GitHub Actions CI (`analyze` + `test` on every push), and foundational project documentation (`AGENTS.md`, `docs/adr/0001-architecture.md`, `docs/protocol.md`, `docs/PHASES.md`).

## 2. Scope

### In Scope
- Initialize Git repository (`main` branch) and create `phase-0-foundation` branch with `.gitignore`.
- Root `pubspec.yaml` configured as a Dart pub workspace and root `analysis_options.yaml`.
- Empty package skeletons for:
  - `packages/shared_models` (pure Dart, no Flutter)
  - `packages/card_engine` (pure Dart, no Flutter)
  - `packages/game_engine` (pure Dart, no Flutter)
  - `packages/networking` (Dart)
- Each package includes a minimal placeholder library file and a passing smoke test.
- Empty Flutter app skeleton at `apps/cardclub` (v1 Android target) wired into the workspace, with a passing default smoke test.
- GitHub Actions workflow `.github/workflows/ci.yml` running formatting check, static analysis, and tests on every push and pull request.
- Foundational documentation reviewed and finalized.

### Out of Scope
- Any real card, game, networking, or session logic (Phase 1–3).
- Adding feature dependencies (`riverpod`, `freezed`, `drift`, `go_router`, `qr_flutter`, `mobile_scanner`, `flutter_foreground_task`, etc.) before their respective phases.
- UI screens beyond the default empty Flutter placeholder.

## 3. Target Repo Scaffold

```text
cardclub/
├── .github/
│   └── workflows/
│       └── ci.yml
├── .gitignore
├── AGENTS.md
├── analysis_options.yaml
├── pubspec.yaml                   # Dart pub workspace root
├── apps/
│   └── cardclub/                  # Single role-based Flutter app
│       ├── lib/
│       │   ├── main.dart
│       │   └── features/          # Empty feature dirs: role_select, lobby, table_view, hand_view
│       ├── test/
│       └── pubspec.yaml
├── packages/
│   ├── shared_models/             # Pure Dart (no Flutter)
│   │   ├── lib/shared_models.dart
│   │   ├── test/shared_models_test.dart
│   │   └── pubspec.yaml
│   ├── card_engine/               # Pure Dart (no Flutter)
│   │   ├── lib/card_engine.dart
│   │   ├── test/card_engine_test.dart
│   │   └── pubspec.yaml
│   ├── game_engine/               # Pure Dart (no Flutter)
│   │   ├── lib/game_engine.dart
│   │   ├── test/game_engine_test.dart
│   │   └── pubspec.yaml
│   └── networking/                # Pure Dart
│       ├── lib/networking.dart
│       ├── test/networking_test.dart
│       └── pubspec.yaml
└── docs/
    ├── adr/
    │   └── 0001-architecture.md
    ├── phases/
    │   ├── phase-0-plan.md
    │   └── phase-0-report.md      # Written at Step 4
    ├── PHASES.md
    └── protocol.md
```

## 4. Tasks

- [ ] **Task 0.1 — Environment & Git setup:** Verify `dart` and `flutter` SDKs are installed and on `PATH`. Initialize `git` on `main`, commit initial Phase 0 docs, and create branch `phase-0-foundation`. Add root `.gitignore`.
- [ ] **Task 0.2 — Workspace root configuration:** Create root `pubspec.yaml` (Dart pub workspace) and `analysis_options.yaml` (strict lints including `avoid_print`).
- [ ] **Task 0.3 — Pure Dart package skeletons:** Create `packages/shared_models`, `packages/card_engine`, `packages/game_engine`, and `packages/networking` with `resolution: workspace`, minimal placeholder exports, and smoke tests. Verify zero Flutter dependencies in `shared_models`, `card_engine`, and `game_engine`.
- [ ] **Task 0.4 — Empty Flutter app skeleton:** Create `apps/cardclub` via `flutter create`, configure `resolution: workspace`, create empty `lib/features/{role_select,lobby,table_view,hand_view}` directories (`.gitkeep`), and verify default smoke test passes.
- [ ] **Task 0.5 — CI workflow:** Create `.github/workflows/ci.yml` to run `flutter pub get`, `dart format --output=none --set-exit-if-changed .`, `dart analyze`, `flutter analyze`, `dart test` (for packages), and `flutter test` (for `apps/cardclub`) on every push and pull request.
- [ ] **Task 0.6 — Verify & Report:** Run full local verification (`dart analyze`, `flutter analyze`, `dart test`, `flutter test`), write `docs/phases/phase-0-report.md`, and update `docs/PHASES.md` to `awaiting sign-off`.

## 5. Commands to Run

```powershell
# Prerequisite check
dart --version
flutter --version

# Git setup
git init -b main
git checkout -b phase-0-foundation

# App scaffold (inside apps/)
flutter create --org com.cardclub --platforms android cardclub

# Workspace resolution & verification
flutter pub get
dart format --output=none --set-exit-if-changed .
dart analyze
flutter analyze
dart test packages/shared_models packages/card_engine packages/game_engine packages/networking
flutter test apps/cardclub
```

## 6. Files and Packages Touched

- Root: `.gitignore`, `pubspec.yaml`, `analysis_options.yaml`, `.github/workflows/ci.yml`
- Packages: `packages/shared_models/*`, `packages/card_engine/*`, `packages/game_engine/*`, `packages/networking/*`
- App: `apps/cardclub/*`
- Docs: `AGENTS.md`, `docs/PHASES.md`, `docs/protocol.md`, `docs/adr/0001-architecture.md`, `docs/phases/phase-0-plan.md`, `docs/phases/phase-0-report.md`

## 7. Risks

1. **Dart/Flutter not on `PATH`:** Currently `dart` and `flutter` are not recognized in the shell. These must be installed/configured before Phase 0 Build can execute.
2. **Dart pub workspace SDK requirement:** Pub workspaces (`resolution: workspace`) require Dart 3.5+. We will verify the installed Dart/Flutter versions in Task 0.1.
3. **No Git remote configured:** GitHub Actions CI can be authored and validated structurally, but live CI execution requires pushing to a GitHub remote.

## 8. Exit Checklist

- [ ] Repo structure matches Section 4 of the Master Prompt.
- [ ] `shared_models`, `card_engine`, and `game_engine` are pure Dart with zero Flutter imports/dependencies.
- [ ] `dart analyze` and `flutter analyze` pass with zero issues.
- [ ] `dart test` passes for all 4 packages and `flutter test` passes for `apps/cardclub`.
- [ ] `.github/workflows/ci.yml` runs analyze + test on every push.
- [ ] Foundational docs (`AGENTS.md`, `docs/adr/0001-architecture.md`, `docs/protocol.md`, `docs/PHASES.md`) reviewed and approved.
- [ ] `docs/phases/phase-0-report.md` completed and `docs/PHASES.md` updated to `awaiting sign-off`.
