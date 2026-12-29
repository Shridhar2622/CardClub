# Phase 3 Plan: Bluff Game UI & Engine Integration (Revised)

- **Phase:** 3 — Bluff game UI & engine integration
- **Status:** Implemented, awaiting device verification and sign-off
- **Branch:** `phase-3-bluff-ui` (branched from `main`)

## 1. Goal

Build the minimal, pure-black (`#000000`) **Bluff** game UI in `apps/cardclub` integrated with the pure-Dart `game_engine` and `shared_models`, supporting both **Mode 1** (Host plays: ~35% table / ~65% hand with expand/collapse) and **Mode 2** (Dedicated Master Table + full-screen Player Hand) using shared UI components and `publicView()` / `viewFor(playerId)` projections.

## 2. Scope

### In Scope
- **Engine Integration (`apps/cardclub` + `flutter_riverpod: ^3.5.0`):**
  - Add `flutter_riverpod: ^3.5.0`, `shared_models: any`, and `game_engine: any` to `apps/cardclub/pubspec.yaml`.
  - `BluffGameController` (`Notifier<BluffControllerState>`) owning `BluffState` and a minimal human-readable `List<String> gameLog`, exposing **only** `BluffPublicView` (`state.publicView()`) to `TableView` and `BluffPlayerView` (`state.viewFor(viewerId)`) to `HandView`.
  - Local **Create Bluff Game** setup screen (players `>= 3` with no cap at 6, `deckCount`, `EqualAll` / `FixedCount`, `clockwise` / `anticlockwise`, and Mode 1 vs Mode 2 preview choice) plus a **dev/test-only local seat switcher** (clearly marked dev-only; never exposed in real multiplayer).
- **Master Table — Minimal UI (`features/table_view`):**
  - Pure black (`#000000`) background, minimal white typography, green (`#22C55E`) active highlights, no avatars, faces, or decorative graphics.
  - Center simple face-down card stack showing `Pile: <count>` and `Declared: <rank>` (when active).
  - Player seats around the table showing player name/ID and remaining card count (`A • 6`), with the active turn player highlighted in green.
  - Prominent turn banner (e.g., `B's Turn`).
  - Minimal `Game Log` panel showing player-facing events (e.g. `A played 2 card(s) — Declared: A`, `B passed`, challenge outcome, winner).
  - **No permanent internal engine badges** (`firstPasserId`, `consecutivePasses`, `pendingWinnerPlayerId`, `TurnDirection` are omitted from permanent UI). Contextual challenge summary / winner appears only when relevant.
- **Player Screen & Declaration Panel (`features/hand_view`):**
  - Pure black (`#000000`) background, turn status pill (`Your Turn` highlighted in green when active).
  - **One clean, functional card appearance** (no Classic Light / Classic Dark themes in Phase 3; card identity stays independent of visual rendering so themes can be added in Phase 4).
  - Tap cards in private hand to multi-select; selected cards turn **green**.
  - **Declaration Rank Picker:** Displays distinct ranks derived from the player's **entire private hand** (e.g., `[K] [Q] [A] [3] [7]`).
    - On an empty pile: player selects any rank from their hand options; selected rank turns **green**.
    - On an active pile: options are still derived from the player's entire hand, with only the already-established `declaredRank` selectable (and `Declaring: <rank>` locked so a player can still bluff even if they do not hold that rank).
  - Status bar (`Selected: <n> | Declaring: <rank>`) + **Pass**, **Play**, and **Challenge** buttons.
- **Challenge Result Presentation:**
  - Public challenge summary (who challenged whom, bluff/truthful, pile collected — zero card identities) appears contextually in the table/log.
  - `viewFor(viewerId).lastChallengeReveal` shows the revealed card identities **only** on the challenger's private screen until the next play/round starts.
