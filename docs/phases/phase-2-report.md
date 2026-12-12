# Phase 2 Report: Card & Game Engine

- **Phase:** 2 — Card & game engine
- **Branch:** `phase-2-card-game-engine`
- **Status:** Awaiting sign-off
- **Date:** 2026-12-13

## 1. What Was Built

- **Pure-Dart Card Models & Views (`packages/shared_models`):**
  - `Suit`, `Rank`, and `PlayingCard` (`lib/src/card.dart`) with unique `cardId` per physical deck copy and JSON serialization, independent of visual appearance.
  - `TurnDirection`, `BluffPlayerSummary`, `BluffChallengeSummary`, `BluffChallengeReveal`, `BluffPublicView`, and `BluffPlayerView` (`lib/src/bluff_views.dart`).
- **Multi-Deck, Seedable Shuffle & Deal (`packages/card_engine`):**
  - `Deck.create(deckCount: N)` (`lib/src/deck.dart`) supporting 1+ standard 52-card decks with distinct `cardId`s.
  - Deterministic Fisher-Yates `Deck.shuffled(Random random)`.
  - `dealEqualAll` (remainder excluded) and `dealFixedCount` (remaining cards excluded), with no hard-coded cap at 6 players.
- **Pure-Dart Bluff Engine (`packages/game_engine`):**
  - Pure transition function `BluffEngine.apply(BluffState state, BluffAction action) -> BluffStepResult(state, events)` (`lib/src/bluff_engine.dart`, `lib/src/bluff_models.dart`).
  - Supports opening play by any player, `declaredRank` + `requiredCardCount` enforcement, `clockwise` & `anticlockwise` turns, `PassAction` with `firstPasserId` tracking and reset on `PlayCardsAction`, **`N` consecutive passes** pile discard (`firstPasserId` initiates next round), `ChallengeAction` with challenger-only private reveal (`lastChallengeReveal`), and final-card `N - 1` challenge window before declaring a winner.
  - Exposes `state.publicView()` and `state.viewFor(playerId)` as the sole outward-facing projections.

## 2. Deviations from Plan

- None. All confirmed rules and defaults in `docs/phases/phase-2-plan.md` were implemented as specified.

## 3. Verification Results

All checks were run after the final edit:

| Check | Result | Notes |
|---|---|---|
| Flutter import/dependency scan (`shared_models`, `card_engine`, `game_engine`) | Passed | 0 matches |
| `dart format --output=none --set-exit-if-changed .` | Passed | 26 files checked, 0 changes |
| `dart analyze --fatal-infos` | Passed | No issues found |
| `flutter analyze --fatal-infos` (`apps/cardclub`) | Passed | No issues found |
| `flutter test` (`apps/cardclub`) | Passed | 1/1 |
| `dart test packages/shared_models` | Passed | 4/4 |
| `dart test packages/card_engine` | Passed | 9/9 |
| `dart test packages/game_engine` | Passed | 21/21 (includes Scenario A & B, challenge/win, multi-card pile challenge, invalid-action guards, privacy, determinism, and 7-player multi-deck simulation) |
| `dart test packages/networking` | Passed | 3/3 |

## 4. Known Issues / Notes

- No ADRs added; generic game-module interface remains intentionally unfrozen until Phase 8.

## 5. Sign-Off Checklist

- [ ] Review `shared_models`, `card_engine`, and `game_engine` implementation and test coverage.
- [ ] Reply with **"Phase 2 approved"** when ready to merge `phase-2-card-game-engine` into `main` and plan Phase 3.
