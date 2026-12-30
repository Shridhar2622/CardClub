# CardClub Phases

- **Current Phase:** Phase 8 — Game 2 setup on `feature/game-2`
- **Current Status:** [Plan awaiting rules and approval](phases/phase-8-plan.md). The owner prioritized Game 2 setup ahead of remaining phases 4–7 work. Bluff remains available at `v0.3.0-beta`.

## Phase Tracker

| Phase | Name | Goal | Exit Criteria | Status |
|---|---|---|---|---|
| **0** | Foundation | Repo scaffold, pub workspace, 4 packages, empty app, CI, `AGENTS.md`, ADR-0001, `protocol.md` v1 draft, `PHASES.md` | `dart analyze` and `flutter test` pass in CI on an empty skeleton; docs reviewed by user | Done |
| **1** | Network spike **[MANUAL]** | Prove local connectivity with throwaway-quality code | 3 Android phones on a phone hotspot: 1 authority + QR, all join by QR, two-way messages, dropped phone rejoins; findings written | Done |
| **2** | Card & game engine | `card_engine` (deck, shuffle, deal) and complete Bluff game in `game_engine`, no UI/networking | Full simulated Bluff game passes in automated tests; hidden-info tests pass; seeded runs reproducible | Done |
| 3 | Bluff beta | Multiplayer, hand, table, sound, bots, library and persistent rooms | Automated suites and ARM64 build | Accepted for beta |
| 4 | Session recovery | Keep existing reconnect support and add durable saves and foreground hosting | Restore after host process death | Deferred |
| 5 | Table and hand | Verify split and dedicated modes | Real devices in both modes | Implemented, checks open |
| 6 | Playtest | Expand two-phone feedback to larger rooms | Document 3–6 phone runs | Partial |
| 7 | Polish | Onboarding, audio timing and challenge clarity | Device review | Deferred |
| 8 | Second game | Build a second concrete game before extracting common interfaces | Both games pass privacy and room tests | Plan awaiting approval |
| 9+ | Expansion | Additional platforms, Free Table and more games | Per-project plans | Deferred |

## Parked

- Bluff feel — verify FEEL.4E collection on hardware, then revisit penalty feedback (4F), challenge layout (4G), spacing (4H), sound timing and optional voice. Bot tuning can wait.
- Multiplayer — check reconnect after hotspot changes, late join, room closure and dedicated tables on multiple phones. Verify Android host recovery separately from guest reconnect.
- Performance — profile cold card previews, memory, battery and 90 Hz raster timing. Check the 512-frame sample label against cumulative counts.
- Distribution — configure production signing before store distribution. Defer iOS.

- Performance follow-up — Verify per-ABI packaging of the offline QR scanner, measure first-deal timing and memory on device. Evaluate sending publicView once per update with version compatibility and private-hand tests. In opening-deal simulations, removing the duplicate reduced aggregate guest JSON from 6,433 to 4,696 bytes (4 players) and 9,993 to 6,728 bytes (6 players), before compression.
- Phase 8 — Compare Bluff with an original colour-matching game before settling the game interface. Keep variants as versioned rule presets and load assets and bots only for the active game.

- Phase 4 session layer — Review Step K discovery on shared Wi-Fi and hotspots. Keep QR and manual fallback. Test multiple hosts and networks that block peer discovery. Pair with automatic seat recovery after transient disconnects.

- **V1 Card Appearance & Themes (Phase 4 — Hand View UI):** Two built-in card themes — *Classic Light* (white face, red Hearts/Diamonds, black Spades/Clubs, traditional face-card artwork) and *Classic Dark* (black face, red Hearts/Diamonds, white Spades/Clubs, matching dark card-back). Reusable, theme-based card renderer with dynamically rendered number cards and replaceable face-card artwork; card identity in the engine stays independent of visual appearance.