- **Both Hosting Modes & Responsive Layout:**
  - **Mode 1 (Host also plays):** Shared `TableView` (top ~35%) + `HandView` (bottom ~65%) on the same phone, with an expand/collapse table toggle.
  - **Mode 2 (Dedicated Master Table):** Full-screen `TableView` (host) and full-screen `HandView` (player), using the exact same `TableView` and `HandView` components and `BluffGameController`.
  - `LayoutBuilder` responsive layout adapting cleanly across phone and wider tablet/desktop screens.
- **Automated Tests:**
  - Controller unit tests (`BluffGameController`, projection isolation, game log, Mode 1 / Mode 2 state).
  - Widget tests (minimal black UI, seat counts, card selection turning green, hand-derived rank picker on empty vs active pile, Play/Pass/Challenge gating, challenger-only reveal, Mode 1 & Mode 2 layouts without overflow).

### Out of Scope
- Classic Light / Classic Dark card themes & custom face-card artwork (parked for Phase 4).
- Multi-device networking (`LoopbackTransport`, `WebSocketTransport`, QR lobby), SQLite `drift` persistence, foreground service.
- Custom card-fan physics or drag-to-throw animations.
- Modifying `shared_models`, `card_engine`, or `game_engine`.

## 3. Tasks

- [x] **Task 3.1 — Dependencies & Controller (`apps/cardclub`):** Add `flutter_riverpod: ^3.5.0`, `shared_models: any`, and `game_engine: any` to `apps/cardclub/pubspec.yaml`. Implement `BluffGameController` (managing `BluffState`, human-readable `gameLog`, and `publicView()` / `viewFor(viewerId)` projections) with unit tests.
- [x] **Task 3.2 — Functional Card Widget & Player Hand Screen (`features/hand_view`):** Implement one clean, minimal `PlayingCardWidget` (green border/glow when selected), hand-derived distinct-rank `DeclareRankBar` (empty-pile choice vs active-pile locked rank), `Selected | Declaring` bar, **Pass / Play / Challenge** buttons, and challenger-only `lastChallengeReveal` banner.
- [x] **Task 3.3 — Minimal Master Table (`features/table_view`):** Implement pure-black `#000000` `MasterTableView` with circular/grid seat chips (name + card count, green active-turn highlight), center face-down pile stack (`Pile: N`, `Declared: R`), turn pill, minimal `Game Log`, and contextual challenge/winner banner (without internal engine badges).
- [x] **Task 3.4 — Mode 1, Mode 2, Setup & Dev Seat Switcher (`apps/cardclub`):** Implement `CreateBluffGameScreen` (players `>= 3`, decks, distribution, direction, Mode 1 vs Mode 2), `BluffGameScreen` supporting Mode 1 (~35%/65% split + expand/collapse) and Mode 2 (full-screen Table / full-screen Hand) via shared components, plus a clearly labeled **dev-only** local seat switcher for testing.
- [x] **Task 3.5 — Widget Tests & Full Verification:** Write widget tests for both modes, rank picker, card selection, Play/Pass/Challenge, and challenger-only reveal. Run `dart format`, `dart analyze --fatal-infos`, `flutter analyze --fatal-infos`, `flutter test`, and `dart test`. Write `docs/phases/phase-3-report.md` and update `docs/PHASES.md` to `awaiting sign-off`.

## 4. Files and Packages Touched

- `apps/cardclub/pubspec.yaml`
- `apps/cardclub/lib/main.dart`
- `apps/cardclub/lib/features/lobby/` (setup screen)
- `apps/cardclub/lib/features/table_view/` (minimal Master Table)
- `apps/cardclub/lib/features/hand_view/` (functional card widget, rank picker, hand controls)
- `apps/cardclub/lib/features/bluff/` (controller & Mode 1 / Mode 2 shell)
- `apps/cardclub/test/` (controller & widget tests)
- `docs/phases/phase-3-plan.md`, `docs/phases/phase-3-report.md`, `docs/PHASES.md`

## 5. Risks

1. **Active-pile bluffing when player does not hold `declaredRank`:** Because the Rank Picker derives options from the player's hand, if the active pile is `A` and the player holds no `A`, we lock `Declaring: A` automatically while keeping hand-derived rank buttons non-selectable so the player can still select cards and bluff.
2. **Mode 1 vertical space on compact phones:** ~35% table / ~65% hand must fit seat counts, pile, turn pill, hand cards, rank chips, and 3 action buttons without overflow; verified with `LayoutBuilder` and compact-screen widget tests.

