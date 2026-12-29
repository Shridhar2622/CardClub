# CardClub Phases

- **Current Phase:** Phase 3 — Bluff Game UI & Multiplayer Integration
- **Current Status:** Awaiting sign-off. Steps L.4 through L.6 are ready for manual review. Step L.3 gameplay cues and full declaration picker passed local checks and launched on the realme. User will verify connections. Cold deals and Step G memory validation remain open. Step F automated checks and scripted realme–emulator match and rematch passed. Manual QR and two-phone verification pending.

Steps L.16b and L.16c passed local recovery and action confirmation checks. ARM64 test release built. Two-phone verification remains pending.

FEEL.4D placement passed local checks. Physical visual and audio review pending.

## Phase Tracker

| Phase | Name | Goal | Exit Criteria | Status |
|---|---|---|---|---|
| **0** | Foundation | Repo scaffold, pub workspace, 4 packages, empty app, CI, `AGENTS.md`, ADR-0001, `protocol.md` v1 draft, `PHASES.md` | `dart analyze` and `flutter test` pass in CI on an empty skeleton; docs reviewed by user | Done |
| **1** | Network spike **[MANUAL]** | Prove local connectivity with throwaway-quality code | 3 Android phones on a phone hotspot: 1 authority + QR, all join by QR, two-way messages, dropped phone rejoins; findings written | Done |
| **2** | Card & game engine | `card_engine` (deck, shuffle, deal) and complete Bluff game in `game_engine`, no UI/networking | Full simulated Bluff game passes in automated tests; hidden-info tests pass; seeded runs reproducible | Done |
| **3** | Bluff game UI & integration | Steps A–L.6 cover lobby, transport, synchronized Bluff, private hand, Master Table, bots, spectating and results | **[MANUAL]** Full game and rematch between Android emulator and physical phone | Awaiting sign-off |
| **4** | Session layer **[MANUAL]** | Lobby, join flow, protocol v1, both transports, reconnect/resume, SQLite save/restore, foreground service | Automated integration tests + **[MANUAL]** real-phone test: drop/rejoin mid-game; host killed & resumed | Not started |
| **4** | Hand view UI **[MANUAL]** | Card fan, sorting, selecting, playing, animations | Feels like real cards on user's phone; user signs off on feel | Not started |
| **5** | Table view UI **[MANUAL]** | Public-state renderer: Mode 1 split layout (configurable ratio) and Mode 2 full-screen layout | Both modes playable end-to-end on real phones | Not started |
| **6** | Playtest **[MANUAL]** | Real friends, real room | Written, prioritized list of what broke or confused people | Not started |
| **7** | Fix & polish | Fix Phase 6 list; onboarding screens explaining hotspot setup | Re-test passes | Not started |
| **8** | Second game | Add second game to engine; freeze game-module interface | Both games run through the same interface, with tests | Not started |
| **9+** | Expansion | Free Table, Windows/laptop table, iOS player, browser client, regional/more games (planned separately) | Defined per phase | Not started |

## Parked

- Performance follow-up — Verify per-ABI packaging of the offline QR scanner, measure first-deal timing and memory on device. Evaluate sending publicView once per update with version compatibility and private-hand tests. In opening-deal simulations, removing the duplicate reduced aggregate guest JSON from 6,433 to 4,696 bytes (4 players) and 9,993 to 6,728 bytes (6 players), before compression.
- Phase 8 — Compare Bluff with an original colour-matching game before settling the game interface. Keep variants as versioned rule presets and load assets and bots only for the active game.

- Phase 4 session layer — Review Step K discovery on shared Wi-Fi and hotspots. Keep QR and manual fallback. Test multiple hosts and networks that block peer discovery. Pair with automatic seat recovery after transient disconnects.

- **V1 Card Appearance & Themes (Phase 4 — Hand View UI):** Two built-in card themes — *Classic Light* (white face, red Hearts/Diamonds, black Spades/Clubs, traditional face-card artwork) and *Classic Dark* (black face, red Hearts/Diamonds, white Spades/Clubs, matching dark card-back). Reusable, theme-based card renderer with dynamically rendered number cards and replaceable face-card artwork; card identity in the engine stays independent of visual appearance.
