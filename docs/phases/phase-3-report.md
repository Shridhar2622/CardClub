# Phase 3 Report (Step A): Product UI Revision & Three Presentation Modes

- **Phase:** 3 (Step A) — Product UI Revision
- **Branch:** `phase-3-bluff-ui`
- **Status:** Awaiting sign-off (before Step B — Multiplayer Integration)
- **Date:** 2026-12-13

## 1. What Was Built in Step A

- **Traditional Playing Card Redesign (`lib/features/hand_view/playing_card_widget.dart`):**
  - 5:7 playing-card proportions, white/off-white (`#F8F8F6`) face, rounded corners, top-left rank + suit, large central suit pip, inverted bottom-right rank + suit, traditional red (`#DC2626`) for `♥/♦` and black (`#111111`) for `♠/♣`, `#22C55E` green selection border + lift, and responsive horizontal scrolling in `HandView` (`ListView.separated` + `LayoutBuilder`).
- **Product Navigation Flow (`lib/main.dart`, `lib/features/lobby/`):**
  - `CardClubHomeScreen`: Production **Host Game** and **Join Game** entry points (`kDebugMode`-only Dev Tools menu tucked in the AppBar).
  - `HostLobbyScreen`: Generates room code + QR (`qr_flutter`), discovers host IPs, shows connected players + Host badge, **Configure Game**, and **Cancel**.
  - `JoinGameScreen`: Option A (**Scan Host QR Code** with `MobileScannerController` disposal + camera error fallback) and Option B (**4-Digit Room Code + Host IP** with player-facing validation errors).
  - `WaitingLobbyScreen`: Displays room code, connected players, Host badge, `Connected` pill, `Waiting for host to configure and start the game...`, and **Leave Lobby** (plus `kDebugMode`-only Mode 3 preview).
  - `CreateBluffGameScreen`: Derives player count from connected lobby participants (including host in Mode 1, excluding host in Mode 2), validates `>= 2` players, and supports decks, `Equal All` / `Fixed Count`, `Clockwise` / `Anticlockwise`, and Mode 1 / Mode 2.
- **Three Gameplay Presentation Modes (`lib/features/bluff/bluff_game_screen.dart`):**
  - **Mode 1 — Host Plays:** Upper `MasterTableView`, lower `HandView`, with draggable/expandable/collapsible table handle.
  - **Mode 2 — Dedicated Master Table:** Full-screen `MasterTableView`, no private hand or player identity for the host.
  - **Mode 3 — Player Device:** Primary `HandView` + compact public status bar (`Pile`, `Rank`, `Turn`) that expands/collapses the full `MasterTableView` on tap.
  - `DEV SEAT:` switcher is hidden behind `kDebugMode` + toolbar toggle.

## 2. Verification Results

All checks were run after the final edit:

| Check | Result | Notes |
|---|---|---|
| `dart format --output=none --set-exit-if-changed .` | Passed | 39 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 8/8 (Home, controller, Mode 1 collapsible table & card bluff & reveal, Mode 2 Master Table, Mode 3 expandable table, Join validation, Waiting Lobby) |
| `dart test packages/shared_models` | Passed | 4/4 |
| `dart test packages/card_engine` | Passed | 9/9 |
| `dart test packages/game_engine` | Passed | 21/21 |
| `dart test packages/networking` | Passed | 3/3 |

## 3. Manual Visual Inspection Checklist (Before Step B)

- [ ] Run on Android emulator / phone (`flutter run` in `apps/cardclub`) and inspect:
  - Home screen (`Host Game` / `Join Game`)
  - Host Lobby (QR + room code) and Join screen (QR + manual entry)
  - Traditional white/off-white playing cards and green selection highlight
  - Mode 1 (draggable/collapsible table), Mode 2 (full Master Table), and Mode 3 (compact bar + expandable table)
- [ ] Reply with **"Step A approved"** to proceed to **Step B (Multiplayer Integration)**.