## 6. Exit Checklist

- [x] Master Table uses `#000000` black background, white typography, green active turn, simple face-down pile, seats + counts, and minimal Game Log—with no permanent internal engine badges.
- [x] Rank Picker derives distinct ranks from the player's entire private hand; empty pile allows any hand rank; active pile restricts selection to the established `declaredRank` (still allowing bluffs).
- [x] Single clean card appearance used (Classic Light/Dark themes remain deferred to Phase 4).
- [x] Both Mode 1 (~35%/65% split + expand/collapse) and Mode 2 (full-screen Table / Hand) work using shared components and `publicView()` / `viewFor(playerId)`.
- [x] Dev-only local seat switcher is clearly isolated for testing.
- [x] Controller & widget tests pass; `dart format`, `dart analyze --fatal-infos`, `flutter analyze --fatal-infos`, `flutter test`, and `dart test` all pass.
- [x] `docs/phases/phase-3-report.md` written and `docs/PHASES.md` updated to `awaiting sign-off`.

## Step C — approved incremental refinements

- [x] 3C.1 Allow any nonempty selection while keeping the rank locked. Cover engine, bots, UI and protocol v1 compatibility.
- [x] 3C.2 Circular hand scrolling
- [x] 3C.3 Sorted declaration ranks
- [x] 3C.4 Floating quantity controls
- [x] 3C.5 Sorted collection flights
- [x] 3C.6 New card highlights
- [x] 3C.7 Privacy mode
- [x] 3C.8 Bot strategy and personalities
- [x] 3C.9 Master Table redesign
- [x] 3C.10 Challenge and gameplay animations
- [x] 3C.11 Sound, haptics and reactions
- [x] 3C.12 Spectator mode and testing tools
- [x] 3C.13 Post-game statistics

Verify and report each unit before proceeding. Keep Android multiplayer sign-off separate.

## Step D - Approved phone playtest refinements
- [x] 3D.1 Anchor counts above the exposed left corner.
- [x] 3D.2 Use the 13 supplied backs, default green and gold.
- [x] 3D.3 Layer persistent pile cards with depth and landing motion.
- [x] 3D.4 Tap a group to raise and select all, tap individual cards to return them.
- [x] 3D.5 Toggle grouped and individual views.
- [x] 3D.6 Long-press and drag to rearrange.
- [x] 3D.7 Preserve manual order and restore sorting in one tap.
- [x] 3D.8 Improve phone spacing and action visibility.

Implement 3D.4 alongside 3D.1 because both replace the same badge controls.

## Step E - Approved phone performance pass

The realme RMX3761 reported a 16.67 ms refresh interval. The running debug build showed clusters of 33–50 ms presentation intervals. The sample includes idle gaps and cannot identify the cause. Android gfxinfo captured only three frames, so use Flutter frame timings and surface presentation data for gameplay.

- [x] 3E.1 With the phone owner ready to end the debug session, run profile mode on the same device. Repeat a fixed seed and speed, warm up, then record three comparable runs of dealing, fan scrolling, selection, pile growth and collection. Separate idle time. Compare build and raster p50/p95, frames over budget and memory.
- [x] 3E.2 If UI work dominates, avoid regrouping and sorting hands on every scroll and collection tick. Cache by card IDs, rank, suit, selection and order. Keep only visible cards and a buffer active in long fans. Preserve drag targets and incoming highlights.
- [x] 3E.3 If table work dominates, reuse settled pile layers between landings. Isolate flight repaints. Benchmark drawing one back directly from the shared sheet against clipping the full sheet per card. Keep all 13 backs and private projection boundaries.
- [x] 3E.4 Repeat each measurement after each change. Keep measured improvements only. Check cold and warm starts, large hands, privacy and reduced motion. Run all tests and analyzers. Document results and remaining slow frames before device sign-off.

