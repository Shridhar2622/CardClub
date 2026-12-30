# Phase 3 Report — Bluff beta

- **Phase:** 3 — Bluff game UI & multiplayer integration
- **Branch:** `phase-3-bluff-ui`
- **Status:** Accepted for beta. Earlier progress notes below are historical.
- **Final verification:** Dart package analysis and Flutter analysis passed. All 84 Dart and 183 Flutter tests passed. Android ARM64 release build succeeded (28.9 MB).
- **Extended scope:** The beta includes room reuse, the game library, reconnect handling, feedback, animation settings and collection flights through FEEL.4E.
- **Manual follow-up:** Check collection and sound timing, cold deals, larger rooms and dedicated tables on devices. No fresh physical run for this build. Host process recovery and production signing remain open.
- **Initial report date:** 2026-12-13

## Step C completion and 3C.13 results

The results screen celebrates a confirmed winner after the final animation. It shows duration when available, turns, largest pile, attempts and successful challenges. Awards credit cards played and bluffs caught, including ties. Hidden plays stay private. See ADR 0002. Bot and spectator rematches advance the seed. The multiplayer host can start a new deal with connected players. Debug scenarios have no measured duration.

Final verification passed with 53 Dart tests, 35 Flutter tests, both analyzers with fatal infos, and the Android debug build. The emulator and physical phone checks remain open.

- [ ] Host and join across the emulator and phone. Play through both a final challenge and an unchallenged win.
- [ ] Confirm only the challenger sees faces, including on a dedicated table. Check background concealment, audio and vibration on hardware.
- [ ] Compare final scores and duration. Start a host rematch and confirm fresh hands and reset totals on both devices.
- [ ] Check the 30-card scenario, spectator replay and results readability on small screens.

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

## 5. Offline Bot Mode & Fast Test Mode

### Architecture Decisions

1. **Pure-Dart `BluffBotStrategy` & `BalancedBluffBot` (`packages/game_engine/lib/src/bluff_bot.dart`):**
   - Bots consume **only** their own `BluffPlayerView` (`hand`, `pileCount`, `declaredRank`, `lastPlay`, `pendingWinnerPlayerId`, `players`, `winnerPlayerId`) plus `deckCount`. They never read `BluffState` or other players' hands.
   - Multi-deck card-counting checks `(deckCount * 4) - ownRankCount < lastPlay.cardCount` to catch mathematically impossible claims.
   - Handles `pendingWinnerPlayerId` challenge windows cleanly (no illegal `Play` during a final-card challenge window) and uses seedable `Random` for deterministic replay.
2. **Dedicated `BotMatchRunner` (`apps/cardclub/lib/features/bluff/bot_match_runner.dart`):**
   - Riverpod `Notifier` managing a single `Timer` with a monotonic `_generation` counter so stale timers cannot fire after `restartSameSeed()`, `stopMatch()`, `pause()`, `winnerPlayerId != null`, or `dispose()`.
   - Exposes `BotSpeed.normal` (1000 ms) and `BotSpeed.fast` (150 ms), `setAnimationBusy(bool)` coordination hook, `stepOneBotTurn()`, and 6 `kDebugMode`-only `BotDebugScenario`s (`bluffChallenge`, `truthfulChallenge`, `largePile`, `consecutivePasses`, `finalCardWindow`, `winnerDeclared`) built via `BluffEngine`.
3. **Setup & Gameplay UI (`apps/cardclub/lib/features/lobby/bot_setup_screen.dart`, `main.dart`, `bluff_game_screen.dart`):**
   - Added **Play with Bots** on `CardClubHomeScreen` -> `BotSetupScreen` (minimum 2 players, default 4, no artificial 6-player cap, live roster preview, Normal/Fast speed, deck count, Equal All / Fixed Count distribution, Clockwise / Anticlockwise, and `kDebugMode`-only collapsible Fast Test Mode panel).
   - `BluffGameScreen(isBotMode: true)` reuses Mode 1's Switchable Table/Card Tabs and Expandable Half Table/Half Hand layouts, with a `kDebugMode`-only Fast Test bar (`SEED`, `Pause`/`Resume`, `Step Bot`, `Restart Seed`, `Speed` toggle).
4. **Scope Kept Strict:** No Challenge Reveal animation or Accelerating Collection Animation implemented yet; Phase 3 remains open on `phase-3-bluff-ui`.

