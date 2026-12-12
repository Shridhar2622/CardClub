# Phase 3 Report (Step A): Product UI Revision & Three Presentation Modes

- **Phase:** 3 (Step A) — Product UI Revision
- **Branch:** `phase-3-bluff-ui`
- **Status:** Awaiting sign-off (before Step B — Multiplayer Integration)
- **Date:** 2026-12-13

## 1. What Was Built in Step A

- **Sprite-Based Playing Cards (`assets/cards/`, `lib/features/hand_view/card_sprite_atlas.dart`, `playing_card_widget.dart`, `hand_view.dart`):**
  - Registered the 4 `2172 × 724` RGBA suit sprite sheets (`heart.png`, `diamond.png`, `club.png`, `spade.png`) under `apps/cardclub/assets/cards/` in `pubspec.yaml`.
  - `CardSpriteAtlas` decodes and caches each `ui.Image` once (preloaded at startup, deduplicated in-flight loads, graceful fallback on missing/corrupt assets) and maps all 52 `(Suit, Rank)` combinations to exact verified pixel bounds (`Y = 215.0..506.0`, measured inter-card gap boundaries across `X = 23.5..2151.5`, preserving the `~1:1.80` aspect ratio).
  - `CardSpritePainter` renders via `CustomPainter` + `Canvas.drawImageRect()` (`BoxFit.contain`), and `PlayingCardWidget` applies the `#22C55E` green selection highlight + lift as a non-destructive overlay, used consistently across `HandView` (horizontal `ListView.separated`) and Challenge Reveal.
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
| `dart format --output=none --set-exit-if-changed .` | Passed | 41 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 12/12 (Home, controller, 52-card sprite mappings & 2172x724 cache & small-screen scroll, Mode 1/2/3, Join validation, Waiting Lobby) |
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