Target smooth active animation at 60 Hz, with UI and raster stages each inside 16.67 ms. No game rule, protocol or networking changes.

### Step D follow-up - Opening fan
- [x] Center the opening deal and rematch on the middle visible rank, preserving subsequent manual scrolling.

## Step F - Approved Host Game reliability review

Keep the existing Host Game, QR and manual join screens, both host roles, rules, turn order, hand gestures and animations. Review findings below are code paths to reproduce. The existing 10 networking tests passed locally. They do not verify phone routing.

- [x] 3F.1 Guard session membership. Accept actions and leave events only from the current registered connection. Make repeated joins on a connection idempotent and release closed subscriptions. Ensure a public-only update clears the previous private hand. Test each player's projection and a rematch without a disconnected player.
- [x] 3F.2 Handle start and navigation races. Check the current snapshot when entering the waiting room as well as later updates. Navigate once when ready. Stay on configuration if start fails. Route Android Back through existing multiplayer cleanup. Cancel pending host or join work on exit and ignore stale callbacks.
- [x] 3F.3 Make QR joining predictable. Clear stale selected addresses, skip unchanged interface updates and pause lobby refresh while playing. Validate scanned session identity against the host response. Bound total join time, remove redundant TCP probing where diagnostics allow, keep manual fallback and distinguish a wrong code from a network failure. Preserve the existing protocol.
- [x] 3F.4 Exercise simultaneous joins, immediate start, disconnect, in-memory reconnect, private hands, duplicate actions, rematch and clean room closure with multiple WebSocket clients and both host roles. Run all tests and analyzers. Follow phase-3-network-test-plan.md over actual hotspot and shared Wi-Fi, recording unavailable device checks separately.

## Step G — Card memory and loading

Preserve card artwork, dimensions, gestures, privacy, rules and animation timing. Keep the existing navigation and avoid adding loading screens.

- [x] OPT.1 Record baseline source rectangles and pixel checks for 52 faces and 13 backs. Remove only unused outer rows from decoded sheets, retaining sampling margins and native resolution. Adjust source offsets and compare pixel output at hand and table sizes. Measure decoded bytes before and after.
- [x] OPT.2 Move face preloading from app launch to Bluff setup. Warm required sheets before first use across bot, host and join paths. Keep back previews available independently. Share pending loads, handle retries, reuse images across rematches and release unused images safely after the last consumer exits. Test rapid exit and re-entry.
- [x] Verify with Dart and Flutter analysis and all tests.
- [ ] Compare cold first deal, scrolling, privacy, collection, rematch and memory after exit on the same phone in profile mode. Record unavailable checks and any regressions in the phase report. Retain earlier preloading if deferring it causes visible delay or missing artwork.

## Step H — OPT.3 Reduce Bluff UI rebuilds

Keep rules, card order, gestures, animations, privacy, layout and network behavior unchanged.

- [x] Count artwork changes and inspect grouping work during repeatable fan swipes, collection and divider drags with normal and 104-card hands. Check current caching before changing anything.
- [x] Narrow motion updates in the hand to moving layers where measurements show repeated work. Reuse stable card content while updating positions, hit targets and selection correctly.
- [x] Isolate Mode 1 divider updates from unrelated screen work. Preserve live resizing and the existing collapse behavior. Verify turn, pile, hand and privacy updates during motion.
- [x] Compare before and after counts, run all tests and both analyzers, and record results. Check frame timing on the same phone in profile mode when connected. Keep only changes with demonstrated benefit.

## Step I — OPT.3B First deal and pile timing

- [x] Separate app startup, setup and first deal in profile measurements. Compare the normal Bluff route with the existing immediate two-deck stress run. Use frame timestamps to attribute late timing batches to the correct motion. Record build and raster times separately.
- [x] Compare repeatable 52- and 104-card deals and single- and multi-card plays on the same phone. Confirm whether the pile slowdown repeats before changing rendering.
- [x] If supported by measurements, reuse seat coordinates within each frame and skip completed flights. Preserve the 1550 ms deal, flight paths, card order, landing times, pile layers and live resizing. Keep the existing settled pile cache.
- [x] Test start, mid-flight, landing, interruption, resize and rematch. Run both analyzers and all tests. Repeat phone measurements in reverse order, report regressions, keep only demonstrated improvements and restore the normal app after profiling.

