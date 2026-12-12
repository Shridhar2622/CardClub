# Phase 1 Report: Network Spike **[MANUAL]**

- **Phase:** 1 — Network spike **[MANUAL]**
- **Branch:** `phase-1-network-spike`
- **Status:** Done (User verified on real Android phones and approved moving to Phase 2)
- **Date:** 2026-12-12

## 1. What Was Built

- **Protocol v1 & WebSocket Spike (`packages/networking`):**
  - `SpikeEnvelope` (`lib/src/spike_protocol.dart`): JSON envelope `{ v: 1, type, seq, sessionId, playerId, payload }`.
  - `SpikeAuthorityServer` (`lib/src/spike_server.dart`): `dart:io` `HttpServer` + `WebSocketTransformer` handling `join`, `joined`, `state_update`, `action`, `error`, sequence-based idempotency, and `reconnectToken` rejoin.
  - `SpikeClient` (`lib/src/spike_client.dart`): WebSocket client supporting initial join, `sendAction('ping')`, `disconnect()`, and token-based `connect()` rejoin.
- **QR & Local IP Spike UI (`apps/cardclub`):**
  - Added `qr_flutter: ^4.1.0`, `mobile_scanner: ^7.5.1` (`^7.5.0`), `network_info_plus: ^8.2.2`, and Android permissions (`INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CAMERA`).
  - `local_ip_helper.dart`: Combines `NetworkInfo().getWifiIP()` with `NetworkInterface.list()` IPv4 fallback for hotspot AP interfaces.
  - `spike_host_screen.dart` & `spike_client_screen.dart`: Host QR/IP display with interface selector chips, client QR scanner + manual IP fallback, two-way ping actions, and drop/rejoin controls.

## 2. Real-Device Findings (Manual Hotspot Test)

- **What worked:**
  - Hosting on an Android Mobile Hotspot with no internet worked reliably.
  - QR code generation and `mobile_scanner` scanning worked smoothly between phones.
  - Two-way WebSocket messaging (Host → Client `Broadcast Host Ping` and Client → Host `Send Ping Action`) updated `Shared Counter` and `seq` in real time.
  - Drop & Rejoin worked as expected: disconnecting clients showed as `Disconnected` (red), counter updates continued, and rejoining restored the session and latest state (tested up to `Shared Counter: 15 (seq 26)` across `p_1`–`p_5`).
- **What we learned (impact on Phase 3):**
  1. **Hotspot IP subnets vary:** On the tested Android host phone, the hotspot IP was in `10.x.x.x` (`10.172.94.65` / `10.126.219.110`) rather than `192.168.43.x`, and multiple interfaces appeared when mobile data was also active. Keeping `NetworkInterface.list()` + an IP selector fallback in Phase 3 is essential.
  2. **Flutter 3.50.3 Material import:** `package:flutter/material.dart` is deprecated in favor of `package:material_ui/material_ui.dart` (required for `--fatal-infos`).
  3. **Android NDK:** Building the Android APK requires NDK `28.2.13676358` installed in Android Studio SDK Tools.
  4. **Debug APK size:** `app-debug.apk` is ~182 MB due to debug symbols, fat multi-ABI packaging, and ML Kit native libraries; release builds with `--split-per-abi` will be much smaller.

## 3. Deviations from Plan

- **Device count in manual test:** Tested with **2 physical Android phones** (running 5 player join/drop/rejoin sessions `p_1`–`p_5` over the hotspot) rather than 3 simultaneous physical phones. User confirmed two-way messaging and drop/rejoin worked and approved proceeding to Phase 2; 3+ simultaneous physical phones will be exercised in Phase 3 and Phase 5/6.

## 4. Automated Verification Results

- `dart format --output=none --set-exit-if-changed .`: **Passed** (`17` files, `0` changed)
- `dart analyze --fatal-infos`: **Passed** (`No issues found`)
- `flutter analyze --fatal-infos` (`apps/cardclub`): **Passed** (`No issues found`)
- `flutter test` (`apps/cardclub`): **Passed** (`1/1`)
- `dart test` (`shared_models`: `1/1`, `card_engine`: `1/1`, `game_engine`: `1/1`, `networking`: `3/3`)
- `flutter build apk --debug` (`apps/cardclub`): **Passed** (`app-debug.apk` built)