### Files Added / Modified

- `packages/game_engine/lib/src/bluff_bot.dart` (new)
- `packages/game_engine/lib/game_engine.dart` (exported `bluff_bot.dart`)
- `packages/game_engine/test/bluff_bot_test.dart` (new)
- `apps/cardclub/lib/features/bluff/bot_match_runner.dart` (new)
- `apps/cardclub/lib/features/lobby/bot_setup_screen.dart` (new)
- `apps/cardclub/lib/main.dart` (added `Play with Bots` entry)
- `apps/cardclub/lib/features/bluff/bluff_game_screen.dart` (added `isBotMode` + `kDebugMode` Fast Test bar)
- `apps/cardclub/test/bot_mode_test.dart` (new)

### Verification Results (Post-Bot-Mode)

| Check | Result | Notes |
|---|---|---|
| `dart format --output=none --set-exit-if-changed .` | Passed | 51 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 20/20 passed (includes `bot_mode_test.dart` & multiplayer regressions) |
| `dart test packages/shared_models packages/card_engine packages/game_engine packages/networking` | Passed | 49/49 passed (includes 26/26 in `game_engine` with `bluff_bot_test.dart`) |

### Known Limitations

- Only one balanced bot strategy (`BalancedBluffBot`) is implemented; difficulty presets are deferred.
- Challenge Reveal & Accelerating Collection Animation are not yet implemented (deferred to the next unit after Bot Mode testing).

### Manual PC / Emulator Testing Instructions

1. Launch CardClub in debug mode on the Android emulator (no Wi-Fi or second device needed).
2. Tap **Play with Bots** → test decrementing players to `2`, incrementing past `6`, toggling `Normal`/`Fast`, and tapping **Start Game**.
3. Play a full match against bots, switching between **Table / Card Tabs** and **Half Table / Half Hand**.
4. Test the `Fast Test Mode (Dev Only)` panel (`Pause`/`Resume`, `Step Bot`, `Restart Seed`, and all 6 debug scenarios).

## 3C.12 — Spectator mode and testing tools

Play with Bots now offers Spectator Mode. All seats are bots. The Master Table receives only public information. Spectators can pause, step, resume, change speed and restart the seed. Debug scenarios now include all 13 ranks and a 30-card collection.

Both analyzers passed with fatal infos. All 34 Flutter and 52 Dart tests passed. A seven-bot replay produced the same action log across speeds. Verify control reach and long matches on Android.

## 3C.11 — Game feedback

Added five original offline WAV effects, Android SoundPool playback, haptic cues and animated bot remarks based on public events. Game feedback settings persist independently on Android. Fast mode suppresses game sounds and dialogue.

Both analyzers passed with fatal infos. All 32 Flutter and 52 Dart tests passed. The Android debug build passed and all five WAV files were verified in the APK. On hardware check volume balance, haptics and preference retention after restart.

## 3C.10 — Challenge and gameplay animations

The table animates the opening deal, plays, passes and discards from public state. Challenge announcements and outcomes precede collection by 1.8 seconds. Only the challenger's private hand flips the latest play face up. Normal bots wait for collection. Fast mode and live play can interrupt table effects.

Both analyzers passed with fatal infos. All 31 Flutter and 52 Dart tests passed. Check timing, turn interruptions, reduced motion and private reveals on the emulator and phone.

## 3C.9 — Master Table

Added textured felt, oval rails, initial avatars, gold turn highlights and face-down fans derived from public counts. The full table switches to rows if seats would overlap. Compact mode uses smaller seats and the latest action. Collection flights retain pile and seat targets.

Both analyzers passed with fatal infos. All 30 Flutter and 52 Dart tests passed. Widget tests cover 4, 6, 7 and 12 seats, portrait and landscape placement, long names and public-only rendering. Check contrast, scrolling and turn visibility on Android hardware.

## 3C.8 — Bot strategy and personalities

Setup shows six rotating seat profiles and four difficulty levels. Normal is the default. Bots weigh public challenge outcomes, pile size, remaining counts and their own cards. Restart resets memory and retains difficulty. Normal pacing varies independently of the strategy seed. Fast mode stays at 150 ms.

Both analyzers passed with fatal infos. All 52 Dart and 29 Flutter tests passed, including 12 seeded mixed-profile games and decision comparisons. Check difficulty balance and pacing in manual play.