## Step J — Last-play badge

- [x] In both Master Table layouts, center a small dark emerald badge with a thin gold outline, overlapping-card icon and ×count on the last player's top border. Preserve seat dimensions, turn styling, name, hand count and animation anchors. Keep wrapped rows clear and expose the count in the seat's accessibility label.
- [x] Show only when the pile is nonempty and lastPlayedByPlayerId matches the seat with a positive lastPlayCount. Keep through passes, replace on the next play and clear on a resolved challenge or cleared pile. Use existing public fields without changing rules or messages.
- [x] Pop for 180 ms on a new play, including a repeat by the same player. Respect reduced motion. Avoid replay on passes or unrelated rebuilds.
- [x] Keep testing and device installation paused at the user's request. Record any unverified checks.

## Step K — Simple offline joining

- [x] Bring only join-time room discovery forward from the Phase 4 backlog for this user-requested Phase 3 fix. Keep persistence and reconnect work deferred. No gameplay changes.
- [x] Show QR and four digits on the host. Guest keeps their saved name and chooses Scan QR or a four-digit code. Hide technical fields and diagnostics behind Advanced, retain manual IP fallback and use the configured port automatically. Keep leading zeros.
- [x] Use short-lived local room discovery for code entry. Respond only while hosting a joinable lobby. Do not broadcast codes, credentials or hands. Resolve the selected room before seating anyone. Handle multiple rooms and duplicate codes without silent misjoins. Document discovery in docs/protocol.md.
- [x] Keep direct QR independent of discovery. Reject stale or non-LAN candidates, prioritize the shared interface and verify session identity. Preserve QR identity on retry. Bound attempts and clean up on cancellation. Separate invalid QR, wrong code, closed room and unreachable host errors. Offer an actionable retry when Wi-Fi blocks device communication.
- [ ] User will check QR and code paths, stale addresses, blocked discovery, two rooms, hotspot host and shared Wi-Fi host, cancellation and backward compatibility. Keep performance benchmarks off. Document unverified device scenarios.
- [x] User addition to Step K — Save a display name on first use, show the host role, and allow renaming in the lobby and during play. Bind changes to the existing seat.

## Step L.1 — Multiplayer response time

- [x] Separate tap feedback from authoritative updates. Give Play, Pass and Challenge immediate local feedback and guard repeated submissions while awaiting confirmation. Keep selected cards on rejection and release pending controls on errors, disconnect, exit or recovery. Do not advance turns or reveal cards locally.
- [x] Remove the redundant controller update after a successful send when there is no error to clear. Share public projection work across recipients of the same move and reuse the decoded public view where safe. Keep player-specific projections isolated and preserve the v1 wire format. Leave payload changes for L.2.
- [x] Add focused local checks for repeated taps, rejected actions, private hand isolation and unchanged rules. Separate client feedback time from round-trip and rendering time in any measurements. Leave connection testing to the user and run no phone benchmarks. Record unverified latency.

## Step L.2 — Smaller multiplayer updates

- [x] Advertise support for a single public table in join and rejoin messages. Track support per connection and default to the existing v1 format for older clients. Document the optional field in docs/protocol.md.
- [x] For supporting players, omit only the repeated publicView inside privateView. Preserve the complete top-level table, private hand, challenger-only reveal, game log and recovery snapshots. Keep public-only seats unchanged.
- [x] Compare serialized UTF-8 bytes for seeded four- and six-player deals and later moves. Check both formats, mixed versions, rejoin capability changes and privacy with local fixtures. Report measured savings separately from latency. Leave phone and connection testing to the user.

## Step L.3 — Clearer gameplay cues (complete)

