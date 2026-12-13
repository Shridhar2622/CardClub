# Phase 3 Report (Steps A & B): Bluff UI, Sprite Cards & Multiplayer Integration

- **Phase:** 3 — Bluff game UI & multiplayer integration
- **Branch:** `phase-3-bluff-ui`
- **Status:** Awaiting sign-off (manual emulator + physical phone verification)
- **Date:** 2026-12-13

## 1. Root Cause of Reported Lobby/Join Bug

1. **Step A had UI-only lobby screens:** `HostLobbyScreen` did not start a WebSocket authority server (staying `[Host]`), and `JoinGameScreen` did not connect over WebSocket—it fabricated a local `LobbySessionInfo` with `[Host, me]` and opened `WaitingLobbyScreen`.
2. **Stale/disconnected player count:** `CreateBluffGameScreen` received the host's static `[Host]` list (`1 < 2`), so `Start Game` stayed disabled while the joiner thought 2 players were present.
3. **Additional networking fixes:** Added explicit `5s` timeout on `WebSocketTransport.connect`, automatic `sessionId` resolution on `joinCode`, interface-name IP scoring (deprioritizing `10.0.2.x` emulator NAT & `rmnet`/`tun` over `wlan`/`ap` hotspot interfaces), and monotonic `lobbyVersion` / `configVersion` / `stateVersion` ordering.

## 2. What Was Built

- **Protocol & Shared Session Models (`docs/protocol.md`, `packages/shared_models/lib/src/session_models.dart`):**
  - Added `ProtocolEnvelope`, `LobbyPlayer`, `LobbySnapshot` (`eligiblePlayers(hostPlays:)`), and `BluffSessionConfig`, plus `lobby_update`, `config_update`, `start_game`, `state_update`, and `leave` message types.
- **Transport & Authoritative Session (`packages/networking`):**
  - `GameTransport` (`lib/src/game_transport.dart`): `LoopbackTransport` / `LoopbackTransportPair` (host's local UI) and `WebSocketTransport` (with 5s connect timeout).
  - `BluffSessionAuthority` (`lib/src/bluff_session_authority.dart`): Single source of truth for player registration, reconnect tokens (no duplicate players), `eligiblePlayers` counting (Arrangement A includes host; Arrangement B excludes host), `canStartGame` validation, `BluffEngine.newGame` / `BluffEngine.apply`, duplicate `seq` protection, and strict per-player `viewFor(playerId)` / `publicView()` projection broadcasting.
  - `BluffSessionClient` (`lib/src/bluff_session_client.dart`): Transport-agnostic client with version-checked snapshots and reconnect support.
- **Unified App Session & Presentation Modes (`apps/cardclub`):**
  - `SessionController` (`lib/features/bluff/session_controller.dart`) shared by `HostLobbyScreen`, `JoinGameScreen`, `WaitingLobbyScreen`, `CreateBluffGameScreen`, and `BluffGameScreen`.
  - **Mode 1 (Host Plays):** Supports both **Option 1 (Switchable Table / Card Tabs)** and **Option 2 (Half Table / Half Hand)** mid-game without losing host `playerId` or hand.
  - **Mode 2 (Dedicated Master Table):** Full-screen `MasterTableView`, host excluded from player count and receives zero private cards.
  - **Mode 3 (Player Device):** Primary sprite-rendered `HandView` + compact status bar + expandable `MasterTableView` + Reconnect banner.

## 3. Verification Results

All checks were run after the final code edit:

| Check | Result | Notes |
|---|---|---|
| `dart format --output=none --set-exit-if-changed .` | Passed | 46 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 13/13 (includes live `HostLobbyScreen` + WebSocket `Player B` join + `CreateBluffGameScreen` `Start Game` regression test) |
| `dart test packages/shared_models` | Passed | 4/4 |
| `dart test packages/card_engine` | Passed | 9/9 |
| `dart test packages/game_engine` | Passed | 21/21 |
| `dart test packages/networking` | Passed | 9/9 (includes all lobby sync, player counting, disconnect/reconnect, privacy, Mode 2 isolation, and connect timeout tests) |

## 4. Manual Emulator + Physical Phone Checklist

1. **Recommended topology:** Host on **Physical Phone** (Mobile Hotspot on, or same Wi-Fi as laptop) and join from **Laptop Android Emulator** (emulator can reach the phone's IP directly). *(Note: if hosting on the Emulator instead, run `adb forward tcp:8765 tcp:8765` on the laptop and connect the phone to the laptop's Wi-Fi IP.)*
2. **Verify Lobby Sync:** Host starts **Host Game** → Joiner joins via QR or `4-Digit Room Code + Host IP` → verify **both** Host and Joiner immediately show the same 2 players.
3. **Verify Player Counting & Start:** Open **Configure Game** on Host → verify `Mode 1: Host Plays` shows `Eligible Players (2)` and enables **Start Game**; verify `Mode 2: Master Table` shows `Eligible Players (1)` and disables **Start Game** with `"Waiting for at least 2 players."`.
4. **Play a Complete Bluff Game:** Start in Mode 1 → test switching between **Table / Card Tabs** and **Half Table / Half Hand** on the host → play turns, pass, challenge a bluff, verify challenger-only reveal, and finish a game to a winner.