## 3C.7 — Privacy Mode

The eye toggle covers the private hand immediately and flips six decorative backs into view. Hold to peek temporarily reveals the hand with controls disabled. Inactivity cancels peeking and leaves the hand hidden until manually revealed. The mounted hand retains selections. A hidden player gets a haptic cue on turn arrival.

Both analyzers passed with fatal infos. All 29 Flutter and 50 Dart tests passed, including hidden challenge results, preserved selection and interrupted peeks. Check Android app switching, recent-app previews, haptics and small-screen layouts on hardware. The UI cover does not enforce OS-level screenshot protection.

## 3C.6 — Received card highlights

The private fan tracks newly collected card IDs and shows a green outline and +N per rank after landing. Tap the badge to acknowledge without selecting. Using a stack also acknowledges it. Remaining marks clear when the local turn passes to another player.

Both analyzers passed with fatal infos. All 28 Flutter and 50 Dart tests passed, including offscreen receipt, scrolling, refresh and reduced motion. Check badge reach and contrast on Android.

## 3C.5 — Sorted collection flights

Live challenge resolutions send animated backs toward the recipient's public seat. Their private hand shows incoming cards flying into sorted slots, fading toward offscreen destinations. Launch intervals decrease and the batch takes at most 2.96 seconds. Badges update on arrival. Reduced motion skips the flights.

Both analyzers passed with fatal infos. All 27 Flutter and 50 Dart tests passed. New tests cover both outcomes, public privacy, staggered launches, merging and refresh without replay. Verify large piles, both layouts and scrolling during collection on Android.

## 3C.4 — Floating quantity controls

Tap a rank to select one or long-press to select all. The focused stack has circular minus, selected/total and plus controls. Tap the fraction to select the rest. Fully selected groups retain a dimmed lower control until deselected. Switching focus preserves partial selections.

Both analyzers passed with fatal infos. All 25 Flutter and 50 Dart tests passed, including partial selection, switching stacks, maximum and zero counts, long-press, Clear and a 104-card hand.

On a phone, check thumb reach at both edges, adjacent badge visibility, and rapid taps during flights. Device verification remains pending.

## 3C.3 — Sorted declaration ranks

The fresh-pile picker lists distinct held ranks from Ace to King. An active pile shows the locked rank in the selection summary and hides the picker. Play displays the selected quantity. Declaration eligibility is unchanged.

Both analyzers passed with fatal infos. All 25 Flutter and 50 Dart tests passed. Widget coverage includes reverse deal order, two rows at 360 logical pixels, a sparse hand and a locked rank absent from the next player's hand.

On Android, verify the picker reappears after a pile reset and stays readable with larger system text. Device checks remain pending.

## 3C.2 — Circular hand scrolling

Both fans now move cards around a fixed center. Swipe velocity drives a bounded spring snap. Center cards grow by up to 4%. Badge and flight positions use the same arc. Small hands stay centered.

Both analyzers passed with fatal infos. All 25 Flutter and 50 Dart tests passed. The new widget test checks the arc, snapping, tapping and selection across flings to both ends.

On Android, check slow drags and fast flings on both rows, badge clearance, and selection near the edges. Device verification remains pending.

## 3C.1 — Flexible card quantities

Only the declared rank stays locked. The engine accepts any nonempty set of distinct owned cards during a legal play turn. The hand and bots follow the same rule. Protocol v1 keeps requiredCardCount as null. The actual latest play count remains public.

Dart and Flutter analysis passed with fatal infos. All 50 Dart and 24 Flutter tests passed. Coverage includes smaller and larger replies, a final-card reply, private challenge reveal and whole-pile collection.

Manual check pending on Android. Open with two 3s, reply with one, then three, challenge and verify only the challenger sees the last three and the loser receives six. Phase 3 remains open.

## Step D - 3D.1 and 3D.4
Moved counts above the exposed left corner. Combined the badge and selection updates because they share controls. Tapping a rank raises all remaining cards. Tapping a raised card returns only that ID. Removed the quantity buttons.
Both analyzers clean, 35 Flutter and 53 Dart tests passed. No protocol changes or new ADRs.
Phone check pending. With A, 2, 2, Q, Q, Q, K verify badges over 2 and Q while scrolling. Raise all queens, return the middle one and confirm two remain highlighted.

