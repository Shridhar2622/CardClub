# Phase 2 Plan: Card & Game Engine (Revised)

- **Phase:** 2 — Card & game engine
- **Status:** Revised Draft — awaiting approval & ambiguity confirmation
- **Branch:** `phase-2-card-game-engine` (branched from `main`)

## 1. Goal

Implement `card_engine` (multi-deck support, seedable shuffle, two configurable dealing modes) and a complete, pure-Dart **Bluff** engine in `game_engine` (with card/view models in `shared_models`), verified by TDD unit tests, hidden-information projection tests, and deterministic full-game simulations—with **zero Flutter imports**, **zero networking**, and **zero UI**.

## 2. Scope

### In Scope
- **Pure-Dart Card Primitives (`packages/shared_models`):**
  - `Suit`, `Rank`, `PlayingCard` (each physical card copy carries a unique `cardId` so multi-deck duplicates remain distinct instances, independent of visual appearance).
  - `BluffPublicView` and `BluffPlayerView` (separate public and private projections for `publicView()` and `viewFor(playerId)`).
- **Multi-Deck, Seedable Shuffle, and Deal (`packages/card_engine`):**
  - Configurable `deckCount >= 1` (`52 * deckCount` cards).
  - Seedable Fisher-Yates `shuffle(Random random)` for deterministic, reproducible tests.
  - Two distribution modes for `N` players (no hard-coded cap at 6):
    1. **Equal all:** Distribute all available cards equally (`totalCards ~/ playerCount` each); remainder cards are excluded.
    2. **Fixed count:** Host selects `cardsPerPlayer`; every player receives exactly `cardsPerPlayer` cards; remaining cards are excluded.
- **Pure-Dart Bluff Engine (`packages/game_engine`):**
  - Pure transition function: `(BluffState state, BluffAction action) -> (BluffState newState, List<BluffEvent> events)` with no Flutter imports, networking, UI, timers, or global state.
  - Configurable `TurnDirection` (`clockwise` or `anticlockwise`).
  - Concrete Bluff rules as specified in Section 3 below.
  - **Do not freeze** a generic multi-game interface yet (deferred to Phase 8).

### Out of Scope
- Any Flutter UI, animations, or `apps/cardclub` changes.
- **Card Appearance & Themes (Parked for Phase 4):** Classic Light (white face, red Hearts/Diamonds, black Spades/Clubs, traditional face-card artwork) and Classic Dark (black face, red Hearts/Diamonds, white Spades/Clubs, matching dark card-back), reusable theme-based card renderer, dynamic number cards, replaceable face-card artwork.
- Networking, `LoopbackTransport`, `WebSocketTransport`, or SQLite persistence (Phase 3).

---

## 3. Bluff Rules Specification

### 3.1 Game Configuration
- `deckCount >= 1`
- `DistributionMode`:
  - `equalAll`: each player gets `(52 * deckCount) ~/ playerCount` cards; remainder excluded.
  - `fixedCount(int cardsPerPlayer)`: each player gets `cardsPerPlayer` cards (validated `1 <= cardsPerPlayer` and `cardsPerPlayer * playerCount <= 52 * deckCount`); remainder excluded.
- `TurnDirection`: `clockwise` or `anticlockwise`.
- `playerIds`: ordered seat list of `N` players (no hard-coded cap at 6).

### 3.2 Starting and Playing
- **Opening play of the game:** Any player may initiate the very first play (until that first play occurs, no player is locked in as the only starter).
- **Establishing the pile:** The first play of a round sets both:
  - `declaredRank` (any `Rank`)
  - `requiredCardCount` (number of cards played, `>= 1`)
- **Subsequent plays on the same pile:** Every subsequent play in that pile must:
  - Contain **exactly `requiredCardCount` cards**.
  - Declare the **same `declaredRank`**.
- Players may play truthful cards or bluff. Played cards remain **hidden** from all players.