- [x] Reuse the turn indicator. Say “Anyone can start” on the opening deal, “Your turn” on a personal turn and “Alex’s turn” while waiting. Keep last-card challenge choices explicit.
- [x] Replace empty selection placeholders with the next useful action. Prompt for cards or a declaration when missing and preview the count and declared rank before play. Preserve flexible card counts and bluffing.
- [x] Show the latest claim near Challenge, for example “Alex claimed 3 Queens”. Keep it through passes and clear it with the pile. Explain the result and who collects how many cards without exposing private cards.
- [x] Reuse existing space without extra panels or taps. Preserve the fan, gestures, privacy mode, turn rules and pending feedback. Check narrow layouts, long names, passes and challenge outcomes locally. Leave phone and connection testing to the user. Install the approved build afterward.
- [x] Show all 13 opening ranks with private in-hand highlights and a distinct selected rank.

## Step L.4 — Minimal gameplay layout (complete)

- [x] In split view, show turn guidance once in the hand. Keep public turn cues on standalone tables and when the hand is hidden. Keep the latest play badge and challenge results visible.
- [x] Replace the expanded table's text divider with a slim grip. Preserve the full touch area, accessible label, tap and drag behavior, and collapsed pile summary.
- [x] Tighten spacing around the fan and picker. Show the arrangement hint until the first successful drag in a match. Preserve all 13 ranks, held dots, selection contrast and fixed action buttons.
- [x] Check narrow screens, long names, privacy and table modes locally. Preserve gameplay and networking. Leave phone gameplay and connection testing to the user.

## Step L.5 — Player badges, pile and actions (complete)

- [x] Keep remaining cards beside each name. Move the latest play count clear of the name and pair it with a small stacked-card icon. Keep it through passes until the next play or pile reset.
- [x] Use a faint empty slot, one face-down card for a single play and staggered edges for larger piles. Bound the visible layers and preserve the exact count, existing card back and landing animation.
- [x] Keep Pass, Play and Challenge fixed in their current order. Give enabled Play a solid green fill, Challenge a gold outline and Pass a neutral outline. Preserve disabled and pending states, tap areas and accessible labels.
- [x] Verify narrow layouts, long names, last-play persistence, pile transitions and pending actions locally. Leave rules, networking and phone testing unchanged.

## Step L.6 — Home and multiplayer lobbies (complete)

- [x] Home — keep the editable saved name and first-visit prompt. Group Host Game and Join Game together, with Play with Bots directly below. Keep all three one tap away.
- [x] Host — group the four-digit code, high-contrast QR and shared Wi-Fi or hotspot hint. Keep Configure Game reachable as the roster grows. Preserve the offline warning and Advanced controls.
- [x] Join — offer one numeric field that accepts pasted codes and preserves leading zeros, alongside Scan QR. Keep Join Room reachable above the keyboard. Show a short recovery suggestion on failure. Keep IP and port inside Advanced.
- [x] Waiting room — share roster styling with the host screen. Keep names, host identity, connected count, waiting status, reconnect and leave actions clear.
- [x] Reuse the dark palette, green actions and consistent spacing. Preserve navigation, name persistence, hosting, discovery, QR payloads and reconnection. Leave game configuration and gameplay untouched.
- [x] Run local layout and state checks with a narrow viewport, open keyboard, long names, large rosters and disconnected states. Leave live connection and device testing to the user.

## Step L.16b — Guest reconnection follow-up (approved)

- [x] Keep guest controls blocked until a valid full match snapshot arrives. Close failed attempts and preserve ordinary lobby joins.
- [x] Count only foreground time against the recovery budget. Verify background, interrupted handshakes, timeout, retry and missed rematch with local tests.

## Step L.16c — Pending action verification

- [x] Verify exact move confirmations, unacknowledged refreshes and legacy compatibility. Prepare the ARM64 release APK.

- [x] Give all unselected declaration ranks the same appearance and retain selection feedback.

## FEEL.4D — Continuous placement (approved)

- [x] Verify actual start and end geometry, staggered pile layers, cancellation and landing audio. Keep gameplay and network behavior unchanged.
