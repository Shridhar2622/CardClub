# CardClub Phases

- **Current Phase:** Phase 3 — Bluff Game UI & Multiplayer Integration (Step C in progress)
- **Current Status:** 3C.1–3C.10 complete. Next is 3C.11 sound, haptics and bot reactions. Emulator and physical phone verification pending.

## Phase Tracker

| Phase | Name | Goal | Exit Criteria | Status |
|---|---|---|---|---|
| **0** | Foundation | Repo scaffold, pub workspace, 4 packages, empty app, CI, `AGENTS.md`, ADR-0001, `protocol.md` v1 draft, `PHASES.md` | `dart analyze` and `flutter test` pass in CI on an empty skeleton; docs reviewed by user | Done |
| **1** | Network spike **[MANUAL]** | Prove local connectivity with throwaway-quality code | 3 Android phones on a phone hotspot: 1 authority + QR, all join by QR, two-way messages, dropped phone rejoins; findings written | Done |
| **2** | Card & game engine | `card_engine` (deck, shuffle, deal) and complete Bluff game in `game_engine`, no UI/networking | Full simulated Bluff game passes in automated tests; hidden-info tests pass; seeded runs reproducible | Done |
| **3** | Bluff game UI & integration | Step A: Sprite Card UI, Home/Lobby/Config, Mode 1/2/3 presentation. Step B: `GameTransport` (`Loopback` + `WebSocket`), `BluffSessionAuthority`/`Client`, live lobby & `BluffEngine` sync | Step B **[MANUAL]** test: full multiplayer Bluff game between Android emulator and physical phone | Step C in progress |
| **4** | Session layer **[MANUAL]** | Lobby, join flow, protocol v1, both transports, reconnect/resume, SQLite save/restore, foreground service | Automated integration tests + **[MANUAL]** real-phone test: drop/rejoin mid-game; host killed & resumed | Not started |
| **4** | Hand view UI **[MANUAL]** | Card fan, sorting, selecting, playing, animations | Feels like real cards on user's phone; user signs off on feel | Not started |
| **5** | Table view UI **[MANUAL]** | Public-state renderer: Mode 1 split layout (configurable ratio) and Mode 2 full-screen layout | Both modes playable end-to-end on real phones | Not started |
| **6** | Playtest **[MANUAL]** | Real friends, real room | Written, prioritized list of what broke or confused people | Not started |
| **7** | Fix & polish | Fix Phase 6 list; onboarding screens explaining hotspot setup | Re-test passes | Not started |
| **8** | Second game | Add second game to engine; freeze game-module interface | Both games run through the same interface, with tests | Not started |
| **9+** | Expansion | Free Table, Windows/laptop table, iOS player, browser client, regional/more games (planned separately) | Defined per phase | Not started |

## Parked

- **V1 Card Appearance & Themes (Phase 4 — Hand View UI):** Two built-in card themes — *Classic Light* (white face, red Hearts/Diamonds, black Spades/Clubs, traditional face-card artwork) and *Classic Dark* (black face, red Hearts/Diamonds, white Spades/Clubs, matching dark card-back). Reusable, theme-based card renderer with dynamically rendered number cards and replaceable face-card artwork; card identity in the engine stays independent of visual appearance.