### 3.3 Player Actions (On Turn Only)
When it is a player's turn, they may choose one of:
1. **Play cards:** Play `requiredCardCount` cards (or `>= 1` cards + `declaredRank` if starting a new round).
2. **Pass:** Skip playing on this turn. After passing, the player can still get another opportunity when the circular turn order reaches them again.
3. **Challenge:** Challenge the **most recent play** on the active pile. A player can **only** challenge when their turn arrives (no out-of-turn interrupts).

### 3.4 Challenge Resolution
When a player challenges the most recent play:
- **Private reveal:** Only the **challenger** privately sees the identities of the challenged cards (in `viewFor(challengerId)`). Other players and `publicView()` must **not** see the revealed card identities.
- **Authority validation:**
  - **Bluff caught** (at least one card in the most recent play != `declaredRank`):
    - The **challenged player** collects the entire accumulated pile into their hand.
    - The **challenger** gets the next turn.
  - **Truthful play** (all cards in the most recent play == `declaredRank`):
    - The **challenger** collects the entire accumulated pile into their hand.
    - The **challenged player** gets the next turn.
- The pile is cleared after resolution, and the next-turn player initiates the next round.

### 3.5 Passing and First Passer
- Initially (and at the start of each new round), `firstPasserId = null` and `consecutivePasses = 0`.
- When a player **passes**:
  - If `firstPasserId == null`, set `firstPasserId = playerId`.
  - Subsequent passes do **not** change `firstPasserId`.
  - Increment `consecutivePasses`.
- **Whenever any player plays cards:**
  - **Reset `firstPasserId = null`** and reset `consecutivePasses = 0`.
  - The next player who passes after that play becomes the new `firstPasserId`.
- Players continue getting opportunities in the selected circular direction (`clockwise` or `anticlockwise`), and a player who passed earlier can still play, challenge, or pass when their turn returns.
- **Pile discard condition:**
  - Every player must pass once after the latest play before the pile can be discarded.
  - The threshold is **`N` consecutive passes**, where `N` is the number of players (including the player who made the latest play, who gets another opportunity to play or pass).
  - When `consecutivePasses == N` without anyone playing cards or challenging:
    1. Discard the entire accumulated pile (removed from play).
    2. The player stored in `firstPasserId` initiates the next round.
    3. Reset pile-related state (`firstPasserId = null`, `consecutivePasses = 0`, `declaredRank = null`, `requiredCardCount = null`, `lastPlay = null`).
- **Challenge interaction:** A challenge resolves the pile according to Section 3.4 and clears the pile/round state (`firstPasserId = null`); the normal pile-discard rule does **not** apply to a challenged pile.

### 3.6 Winning
- The first player to reach **0 cards** wins.
- If a player plays their final card(s), their victory remains **subject to a possible challenge**.
- A truthful final play (unchallenged, or challenged and found truthful) results in that player winning.
- A caught bluff on a final play results in that player collecting the pile (so they do not win, and play continues).

---

## 4. Remaining Confirmations Before Build

1. **First-passer tracking & `N` consecutive passes (Resolved):**
   Finalized: `Pass` sets `firstPasserId` if `null` and increments `consecutivePasses`; `PlayCards` resets `firstPasserId = null` and `consecutivePasses = 0`; pile discards at **`N` consecutive passes** (`firstPasserId` leads next).
2. **Final-card play (`0` cards in hand) — challenge window:**
   Suppose `A` plays their last card(s) and now has `0` cards:
   - *Option 1 (Recommended):* Turn advances normally (`B`, `C`, `D`, ...). While `A` has `0` cards and `A`'s play is the unchallenged last play, other players may **Challenge `A`** or **Pass**. Once all `N - 1` other players pass without challenging `A` (or a challenge against `A` fails), `A` immediately wins!
   - *Option 2:* Only the very next player (`B`) gets a single chance to challenge `A` or pass; if `B` passes, `A` wins immediately.