## Step D - 3D.2
Added all 13 supplied backs to Game feedback, defaulting to design 8. Android remembers the local selection. Privacy, table fans, pile and face-down motion share one design. No protocol or architecture changes.
35 Flutter and 53 Dart tests passed, both analyzers clean. Debug APK built and atlas entry verified.
Phone check pending. Choose the last back, hide the hand, play and challenge, then relaunch and verify the same back without adjacent design edges.

## Step D - 3D.3
Master Table flights settle individually into stable, offset layers with visible edges, shadows and a small bounce. Discards lift from the top. For large piles the renderer retains the base and latest 11 layers. Public counts remain exact.
35 Flutter and 53 Dart tests passed, both analyzers clean. No protocol changes or new ADRs.
Phone check pending. Play two cards, add a second batch, then pass around. Check landing alignment and pile clearing on compact and dedicated tables.

## Step D - 3D.5
The button beside the turn label switches between grouped ranks (default) and individual cards in the circular fan. Selection, return targets and received markers track physical card IDs.
35 Flutter and 53 Dart tests passed. Both analyzers clean. No protocol changes or new ADRs.
Phone check pending. Toggle with a partial selection, scroll a large hand, and verify newly received highlights on both views.

## Step D - 3D.6
Long press lifts a rank or single card. Neighbors shift to preview the drop, edge scrolling reaches distant cards, and haptics follow preferences. Each mode keeps its own local order. Dragging pauses while new cards land.
38 Flutter and 53 Dart tests passed. Both analyzers clean. No protocol changes or new ADRs.
Phone check pending. Drag across both edges, verify haptics and confirm a quick swipe still scrolls.

## Step D - 3D.7
Sort restores automatic rank and suit order in the active view only. Both manual layouts retain held cards across turns and append new cards or ranks. Existing ranks absorb duplicates in grouped mode.
40 Flutter and 53 Dart tests passed. Both analyzers clean. No protocol changes or new ADRs.
Phone check pending. Arrange each view, collect a pile, select cards and sort. Verify the other view keeps its arrangement.

## Step D - 3D.8 and sign-off
The portrait split starts at 32%. Empty selection space collapses to a gesture hint. Pass, Play and Challenge stay below the scrollable hand inside the safe area. Tap the Bluff title to toggle bot tools in debug matches. Spectators start with tools visible.
41 Flutter and 53 Dart tests passed, both analyzers clean. Verified fixed actions at 320 x 360 and updated the swipe test to follow the expanded fan. Android debug APK built offline. No protocol or architecture changes.
Pending device checks before sign-off
- Play a complete match and rematch between an Android emulator and phone. Check hidden hands and challenge collection.
- Check small-screen scrolling, declaration access, privacy, bot tools, sorting and drag feel with a large hand.

## Step E - Android performance

Measured on a realme RMX3761 at 60 Hz using the standalone Flutter profile entry point. From apps/cardclub run "flutter run --profile -t tool/profile_hand.dart" on an unlocked physical phone. Capture CCBench lines from Flutter logs. Run "flutter run --profile -t lib/main.dart" afterward to restore normal launch. The benchmark is excluded from the normal app.

Seed 321, four seats, two decks, 26 individual cards, compact table. One warm-up followed by three runs. Each run deals, scrolls out and back, selects a card and resets the selection, plays three four-card batches and challenges. The harness drives the actual hand surface and table using projections, without bot think time, network traffic or the surrounding lobby. Idle gaps do not generate frame samples. Phase boundaries use delays for batched frame delivery. These are stage times, not input latency or presentation FPS.

Median of the three warm per-run 95th percentiles in milliseconds. Over counts frames where either build or raster took more than 16.667 ms, pooled across runs.

| Activity | UI before / after | Raster before / after | Over before | Over after |
|---|---|---|---|---|
| Deal | 8.80 / 5.66 | 17.71 / 14.66 | 33/279 | 4/284 |
| Scroll | 9.81 / 5.11 | 19.57 / 14.96 | 47/429 | 30/426 |
| Select | 7.01 / 5.33 | 16.10 / 13.87 | 7/107 | 2/111 |
| Pile | 6.09 / 3.27 | 18.12 / 12.60 | 22/310 | 4/314 |
| Collect | 9.25 / 5.57 | 17.73 / 15.57 | 41/694 | 14/657 |

