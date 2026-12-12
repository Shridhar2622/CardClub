# Phase 3 Report: Bluff Game UI & Engine Integration

- **Phase:** 3 — Bluff game UI & engine integration
- **Branch:** `phase-3-bluff-ui`
- **Status:** Awaiting sign-off
- **Date:** 2026-12-13

## 1. What Was Built

- **Engine Integration (`apps/cardclub` + `flutter_riverpod: ^3.5.0`):**
  - `BluffGameController` (`lib/features/bluff/bluff_controller.dart`) wrapping pure-Dart `BluffEngine.newGame` and `BluffEngine.apply`, keeping `BluffState` private and exposing only `publicView()` and `viewFor(playerId)` plus a human-readable `gameLog`.
  - `card_formatters.dart` (`rankShortLabel`, `suitGlyph`, `isRedSuit`) keeping visual rendering independent of `PlayingCard` identity.
- **Minimal Pure-Black Master Table (`lib/features/table_view/master_table_view.dart`):**
  - `#000000` black background, white typography, green (`#22C55E`) active-turn highlight, seat chips with card counts (`A • 6`), center face-down stack (`Pile: N`, `Declared: R`), turn banner, contextual challenge summary (zero card identities), and minimal `Game Log`—with no permanent internal engine badges.
- **Player Hand & Declaration Panel (`lib/features/hand_view/`):**
  - `PlayingCardWidget` (`playing_card_widget.dart`) with a single clean dark card appearance (themes parked for Phase 4) and green border/lift when selected, plus `CardBackStackWidget` for the center pile.
  - `HandView` (`hand_view.dart`) with tap-to-select private cards, hand-derived distinct-rank `Declare Rank` picker (free choice on empty pile; locked & highlighted `declaredRank` on active pile even if the player does not hold that rank so bluffs remain possible), `Selected | Declaring` bar, **Pass / Play / Challenge** buttons, and challenger-only `lastChallengeReveal`.
- **Setup, Mode 1 & Mode 2, and Dev Seat Switcher (`lib/features/lobby/create_bluff_game_screen.dart`, `lib/features/bluff/bluff_game_screen.dart`, `lib/main.dart`):**
  - `CreateBluffGameScreen` supporting `>= 3` players (no cap at 6), multi-deck count, `Equal All` / `Fixed Count`, `Clockwise` / `Anticlockwise`, and Mode 1 vs Mode 2.
  - `BluffGameScreen` using `LayoutBuilder` for Mode 1 (~35% table / ~65% hand on phones with Expand/Collapse toggle, side-by-side on wide screens) and Mode 2 (full-screen Master Table with optional `Dev Hand` toggle), plus a clearly labeled `DEV SEAT:` switcher for local testing.

## 2. Deviations from Plan

- Fixed a minor pre-existing WebSocket close race in `packages/networking/lib/src/spike_server.dart` (`_sendEnvelope` checking `socket.closeCode == null` and catching `StateError`) exposed during the full workspace test run.

## 3. Verification Results

All checks were run after the final code edit:

| Check | Result | Notes |
|---|---|---|
| `dart format --output=none --set-exit-if-changed .` | Passed | 35 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 5/5 (home screen, controller, Mode 1 bluff + rank lock + challenger-only reveal, Mode 2 Master Table) |
| `dart test packages/shared_models` | Passed | 4/4 |
| `dart test packages/card_engine` | Passed | 9/9 |
| `dart test packages/game_engine` | Passed | 21/21 |
| `dart test packages/networking` | Passed | 3/3 |

## 4. Sign-Off Checklist

- [ ] Review the Bluff UI, Mode 1 / Mode 2 layouts, and controller/widget tests.
- [ ] Reply with **"Phase 3 approved"** when ready to merge `phase-3-bluff-ui` into `main` and plan Phase 4 (Session Layer).