3. **Player holding fewer cards than `requiredCardCount`:**
   If `requiredCardCount` is `3` and `B` only has `2` cards left, `B` cannot match `requiredCardCount` (`3`), so `B` can only **Pass** or **Challenge**. Confirming this is intended.
4. **How long challenge-revealed cards stay in `viewFor(challengerId)`:**
   Proposed: `viewFor(challengerId)` keeps `lastChallengeReveal` until the next play/round starts, while `publicView()` only shows `lastChallengeSummary` (zero card identities).
5. **Passing on an empty pile:**
   Proposed: On the opening turn of a new round (when the pile is empty), the leading player **must play** (cannot `Pass`). Confirming this is intended.

---

## 5. Key Game Scenario Examples

### Scenario A: First Passer Starts the Next Round (`N = 4` consecutive passes)
Players: `A, B, C, D` (clockwise).
1. `A` → Plays (establishes `declaredRank` & `requiredCardCount`; `firstPasserId = null`, `consecutivePasses = 0`).
2. `B` → Passes (`firstPasserId = B`, `consecutivePasses = 1`).
3. `C` → Passes (`firstPasserId = B`, `consecutivePasses = 2`).
4. `D` → Passes (`firstPasserId = B`, `consecutivePasses = 3`).
5. `A` gets another turn:
   - If `A` → Passes (`consecutivePasses = 4 == N`): pile is discarded, **`B` (`firstPasserId`)** initiates the next round, pile state resets (`firstPasserId = null`, `consecutivePasses = 0`).
   - If `A` → Plays: resets `firstPasserId = null` and `consecutivePasses = 0`, passing sequence starts fresh.

### Scenario B: A New Play Resets the First Passer (`N = 4` consecutive passes)
Players: `A, B, C, D` (clockwise).
1. `A` → Plays (`firstPasserId = null`, `consecutivePasses = 0`).
2. `B` → Passes (`firstPasserId = B`, `consecutivePasses = 1`).
3. `C` → Passes (`firstPasserId = B`, `consecutivePasses = 2`).
4. `D` → Plays (**resets `firstPasserId = null`** and `consecutivePasses = 0`).
5. `A` → Passes (**`firstPasserId = A`**, `consecutivePasses = 1`).
6. `B` → Passes (`firstPasserId = A`, `consecutivePasses = 2`; note `B` also had the opportunity to challenge `D` here).
7. `C` → Passes (`firstPasserId = A`, `consecutivePasses = 3`).
8. `D` gets another turn:
   - If `D` → Passes (`consecutivePasses = 4 == N`): pile is discarded, **`A` (`firstPasserId`)** initiates the next round, pile state resets (`firstPasserId = null`, `consecutivePasses = 0`).
   - If `D` → Plays: resets `firstPasserId = null` and `consecutivePasses = 0` again.

### Scenario C: Challenge Resolution & Private Reveal
1. `A` plays 2 cards declaring `Aces` (actually plays `Ace♠` and `7♦` — a bluff).
2. On `B`'s turn, `B` chooses `Challenge`.
3. **Privacy check:** `viewFor(B)` contains `[Ace♠, 7♦]`; `viewFor(A)`, `viewFor(C)`, `viewFor(D)`, and `publicView()` do **not** contain `[Ace♠, 7♦]`.
4. Authority sees `7♦ != Ace` → bluff caught!
5. `A` collects the entire pile into `A`'s hand; the pile is cleared; **`B` (challenger)** gets the next turn.
*(Conversely, if `A` had played `[Ace♠, Ace♥]`, `B` collects the entire pile, and **`A` (challenged player)** gets the next turn.)*

### Scenario D: Final-Card Play Subject to Challenge
1. `A` has 1 card left (`Queen♣`) and plays it declaring `Queen` (`A` now has 0 cards).
2. `A` does **not** win yet; turn moves to `B`.
3. If `B` challenges and `A` actually played `King♣` (bluff), `A` picks up the pile and the game continues.
4. If `A` actually played `Queen♣` (truthful), `B` picks up the pile and **`A` wins**! (Or if all other players pass without challenging, **`A` wins**.)