- Baseline 150/1819 (8.25%). Table-only experiment 217/1765 (12.29%). Combined 54/1792 (3.01%). Tested table work first because raster time dominated. Results describe the combined patch, not individual effects.
- Reuse settled layers, isolate moving backs, batch felt grain, paint the chosen back directly from a shared sheet, and use offset shadows without per-card blur. Cache sorted hand data between parent updates. Fans over 13 slots mount only nearby cards plus a drag buffer. Selection, pending landings and manual order remain keyed by card identity.
- Post-run process PSS snapshots were 195091 KB before and 162036 KB after. These are not peak measurements. Cold deal still stutters (16/16 over before, 18/31 after). Warm scrolling varied from 27/130 over to 0/148. No guarantee of steady 60 FPS.
- Both analyzers clean. 42 Flutter and 53 Dart tests passed. Full-deck test covers both ends of individual and raised fans. No architecture or protocol changes.
- Manual sign-off pending. Check card-back sharpness, shadows, privacy and edge dragging during a real match. Verify challenge collection, full multiplayer match and rematch with emulator and phone.

### Opening fan follow-up
Initialize the scroll position and first-frame geometry together. An even-length fan uses the earlier middle slot, matching the supplied ten-rank example. Short hands remain centered. A new deal resets the fan, ordinary turn changes keep the swipe position.
43 Flutter and 53 Dart tests passed. Both analyzers clean. Phone check pending for the opening hand and rematch.

## Step F - 3F.1
Repeated joins replay the existing seat. Only its current connection can act or leave. Replaced and disconnected transports release their subscriptions. A public-only rematch snapshot clears the previous private hand. A player who missed the deal sees the public table until dealt in again. Documented v1 behavior without changing the wire format.
Four membership regressions failed before the fix and passed afterward. Added a public-only UI check. 57 Dart and 44 Flutter tests passed, both analyzers clean.
Manual checks pending. Drop one phone before rematch, start with remaining players, then reconnect it. Verify the old hand is gone and the next deal restores its hand. No game-rule changes.

## Step F - 3F.2
Waiting players enter once a connected match snapshot is available, including when it arrives before the screen mounts. Failed starts stay on configuration. Android Back uses the same session cleanup as Exit. Double taps and outdated asynchronous completions cannot replace the current room. An interrupted join stops waiting for a lobby after the connection closes.
59 Dart and 47 Flutter tests passed. Both analyzers clean. No protocol or gameplay changes.
Manual checks pending. Join and immediately start, disconnect during setup, use Android Back while joining and playing, and verify the next room opens cleanly on physical devices.

## Step F - 3F.3
Host IP refresh skips unchanged results, clears lost addresses and stops scanning during matches. The first connection now runs alongside gateway discovery. Candidate attempts share an eight-second budget. The WebSocket upgrade confirms TCP connectivity without a separate probe. QR joins check the existing v1 room ID in both directions. Manual entry remains available.
59 Dart and 51 Flutter tests passed. Both analyzers clean. Local tests cover stale QR rejection, same-code fallback between two rooms, wrong code handling and host interface changes. No gameplay changes.
Physical checks pending. Compare joining on hotspot and Wi-Fi, rescan after changing the host network and verify manual fallback. Phone join latency has not been measured.

## Step F - 3F.4 and phase gate

- Three and seven concurrent WebSocket guests completed both host roles locally. Checked immediate start, seat count, per-seat private deals, disconnect on turn, same-seat reconnect, winner agreement, rematch, closure and rebinding the port. A separate replay test confirmed that a duplicate sequence changes state once.
- Android profile run passed on the realme RMX3761 hosting three emulator clients over the PC hotspot, without USB port forwarding. Four seats played the first game. The three guests played the rematch with the realme acting as a dedicated public table. Both endpoints reported PASS. The standard profile app was restored and launched on both devices. The headless emulator was stopped.
- The scripted run uses the real authority, WebSockets and loopback with synthetic players. It bypasses camera and screen interaction. Reconnection was an intentional client disconnect, not a radio failure. No second physical phone or separate shared router was tested.
- One existing challenge test read the state before delivery under load. Changed its fixed delays to waits for the expected authoritative turn. Final results were 60 Dart tests and 53 Flutter tests passing, both analyzers clean. No production logic, protocol or architecture changes in this unit.
- Manual sign-off remains open. Scan the room QR between physical phones, start immediately, play and rematch using the normal UI. Repeat on a phone hotspot and a shared router. Check the disconnect notice and manual reconnect after disabling and restoring Wi-Fi.

