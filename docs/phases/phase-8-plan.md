# Phase 8 — Game 2

Planning only. Use `feature/game-2` as the single phase branch from `develop`. Keep the tested Bluff baseline on `main`. Review before integration and obtain approval before promoting to main.

## Decisions required before coding

- [ ] Confirm the game, player range, deck, deal and first turn.
- [ ] Define legal moves, draws, penalties, special cards, empty deck behavior, scoring, ties and winning.
- [ ] Specify public and private information, setup options and whether offline practice ships at launch.
- [ ] Approve the rules with one example round and an edge case.

## Implementation order

1. [ ] Write failing pure Dart tests for seeded deals, legal and illegal moves, end states and private projections. Implement a concrete deterministic engine in game_engine.
2. [ ] Trace BluffSessionAuthority, client snapshots and SessionController. Separate room identity from game selection where required. Keep host validation, per-player views, sequence checks, reconnect snapshots and both transports. Document any protocol change in docs/protocol.md and test unsupported clients.
3. [ ] Register the playable game in GameCatalog. Route Choose Game to host settings and Explore Games to rules and supported practice modes. Load artwork on demand.
4. [ ] Build public table and private hand views for split and dedicated layouts. Respect reduced motion, mute and haptic preferences.
5. [ ] Test Bluff → Game 2 → Bluff in one room. Preserve seats and room code, clear prior hands and pending actions, and verify reconnect during each game. Ensure no opponent cards reach other devices.
6. [ ] Compare both implementations before extracting shared interfaces. Record significant decisions in an ADR. Run analyzers, all tests and an ARM64 build. Verify offline play on real phones and record results in the phase report before sign-off.

The Bluff polish and device backlog stays in [Parked](../PHASES.md#parked).