### Scenario E: Multi-Deck & Fixed Distribution (Anticlockwise)
- Config: `2` decks (`104` cards), `4` players (`A, B, C, D`), `fixedCount(10)` cards each, `anticlockwise`.
- `40` cards dealt (`10` each), `64` excluded.
- If `A` initiates the first play, turn order goes `A → D → C → B → A`.

---

## 6. Tasks (Tests First for Every Unit)

- [x] **Task 2.1 — Card models & projections (`packages/shared_models`):** Write tests for `Suit`, `Rank`, `PlayingCard` (unique `cardId`, JSON round-trip), and `BluffPublicView` / `BluffPlayerView`; then implement.
- [ ] **Task 2.2 — Multi-deck, seedable shuffle, and deal (`packages/card_engine`):** Write tests for `Deck.create(deckCount: N)`, deterministic `shuffle(Random(seed))`, `equalAll` deal (remainder excluded), and `fixedCount` deal (validating bounds, no cap at 6); then implement.
- [x] **Task 2.3 — Bluff state, turn loop, and first-passer tracking (`packages/game_engine`):** Write failing tests for opening play (any player), `requiredCardCount` / `declaredRank` enforcement, clockwise & anticlockwise turns, `firstPasser` assignment on pass and reset on play, and Scenario A & B pile-discard flows; then implement.
- [x] **Task 2.4 — Challenge resolution, final-card win, and full simulations (`packages/game_engine`):** Write failing tests for truthful challenge, caught bluff, final-card bluff vs. truthful win, and multi-player seeded full-game simulations; then implement.
- [x] **Task 2.5 — Hidden-information & determinism tests (`packages/game_engine`):** Write tests proving `publicView()` never contains private cards, `viewFor(other)` never contains another player's hand or challenge-revealed cards, and only `viewFor(challengerId)` receives challenged card identities.
- [x] **Task 2.6 — Verify & Report:** Verify zero Flutter imports in `shared_models`, `card_engine`, and `game_engine`; run `dart format`, `dart analyze --fatal-infos`, `flutter analyze --fatal-infos`, `dart test`, and `flutter test`; write `docs/phases/phase-2-report.md`; update `docs/PHASES.md` to `awaiting sign-off`.

## 7. Files and Packages Touched

- `packages/shared_models/` (`lib/src/card.dart`, `lib/src/bluff_views.dart`, `lib/shared_models.dart`, `test/...`)
- `packages/card_engine/` (`pubspec.yaml`, `lib/src/deck.dart`, `lib/card_engine.dart`, `test/...`)
- `packages/game_engine/` (`pubspec.yaml`, `lib/src/bluff_*.dart`, `lib/game_engine.dart`, `test/...`)
- `docs/phases/phase-2-plan.md`, `docs/phases/phase-2-report.md`, `docs/PHASES.md`

## 8. Exit Checklist

- [ ] All 5 ambiguities in Section 4 confirmed by user before implementation.
- [ ] `shared_models`, `card_engine`, and `game_engine` have zero Flutter imports/dependencies.
- [ ] `card_engine` tests pass (multi-deck, deterministic seeded shuffle, `equalAll` & `fixedCount` deal, no 6-player cap).
- [ ] Full simulated Bluff games pass in automated `game_engine` tests (clockwise & anticlockwise).
- [ ] Hidden-information projection tests pass (`publicView()`, `viewFor(playerId)`, and challenger-only reveal).
- [ ] Seeded runs are proven reproducible.
- [ ] `dart format`, `dart analyze --fatal-infos`, `flutter analyze --fatal-infos`, `dart test`, and `flutter test` all pass.
- [ ] `docs/phases/phase-2-report.md` written and `docs/PHASES.md` updated to `awaiting sign-off`.