## Step G — Card memory and loading

- OPT.1 retains rows 208 through 511 of the five original sheets at native resolution. Estimated steady RGBA storage for all sheets drops from 30.0 to 12.6 MiB. This excludes graphics overhead and temporary full decodes. Original assets and APK art size are unchanged.
- OPT.2 starts sequential warmup on entry to a Bluff route. On-demand loads share pending requests. Overlapping routes retain images until the final route is disposed. Stale decodes cannot replace a new cache. No rules, network, animation timing or navigation flow changes.
- All 60 Dart and 56 Flutter tests passed. Both analyzers were clean. Native retained pixels matched exactly for all sheets. At widths 42 and 120 the 52 faces and 13 backs differed by at most one channel level out of 255 after filtering. Badge tests now count only quantity labels, excluding fallback rank text.
- No plan deviation or architecture change. No Android device was connected. Compare profile runs on the same phone for home memory, cold bot and multiplayer deals, scrolling, privacy, collection, rematch and memory after returning home. Check for placeholders or first-deal delay from the extra crop work. Peak RAM and frame timing remain unverified.

## Step H — OPT.3 Rebuild reduction

- The fan already caches grouping on motion ticks. Reused the card visual subtree in PlayingCardWidget instead of duplicating that cache. Kept tap callbacks outside the cached subtree. Scoped continuous divider changes to a ValueListenableBuilder and reused hand and table widgets while resizing.
- Six scroll steps changed 78 and 64 retained artwork widget instances before and zero after for 13 and 104 cards. A moving collection card retained its artwork. Four divider samples previously differed from the initial app bar and zero did after. The new mid-drag test verified privacy, turn, pile and hand changes. Both analyzers clean, 60 Dart and 59 Flutter tests passed.
- RMX3761 profile benchmark (tool/profile_hand.dart), baseline, updated, updated, baseline. Six warm rounds per version. Median of per-round median UI milliseconds for scrolling fell from 2.855 to 2.59 and collection from 3.145 to 2.86. All warm scroll frames met the 16.67 ms budget on both versions. Overall warm frames above budget rose from 5/3624 to 9/3624, including 3 versus 8 pile frames. No overall smoothness improvement established.
- Cold deals were uneven (12/25 and 18/45 slow before, 10/10 and 25/33 after). The benchmark preloads at startup and does not measure the normal setup route. Check cold deals and pile animation in the normal app, plus privacy and table dragging on two phones. No rules or protocol changes. Installed and launched the standard profile app from lib/main.dart on the realme after benchmarking.

## Step I — OPT.3B Deal and pile measurements

- Added tool/profile_deal.dart. Run from apps/cardclub with flutter run --profile -t tool/profile_deal.dart on an unlocked phone. Leave the screen untouched until CCBench done. Restore the normal entry with flutter run --profile -t lib/main.dart. One interrupted trial was excluded.
- Uses the home, setup and game screens, four seats, seed 321 and paused bots. Scripted navigation replaces manual taps. Each run includes three 52-card setup deals, two 104-card setup deals, a direct 104-card route without setup, and three each of one- and four-card plays. The direct route runs after the first game, so it does not measure process startup. Frame build timestamps separate late batches. Startup and setup are outside deal windows.
- Tested per-frame seat coordinates and skipping landed cards. Dropped combined transforms after 33/372 slow setup-104 frames versus 14/374 in the original. Then tested the original motion with simpler single-back layout and shared fan content. Final sequence was baseline, candidate, candidate, baseline, candidate, baseline. RMX3761 profile mode, 16.67 ms threshold for either build or raster. The final pair ran after builds completed.

| Metric | Step H baseline | Second candidate |
| --- | ---: | ---: |
| First 52-card deal slow frames | 12/269 | 12/272 |
| All deals slow frames | 57/1669 | 73/1661 |
| Pile slow frames | 12/622 | 17/620 |
| Median of deal UI / raster medians (ms) | 2.935 / 14.19 | 2.865 / 14.13 |
| Median of pile UI / raster medians (ms) | 2.39 / 13.52 | 2.25 / 13.35 |

