import 'dart:math' as math;

import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Private player hand, declaration picker, and Play/Pass/Challenge controls.
///
/// Consumes ONLY [BluffPlayerView] (`viewFor(playerId)`).
class HandView extends StatefulWidget {
  /// Creates a player hand view.
  const HandView({
    super.key,
    required this.playerView,
    required this.onPlay,
    required this.onPass,
    required this.onChallenge,
    this.pendingMove,
    this.connected = true,
    this.playerNames = const <String, String>{},
  });

  /// Private projection for the current viewer.
  final BluffPlayerView playerView;

  /// Called when the player taps Play.
  final void Function(List<String> cardIds, Rank? declaredRank) onPlay;

  /// Called when the player taps Pass.
  final VoidCallback onPass;

  /// Called when the player taps Challenge.
  final VoidCallback onChallenge;

  final ValueListenable<BluffAction?>? pendingMove;
  final bool connected;

  /// Optional display-name lookup keyed by player ID.
  final Map<String, String> playerNames;

  @override
  State<HandView> createState() => _HandViewState();
}

class _HandViewState extends State<HandView> {
  final Set<String> _selectedCardIds = <String>{};
  bool _grouped = true;
  int _sortRequest = 0;
  int _deal = 0;
  Rank? _selectedEmptyPileRank;
  bool get _blocked => !widget.connected || widget.pendingMove?.value != null;

  @override
  void didUpdateWidget(covariant HandView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.playerView.publicView.isOpeningPlay &&
        widget.playerView.publicView.isOpeningPlay) {
      _deal++;
      _selectedCardIds.clear();
      _selectedEmptyPileRank = null;
    }
    final validIds = widget.playerView.hand.map((c) => c.cardId).toSet();
    _selectedCardIds.removeWhere((id) => !validIds.contains(id));

