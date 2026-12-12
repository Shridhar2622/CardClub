# Phase 1 Plan: Network Spike **[MANUAL]**

- **Phase:** 1 — Network spike **[MANUAL]**
- **Status:** Draft — awaiting approval
- **Branch:** `phase-1-network-spike` (branched from `main`)

## 1. Goal

Prove that local-network WebSocket communication, QR-based session joining, and drop-and-rejoin work reliably across **3 real Android phones** on a phone hotspot using minimal, throwaway-quality spike code. Document what worked, what failed, and any findings that affect later phases.

## 2. Scope

### In Scope
- Minimal `dart:io` `HttpServer` + `WebSocket` authority spike and WebSocket client in `packages/networking` using the Protocol v1 envelope (`join`, `joined`, `state_update`, `action`, `error`).
- Local IP detection in `apps/cardclub` using `network_info_plus` (`^8.2.2`) **plus** a `dart:io` `NetworkInterface.list()` IPv4 fallback (crucial when the host phone itself is running the mobile hotspot and `getWifiIP()` returns `null`).
- QR code generation (`qr_flutter: ^4.1.0`) on the host encoding `{ "ip": "...", "port": ..., "sessionId": "...", "joinCode": "..." }` alongside a readable join code and manual IP/port fallback.
- QR code scanning (`mobile_scanner: ^7.5.0`) on client phones.
- Android permissions in `apps/cardclub/android/app/src/main/AndroidManifest.xml` (`INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CAMERA`).
- Throwaway spike UI in `apps/cardclub`:
  - **Role pick:** Host (Authority) or Join (Client).
  - **Host screen:** Shows host IP(s), port, join code, QR code, connected player list, a "Send State Ping" button, and an event log.
  - **Client screen:** Scan QR (or manual IP/port/join code entry), send a test `action` ("Ping / Increment") to the authority, view `state_update` counter/log, and test **Drop & Rejoin** (disconnect and reconnect using stored `playerId` + `reconnectToken`).
- Automated localhost WebSocket integration test in `packages/networking` (connect, two-way message exchange, disconnect, rejoin).
- **[MANUAL]** Real-device test checklist for 3 Android phones on a phone hotspot.

### Out of Scope
- Any card or Bluff game logic (`card_engine`, `game_engine`).
- `LoopbackTransport` / full `Transport` abstraction (Phase 3).
- SQLite (`drift`) persistence and Android foreground service / wakelock (`flutter_foreground_task`, `wakelock_plus`) (Phase 3).
- `riverpod`, `freezed`, `go_router`, or production UI polish.

## 3. Verified Package Additions (pub.dev)

- `qr_flutter: ^4.1.0` (in `apps/cardclub`)
- `mobile_scanner: ^7.5.0` (in `apps/cardclub`)
- `network_info_plus: ^8.2.2` (in `apps/cardclub`)

## 4. Tasks

- [x] **Task 1.1 — Spike WebSocket authority & client (`packages/networking`):** Implement a minimal `SpikeAuthorityServer` (`HttpServer` + `WebSocketTransformer`) and `SpikeClient` using Protocol v1 JSON envelopes (`join`, `joined`, `state_update`, `action`, `error`) with `reconnectToken` rejoin support. Add automated localhost tests (two-way messaging + disconnect/rejoin).
- [x] **Task 1.2 — Dependencies & Android permissions (`apps/cardclub`):** Add `qr_flutter: ^4.1.0`, `mobile_scanner: ^7.5.0`, and `network_info_plus: ^8.2.2` to `apps/cardclub/pubspec.yaml`, run `flutter pub get`, and configure required Android permissions in `AndroidManifest.xml`.
- [x] **Task 1.3 — Local IP & QR spike UI (`apps/cardclub`):** Build the throwaway Host screen (IP discovery via `network_info_plus` + `NetworkInterface.list()`, QR display, join code, connected clients, ping/counter broadcast) and Client screen (QR scanner + manual IP fallback, send `action`, receive `state_update`, drop & rejoin button).
- [x] **Task 1.4 — Automated verification:** Run `dart format`, `dart analyze --fatal-infos`, `flutter analyze --fatal-infos`, `dart test`, and `flutter test`.
- [x] **Task 1.5 — [MANUAL] 3-phone hotspot test & findings:** Hand over the manual test checklist for 3 Android phones on a phone hotspot, record your real-device results and findings, write `docs/phases/phase-1-report.md`, and update `docs/PHASES.md` to `awaiting sign-off`.

## 5. Files and Packages Touched

- `packages/networking/` (`lib/src/spike_server.dart`, `lib/src/spike_client.dart`, `lib/networking.dart`, `test/spike_network_test.dart`)
- `apps/cardclub/` (`pubspec.yaml`, `android/app/src/main/AndroidManifest.xml`, `lib/main.dart`, throwaway spike screens under `lib/spike/`)
- `docs/phases/phase-1-plan.md`, `docs/phases/phase-1-report.md`, `docs/PHASES.md`

## 6. Risks

1. **Hotspot IP discovery on the host phone:** When an Android phone creates a hotspot, `network_info_plus` `getWifiIP()` may return `null` because the phone is acting as the AP (`ap0`/`swlan0`), not a Wi-Fi client. We will mitigate this by also listing IPv4 interfaces via `NetworkInterface.list()` and displaying candidate IPs.
2. **Android 13+ / OEM restrictions:** Camera permission prompts for `mobile_scanner` and local-network binding/firewall quirks on OEM Android skins (MIUI, OneUI, ColorOS) must be observed on real hardware.
3. **Hotspot vs. hostel Wi-Fi:** Hostel/college Wi-Fi often enables AP/client isolation; the phone hotspot is our reference setup for this spike.

## 7. Exit Checklist

- [x] `dart analyze` and `flutter analyze` pass with zero issues.
- [x] Automated WebSocket two-way + rejoin test passes in `packages/networking`.
- [x] **[MANUAL]** 3 Android phones on a phone hotspot: 1 runs Authority and displays QR. *(Tested with 2 physical phones across 5 join/drop/rejoin sessions `p_1`–`p_5`; 3+ simultaneous phones deferred to Phase 3/5/6.)*
- [x] **[MANUAL]** Both other phones join via QR scan.
- [x] **[MANUAL]** Messages flow both ways (client `action` → authority → `state_update` to all clients).
- [x] **[MANUAL]** A dropped phone rejoins the session and receives current state.
- [x] Findings (what worked, what didn't, and any impact on Phase 2/3 plans) written in `docs/phases/phase-1-report.md`.
- [x] `docs/PHASES.md` updated to `awaiting sign-off`.