- High variance. One candidate 104-card deal had 22/87 slow frames. The last candidate run had 19/763 slow frames versus 23/765 for the final baseline. No repeatable smoothness gain across all runs. Retained Step H rendering and timing. No gameplay, artwork or protocol change. Next investigate raster spikes with a device trace before changing rendering again.
- Added card centering, border, two-deck timing, live resize and rematch checks. Existing tests cover interrupted dealing and layered pile landings. Manual verification remains open for actual phone-to-phone play and first-deal behavior on other devices.
- Final verification passed 60 Dart and 61 Flutter tests and both analyzers. Rebuilt lib/main.dart in profile mode, installed it on the realme and confirmed a successful launch.

## Step J — Last-play badge

Both table layouts share a small gold and emerald count above the last player's seat. The badge reads the public last play and requires a nonempty pile. Passing preserves the count. A new play replaces it and a cleared pile removes it. Seat geometry and turn highlighting stay unchanged. The 180 ms pop respects reduced motion. No protocol or rule changes.

Testing, analysis and installation skipped at user request. Unverified cases include compact wrapped seats, full table, same-player repeat plays, passes, challenge resolution and accessibility.

## Step K — Offline joining and player names

- Moved lobby-only discovery into Phase 3 at user request. Retained direct QR and manual fallback in Advanced. Excluded mobile data including the realme seth_lte interface and VPN candidates. The screenshot established a timeout but not its exact cause.
- Added locally saved first-use names and profile edits. Multiplayer changes use the existing seat and versioned lobby list. Gameplay and hand projections stay unchanged.
- Earlier local networking run passed 18 tests including a loopback discovery, code mismatch, stale session, rename and play scenario. Initial Flutter run had 60 passes and one host lobby Material assertion. Wrapped Advanced in a transparent Material. User requested no further connection testing and will verify devices. Final UI and discovery on an actual hotspot remain unverified. Both devices need the update for code-only joining. Networks that isolate clients may block both discovery and direct connections.
- Final profile build installed and launched on the realme RMX3761. No further connection testing performed.

## Step L.1 — Multiplayer response time

- Play, Pass and Challenge signal a pending move in the action row. Repeated taps are guarded across hand layout changes. The authority still decides turns and accepted cards. Rejection retains the selection. Disconnect, exit, a fresh table, an error or an eight-second timeout clears the guard. Timeout warns the player and does not retry.
- Removed the extra UI update after writing a move. Build one public projection, JSON map and log per broadcast. Compute each private hand and challenger reveal independently. Decode the public table once per snapshot. Protocol v1 still carries both public copies. No gameplay or protocol change.
- Passed 43 local Dart tests, 52 selected Flutter checks, Dart analysis and Flutter analysis. Fixed a touch ID collision in the divider test. Connection checks and phone profiling excluded by request. No end-to-end latency measurement or installation. Manual check pending for delayed confirmation, rejected moves and reconnect during submission on two phones.

## Step L.2 — Smaller multiplayer updates

- Added optional singlePublicView to v1 joins. Only supporting connections omit the duplicate public table inside privateView. Rejoin negotiates again. The host still sends full snapshots and separate private hands. No gameplay changes. See docs/protocol.md.
- Seed 42, one playing host, all guests updated. Compared total guest UTF-8 JSON envelope bytes with the same updates reconstructed in the original shape. Excludes host loopback, framing and compression.

| Players | Deal | First play | Challenge |
| --- | --- | --- | --- |
| 4 | 6433 → 4696 | 6562 → 4792 | 7651 → 5539 |
| 6 | 9993 → 6728 | 10248 → 6928 | 11901 → 8011 |

- Four in-memory tests and both analyzers passed. Checked mixed formats, reconnect in both directions, separate hands, challenger-only reveal and dedicated public table. No live connections, phone installation or latency measurements. Manual check pending for two devices with mixed versions and rejoin.
- Follow-up installation requested while planning Step L.3. Built the Step L.2 ARM64 profile APK and confirmed installation and launch on realme RMX3761. No connection tests performed.

## Step L.3 — Gameplay cues and opening declarations

The approved addition lets players declare any of the 13 ranks on an empty pile. Only the private picker marks held ranks with dots. Solid green marks the declaration. Turn guidance, claim previews and the collection result reuse existing space. No rules or protocol changes.