    if (oldWidget.playerView.playerId != widget.playerView.playerId ||
        widget.playerView.publicView.pileCount > 0) {
      _selectedEmptyPileRank = null;
    }
    if (oldWidget.playerView.playerId != widget.playerView.playerId) {
      _selectedCardIds.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pv = widget.playerView;
    final pub = pv.publicView;
    final isMyTurn =
        pub.winnerPlayerId == null &&
        (pub.isOpeningPlay || pub.currentTurnPlayerId == pv.playerId);
    final isActivePile = pub.pileCount > 0;
    final effectiveRank = isActivePile
        ? pub.declaredRank
        : _selectedEmptyPileRank;

    final canPlay =
        isMyTurn &&
        pub.pendingWinnerPlayerId == null &&
        _selectedCardIds.isNotEmpty &&
        effectiveRank != null;

    final canPass = isMyTurn && isActivePile;
    final canChallenge =
        isMyTurn &&
        isActivePile &&
        pub.lastPlayedByPlayerId != null &&
        pub.lastPlayedByPlayerId != pv.playerId;

    return Container(
      color: Colors.black,
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: [
                        Expanded(child: _buildTurnPill(pv, pub, isMyTurn)),
                        IconButton(
                          tooltip: 'Sort by rank and suit',
                          onPressed: () => setState(() => _sortRequest++),
                          icon: const Icon(Icons.sort, color: kCardClubGreen),
                        ),
                        IconButton(
                          tooltip: _grouped
                              ? 'Show individual cards'
                              : 'Group by rank',
                          onPressed: () => setState(() => _grouped = !_grouped),
                          icon: Icon(
                            _grouped
                                ? Icons.view_column_outlined
                                : Icons.layers_outlined,
                            color: kCardClubGreen,
                          ),
                        ),
                      ],
                    ),
                    if (pv.lastChallengeReveal != null &&
                        pub.lastChallengeSummary != null &&
                        !isActivePile) ...<Widget>[
                      const SizedBox(height: 8),
                      _buildPrivateChallengeReveal(pv.lastChallengeReveal!),
                    ],
                    const SizedBox(height: 2),
                    _buildHandCards(pv.hand),
                    if (!isActivePile) ...[
                      _buildDeclarationPicker(pv.hand),
                      const SizedBox(height: 10),
                    ],
                    _buildSelectionStatusBar(
                      locked: isActivePile,
                      selectedCount: _selectedCardIds.length,
                      effectiveRank: effectiveRank,
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
            if (widget.pendingMove case final moves?)
              ValueListenableBuilder<BluffAction?>(
                valueListenable: moves,
                builder: (_, pending, _) => _buildActionButtons(
                  canPass: canPass && !_blocked,
                  canPlay: canPlay && !_blocked,
                  canChallenge: canChallenge && !_blocked,
                  effectiveRank: effectiveRank,
                  pending: pending,
                ),
              )
            else
              _buildActionButtons(
                canPass: canPass,
                canPlay: canPlay,
                canChallenge: canChallenge,
                effectiveRank: effectiveRank,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTurnPill(
    BluffPlayerView pv,
    BluffPublicView pub,
    bool isMyTurn,
  ) {
    String nameOf(String id) => widget.playerNames[id] ?? id;
    final String label;
    final bool highlight;
    if (pub.winnerPlayerId != null) {
      label = pub.winnerPlayerId == pv.playerId
          ? 'You Won!'
          : '${nameOf(pub.winnerPlayerId!)} Won';
      highlight = pub.winnerPlayerId == pv.playerId;
    } else if (pub.isOpeningPlay) {
      label = 'Your Turn (Any player may start)';
      highlight = true;
    } else if (isMyTurn) {
      label = pub.pendingWinnerPlayerId != null
          ? 'Your Turn — Challenge ${nameOf(pub.pendingWinnerPlayerId!)} or Pass'
          : 'Your Turn';
      highlight = true;
    } else {
      label = "Waiting for ${nameOf(pub.currentTurnPlayerId!)}'s Turn";
      highlight = false;
    }

    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: highlight ? const Color(0xFF0A2414) : const Color(0xFF121212),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: highlight ? kCardClubGreen : const Color(0xFF333333),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: highlight ? kCardClubGreen : Colors.white70,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _buildPrivateChallengeReveal(BluffChallengeReveal reveal) {
    final challengedName =
        widget.playerNames[reveal.challengedPlayerId] ??
        reveal.challengedPlayerId;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kCardClubGreen.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            reveal.wasBluff
                ? 'Private Reveal — $challengedName was BLUFFING!'
                : 'Private Reveal — $challengedName was TRUTHFUL',
            style: const TextStyle(
              color: kCardClubGreen,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final card in reveal.revealedCards)
                TweenAnimationBuilder<double>(
                  key: ValueKey('reveal_${card.cardId}'),
                  tween: Tween(begin: 0, end: 1),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 440),
                  builder: (_, t, _) => Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, .002)
                      ..rotateY(math.pi * (t < .5 ? t : t - 1)),
                    child: t < .5
                        ? const SizedBox(
                            width: 48,
                            height: 68,
                            child: FittedBox(
                              child: CardBackStackWidget(count: 1),
                            ),
                          )
                        : PlayingCardWidget(card: card, compact: true),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHandCards(List<PlayingCard> hand) {
    return CurvedHandSurface(
      key: ValueKey((widget.playerView.playerId, _deal)),
      playerView: widget.playerView,
      grouped: _grouped,
      sortRequest: _sortRequest,
      hand: hand,
      selectedCardIds: _selectedCardIds,
      onSelectionChanged: (nextSelected) {
        if (_blocked) return;
        setState(() {
          _selectedCardIds
            ..clear()
            ..addAll(nextSelected);
        });
      },
    );
  }

  Widget _buildDeclarationPicker(List<PlayingCard> hand) {
    final held = hand.map((card) => card.rank).toSet();
    final ranksToShow = Rank.values.where(held.contains);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'Declare Rank',
          style: TextStyle(color: Colors.white70, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Wrap(
          key: const ValueKey('declarationRanks'),
          spacing: 4,
          runSpacing: 4,
          children: ranksToShow
              .map((rank) {
                final isSelected = rank == _selectedEmptyPileRank;

                return GestureDetector(
                  onTap: () {
                    if (!_blocked) {
                      setState(() => _selectedEmptyPileRank = rank);
                    }
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF0A2414)
                          : const Color(0xFF121212),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? kCardClubGreen
                            : const Color(0xFF333333),
                        width: isSelected ? 1.8 : 1.0,
                      ),
                    ),
                    child: Text(
                      rankShortLabel(rank),
                      style: TextStyle(
                        color: isSelected ? kCardClubGreen : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              })
              .toList(growable: false),
        ),
      ],
    );
  }

  Widget _buildSelectionStatusBar({
    required bool locked,
    required int selectedCount,
    required Rank? effectiveRank,
  }) {
    final countText = 'Selected: $selectedCount';
    final rankText = effectiveRank == null
        ? 'Declaring: -'
        : 'Declaring: ${rankShortLabel(effectiveRank)}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF262626)),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: <Widget>[
          Text(countText, style: const TextStyle(color: Colors.white70)),
          const Text('|', style: TextStyle(color: Colors.white24)),
          if (locked)
            const Icon(
              Icons.lock_outline,
              size: 16,
              color: kCardClubGreen,
              semanticLabel: 'Rank locked',
            ),
          Text(
            rankText,
            style: TextStyle(
              color: effectiveRank != null ? kCardClubGreen : Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons({
    BluffAction? pending,
    required bool canPass,
    required bool canPlay,
    required bool canChallenge,
    required Rank? effectiveRank,
  }) {
    return Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton(
            onPressed: canPass
                ? () {
                    if (!_blocked) widget.onPass();
                  }
                : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white24,
              side: BorderSide(
                color: canPass ? Colors.white38 : const Color(0xFF222222),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: pending is PassAction ? _sending : const Text('Pass'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton(
            onPressed: canPlay
                ? () {
                    if (_blocked) return;
                    final ids = _selectedCardIds.toList(growable: false);
                    // Multiplayer removes accepted cards in didUpdateWidget.
                    if (widget.pendingMove == null) {
                      _selectedCardIds.clear();
                      _selectedEmptyPileRank = null;
                    }
                    widget.onPlay(ids, effectiveRank);
                  }
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: kCardClubGreen,
              foregroundColor: Colors.black,
              disabledBackgroundColor: const Color(0xFF18241C),
              disabledForegroundColor: Colors.white24,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: pending is PlayCardsAction
                ? _sending
                : Text(
                    _selectedCardIds.isEmpty
                        ? 'Play'
                        : 'Play ${_selectedCardIds.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: canChallenge
                ? () {
                    if (!_blocked) widget.onChallenge();
                  }
                : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white24,
              side: BorderSide(
                color: canChallenge ? Colors.white38 : const Color(0xFF222222),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: pending is ChallengeAction
                ? _sending
                : const Text('Challenge'),
          ),
        ),
      ],
    );
  }

  static const _sending = SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(
      semanticsLabel: 'Waiting for host',
      color: kCardClubGreen,
      strokeWidth: 2,
    ),
  );
}
