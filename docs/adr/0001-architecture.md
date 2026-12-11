# ADR-0001: Core CardClub Architecture

- **Status:** Accepted (Settled)
- **Date:** 2026-12-11

## Context

CardClub replaces a physical deck of cards for friends playing together in the same room (e.g., a college hostel or family living room) without requiring internet access. Devices communicate over a local network (typically a phone hotspot or shared Wi-Fi). The architecture must:
- Prevent cheating/leaking of private hands.
- Support playing with only the players' own phones (**Mode 1**: N devices) as well as with a shared central screen (**Mode 2**: N+1 devices).
- Keep game rules, card handling, networking, and UI cleanly separated so the platform can grow to support multiple games and platforms.

## Decision

1. **Single role-based application:** All devices run the same `apps/cardclub` binary; the user selects their role at runtime.
2. **Master-authoritative state:** One device acts as the single authority per session. It owns the canonical game state, validates every player action, and projects state outward via `publicView()` and `viewFor(playerId)`. Private cards of other players are never transmitted to a device.
3. **Three decoupled jobs:**
   - **Authority:** Headless rules & state owner + WebSocket server.
   - **Table view:** Public state renderer (discard pile, deck count, player card counts, turn indicator, scores).
   - **Hand view:** Private player hand renderer and action input.
4. **Two hardware modes:**
   - **Mode 1 (N phones):** Host phone runs Authority + Table (top ~30–35% configurable) + Hand (bottom, connected via in-memory `LoopbackTransport`). Guest phones run Table (top) + Hand (bottom, via `WebSocketTransport`).
   - **Mode 2 (N+1 devices):** Host device runs Authority + full-screen Table. Player phones run full-screen Hand only.
5. **Game Mode first:** Rule-enforced Game Mode (starting with Bluff on Android in v1) is built before Free Table, because Free Table requires complex shared-zone/drag-and-drop/per-pile-visibility mechanics.
6. **QR + join code onboarding:** Sessions are joined via QR code (encoding host IP, port, and session token) plus a short join code, with manual IP entry as a fallback. mDNS/UDP discovery is optional, not foundational, due to hostel Wi-Fi client isolation and multicast unreliability.

## Consequences

- **Positive:** Strict hidden-information security; UI is decoupled from whether messages travel over memory (`LoopbackTransport`) or Wi-Fi (`WebSocketTransport`); game logic remains pure Dart and deterministically testable.
- **Negative / Risks to mitigate:**
  - The host phone is a single point of failure and will experience higher battery drain; it requires an Android foreground service, wakelock, and SQLite state persistence after every action.
  - Mode 1 small screens require a configurable split ratio (~30–35% table by default) so the hand remains comfortable to interact with.
  - iOS background suspension prevents reliable hosting, so iOS is deferred as a player-only client.