Both analyzers passed. 53 focused Flutter tests and 43 core tests passed, including a narrow-screen bluff with an absent rank and a pass preserving the claim. Installed and launched the arm64 profile build on realme RMX3761. Connection tests excluded by request.

Manual check pending on two phones. Declare an absent rank, verify the other phone sees only the claim, pass, challenge and check the pile recipient.

## Step L.4 — Minimal gameplay layout

Split layouts show the turn in the visible hand. Hidden hands and standalone tables retain public guidance. The narrow split uses a slim grip with a full-width touch area and accessible label. The collapsed summary remains. Reduced fan and picker gaps and retired the hint after a successful reorder. No engine or protocol changes.

An edge-drag regression exposed a scroll reset when the hint disappeared. A stable fan key fixed it. All 53 focused Flutter tests and 43 core tests passed. Flutter and Dart analysis passed. Connection and phone checks left to the user.

Manual checks pending on a phone. Drag a card to the last slot, resize and collapse the table, hide the hand and verify turn guidance.

## Step L.5 — Player badges, pile and actions

The latest play replaces the compact avatar or the full seat’s miniature fan. Long names shorten before the remaining count. The tooltip and accessibility label retain the full name. The pile shows up to eight staggered backs with matching flight positions and the exact public count. Enabled Challenge uses gold alongside the existing green Play and neutral Pass. No rules or protocol changes.

55 local Flutter tests and 43 core tests passed. Added coverage for a 320-wide table, badge changes across passes and plays, and empty through 104-card piles. Phone and connection checks remain manual.

On a phone, compare the two counts after a play, pass and challenge. Check the pile clears and the badge disappears.

Flutter and Dart analysis passed after the test formatting fix.

## Step L.6 — Home and multiplayer lobbies

Home groups Host and Join above solo play. The editable profile and first-visit prompt remain. Room screens share a scrolling layout with fixed actions. Host and waiting screens share a roster with host and self labels, connection status and full names on long press. The host close icon replaces the duplicate Cancel button. Join keeps four-digit text input, QR scanning and collapsed Advanced controls. No changes to transport, configuration or game rules.

Manual checks pending on two phones. Verify QR scanning and code entry on a shared hotspot, rename a player, reconnect, then configure and start a game. Live connections and device installation were excluded from this step.

62 focused Flutter tests and 43 core tests passed. Both analyzers passed. Local fixtures covered a short home screen, 18 players, disconnection, leading zeros and keyboard insets.

## L.16b — Automatic guest recovery

Guest actions remain blocked until the host restores the match snapshot. Failed handshakes close their transport. Background time no longer consumes the retry budget. No protocol or rule changes.

Both analyzers passed. 122 Flutter tests and 79 Dart tests passed. The unreachable-host network test was excluded. On two phones, interrupt guest Wi-Fi, resume after 30 seconds in the background, and verify that the correct hand returns before actions unlock. Repeat across a rematch.
## L.16c — Pending action verification

In numbered matches a refresh without an acknowledgment keeps the action pending. Legacy hosts retain the state-change fallback. Flutter analysis passed and all 123 Flutter tests passed. Verified ARM64-only native libraries and APK v2 signature with the existing debug signing configuration. On two phones, try simultaneous opening moves and verify that each player can act again after confirmation or rejection.

## Declaration picker follow-up

Only the selected rank is green. The narrow-screen test verifies equal backgrounds for held and absent ranks and a manual bluff. All 123 Flutter tests and Flutter analysis passed. The earlier ARM64 build predates this change.

## FEEL.4D — Continuous placement

The screen overlay measures the pile after layout, tracks scrolled selection positions and matches the size of the settled card. The pile and local flights share arrival timing. Remote landing feedback waits for the card and pending audio clears on an interrupting pass.

Both analyzers passed. All 160 Flutter tests passed with two workers. The guest room-closure assertion failed once under default concurrency and passed in isolation and on rerun. 83 Dart tests passed with the unreachable-host probe excluded. No device testing or APK build.

On a phone, play single and grouped cards after moving the divider. Check that the flip crosses the divider without a jump, each layer settles once and only one slap plays. Repeat with a remote player, toggle privacy during a flight and confirm End Room reaches the guest.

