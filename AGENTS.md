# AGENTS.md — CardClub Engineering Rules

CardClub is an offline-first, local-network Flutter app that replaces a physical deck of cards when friends play together in the same room (phone hotspot or shared Wi-Fi, no internet required). It is a reusable card-game platform; v1 targets Android, 3–6 players (never hard-code a cap at 6), and one game (**Bluff**).

## 1. Settled Architecture (Do Not Re-Decide)

- **One app, role-based:** Every device runs `apps/cardclub`; roles are chosen at runtime.
- **Master-authoritative:** One authority owns the real state, validates all actions, and sends each device only what it is allowed to see. Never send another player's hand to another device.
- **Three independent jobs:** Authority (hidden), Table view (public state), Hand view (private hand).
- **Two hardware modes:**
  - **Mode 1 (N phones):** One phone runs Authority + Table (top, configurable ~30–35% default) + Hand (bottom, via in-memory loopback). Other phones run Table (top) + Hand (bottom).
  - **Mode 2 (N+1 devices):** Dedicated device runs Authority + full-screen Table. Player phones run full-screen Hand only.
- **Game Mode first:** Free Table is deferred.
- **Join flow:** QR code (host IP, port, session token) + join code, with manual IP fallback.

## 2. Repo Structure

```text
cardclub/
├── apps/cardclub/             # Single Flutter app (role_select, lobby, table_view, hand_view)
├── packages/
│   ├── shared_models/         # Cards, state, protocol messages (pure Dart)
│   ├── card_engine/           # Deck, shuffle, deal (pure Dart)
│   ├── game_engine/           # Rules + game modules (pure Dart)
│   └── networking/            # Server, client, transports, reconnection
└── docs/
    ├── adr/                   # One-page Architecture Decision Records
    ├── phases/                # phase-N-plan.md and phase-N-report.md
    ├── PHASES.md              # Live phase tracker (source of truth for current phase)
    └── protocol.md            # Protocol v1 specification
```

## 3. Hard Rules

1. **Pure Dart core:** `card_engine`, `game_engine`, and `shared_models` must have **zero Flutter imports**.
2. **Pure game engine:** `(state, action) -> (newState, events)`. No networking, UI, timers, or global state. Randomness must be seedable for deterministic tests.
3. **Hidden-information projections:** Expose `viewFor(playerId)` and `publicView()`. Nothing outside these projections may leave the authority. Always test that one player's view never contains another player's cards.
4. **Transport abstraction:** `LoopbackTransport` (in-memory for host's own hand) and `WebSocketTransport` (networked clients). UI must not know which transport it uses.
5. **Protocol envelope:** `{ "v": 1, "type": "...", "seq": 42, "sessionId": "...", "playerId": "...", "payload": {} }`. Document every change in `docs/protocol.md`.
6. **First-class reconnection:** Per-player session token, sequence numbers, idempotent actions, full-state snapshot on rejoin (not event replay).
7. **Persistence:** Authority saves state to SQLite (`drift`) after each action so a killed app can resume.
8. **Do not freeze the game-module interface** until two games exist (Phase 8). Build Bluff concretely first.
9. **Code hygiene:** No `print` in committed code (use a logger). No hard-coded IPs or ports outside config. Verify every package version and maintenance status on pub.dev before adding it.

## 4. Phase Protocol & Workflow

Check `docs/PHASES.md` before doing anything. **Only work inside the current phase.**

1. **Plan:** Write `docs/phases/phase-N-plan.md` and **stop for user approval** before writing code.
2. **Build:** Work in small, focused units. Tick off tasks in the plan as you go. Write tests first for engine code.
3. **Verify:** Run `dart analyze`, `flutter analyze`, and all tests. Report results honestly.
4. **Report:** Write `docs/phases/phase-N-report.md` (what was built, plan diffs, test results, known issues, ADRs, manual real-device checklist).
5. **Gate:** Update `docs/PHASES.md` to `awaiting sign-off` and **stop**. Never start Phase N+1 until explicitly approved.

- Record significant decisions as one-page ADRs in `docs/adr/`.
- Park out-of-phase discoveries in `docs/PHASES.md` under **Parked** — never implement them early.
- Use one branch per phase (`phase-N-name`), small commits, and never merge to `main` without approval.
