import 'dart:async';
import 'dart:math' as math;

import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart' show tableGold;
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
    this.showLatestClaim = false,
    this.playerNames = const <String, String>{},
    this.sessionId = 'local',
    this.matchNumber = 1,
    this.handSettleMs = 180,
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
  final String sessionId;
  final int matchNumber;
  final int handSettleMs;

  /// Whether to show the latest-claim line near Challenge (hidden when the
  /// central Master Table declaration is already visible).
  final bool showLatestClaim;

  /// Optional display-name lookup keyed by player ID.
  final Map<String, String> playerNames;

  @override
  State<HandView> createState() => _HandViewState();
}

class _HandViewState extends State<HandView> {
  static const Duration _pendingSpinnerDelay = Duration(milliseconds: 180);

  final Set<String> _selectedCardIds = <String>{};
  final List<Rank> _selectedRankOrder = <Rank>[];
  bool _grouped = true;
  int _sortRequest = 0;
  int _deal = 0;
  Rank? _manualEmptyPileRank;
  bool _revealDismissed = false;
  Timer? _pendingTimer;
  BluffAction? _observedPending;
  bool _showPendingSpinner = false;
  int _pendingToken = 0;
  bool get _blocked => !widget.connected || widget.pendingMove?.value != null;

  @override
  void initState() {
    super.initState();
    widget.pendingMove?.addListener(_syncPendingFeedback);
    _syncPendingFeedback(notify: false);
  }

  @override
  void dispose() {
    widget.pendingMove?.removeListener(_syncPendingFeedback);
    _pendingTimer?.cancel();
    _pendingTimer = null;
    _pendingToken++;
    super.dispose();
  }

  void _clearPendingFeedback({bool notify = true}) {
    _pendingTimer?.cancel();
    _pendingTimer = null;
    _pendingToken++;
    _observedPending = null;
    if (_showPendingSpinner) {
      if (notify && mounted) {
        setState(() => _showPendingSpinner = false);
      } else {
        _showPendingSpinner = false;
      }
    }
  }

  void _syncPendingFeedback({bool notify = true}) {
    final pending = widget.connected ? widget.pendingMove?.value : null;
    if (pending == null) {
      _clearPendingFeedback(notify: notify);
      return;
    }
    if (identical(pending, _observedPending)) return;
    _pendingTimer?.cancel();
    _pendingToken++;
    final token = _pendingToken;
    _observedPending = pending;
    if (_showPendingSpinner) {
      if (notify && mounted) {
        setState(() => _showPendingSpinner = false);
      } else {
        _showPendingSpinner = false;
      }
    }
    _pendingTimer = Timer(_pendingSpinnerDelay, () {
      if (!mounted ||
          token != _pendingToken ||
          !widget.connected ||
          !identical(widget.pendingMove?.value, pending)) {
        return;
      }
      setState(() => _showPendingSpinner = true);
    });
  }

  void _pruneRankOrder(List<PlayingCard> hand) {
    if (_selectedCardIds.isEmpty) {
      _selectedRankOrder.clear();
      return;
    }
    final activeRanks = <Rank>{};
    for (final card in hand) {
      if (_selectedCardIds.contains(card.cardId)) {
        activeRanks.add(card.rank);
      }
    }
    _selectedRankOrder.removeWhere((r) => !activeRanks.contains(r));
  }

  @override
  void didUpdateWidget(covariant HandView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pendingMove != widget.pendingMove) {
      oldWidget.pendingMove?.removeListener(_syncPendingFeedback);
      widget.pendingMove?.addListener(_syncPendingFeedback);
      _clearPendingFeedback(notify: false);
      _syncPendingFeedback(notify: false);
    }
    if ((!oldWidget.playerView.publicView.isOpeningPlay &&
            widget.playerView.publicView.isOpeningPlay) ||
        (oldWidget.playerView.publicView.winnerPlayerId != null &&
            widget.playerView.publicView.winnerPlayerId == null)) {
      _deal++;
      _selectedCardIds.clear();
      _selectedRankOrder.clear();
      _manualEmptyPileRank = null;
      _clearPendingFeedback(notify: false);
    }
    final hadSelection = _selectedCardIds.isNotEmpty;
    final validIds = widget.playerView.hand.map((c) => c.cardId).toSet();
    _selectedCardIds.removeWhere((id) => !validIds.contains(id));
    _pruneRankOrder(widget.playerView.hand);
    if (hadSelection && _selectedCardIds.isEmpty) {
      _manualEmptyPileRank = null;
    }

    if (oldWidget.playerView.playerId != widget.playerView.playerId ||
        widget.playerView.publicView.pileCount > 0) {
      _manualEmptyPileRank = null;
    }
    if (oldWidget.playerView.playerId != widget.playerView.playerId) {
      _selectedCardIds.clear();
      _selectedRankOrder.clear();
      _revealDismissed = false;
      _clearPendingFeedback(notify: false);
    }
    if (!widget.connected && oldWidget.connected) {
      _clearPendingFeedback(notify: false);
    } else if (widget.connected && !oldWidget.connected) {
      _syncPendingFeedback(notify: false);
    }
    final hadReveal = oldWidget.playerView.lastChallengeReveal != null;
    final hasReveal = widget.playerView.lastChallengeReveal != null;
    final newChallengeResolved =
        oldWidget.playerView.publicView.pileCount > 0 &&
        widget.playerView.publicView.pileCount == 0 &&
        hasReveal;
    final differentReveal =
        hadReveal &&
        hasReveal &&
        _revealSignature(oldWidget.playerView.lastChallengeReveal!) !=
            _revealSignature(widget.playerView.lastChallengeReveal!);
    if (!hasReveal ||
        (!hadReveal && hasReveal) ||
        newChallengeResolved ||
        differentReveal) {
      _revealDismissed = false;
    }
  }

  static String _revealSignature(BluffChallengeReveal r) =>
      '${r.challengerId}:${r.challengedPlayerId}:${r.declaredRank.name}:${r.wasBluff}:${r.pileSizeCollected}:${r.revealedCards.map((c) => c.cardId).join(",")}';

  @override
  Widget build(BuildContext context) {
    final pv = widget.playerView;
    final pub = pv.publicView;
    final isMyTurn =
        pub.winnerPlayerId == null &&
        (pub.isOpeningPlay || pub.currentTurnPlayerId == pv.playerId);
    final isActivePile = pub.pileCount > 0;
    final autoRank =
        (!isActivePile &&
            _manualEmptyPileRank == null &&
            _selectedRankOrder.isNotEmpty)
        ? _selectedRankOrder.first
        : null;
    final effectiveRank = isActivePile
        ? pub.declaredRank
        : (_manualEmptyPileRank ?? autoRank);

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
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 2),
                      child: Text(
                        'Your cards: ${pv.hand.length}',
                        style: const TextStyle(
                          color: Color(0xFFA1A1AA),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (pv.lastChallengeReveal != null &&
                        pub.lastChallengeSummary != null &&
                        !isActivePile &&
                        !_revealDismissed) ...<Widget>[
                      const SizedBox(height: 8),
                      _buildPrivateChallengeReveal(pv.lastChallengeReveal!),
                    ],
                    _buildHandCards(pv.hand),
                    if (!isActivePile) ...[
                      _buildDeclarationPicker(effectiveRank),
                      const SizedBox(height: 4),
                    ],
                  ],
                ),
              ),
            ),
            _buildMoveHint(pv, effectiveRank),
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
      label = 'Anyone can start';
      highlight = true;
    } else if (isMyTurn) {
      label = pub.pendingWinnerPlayerId != null
          ? 'Challenge ${nameOf(pub.pendingWinnerPlayerId!)} or pass'
          : 'Your turn';
      highlight = true;
    } else {
      label = "${nameOf(pub.currentTurnPlayerId!)}'s turn";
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
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  reveal.wasBluff
                      ? 'Private Reveal — $challengedName was BLUFFING!'
                      : 'Private Reveal — $challengedName was TRUTHFUL',
                  style: const TextStyle(
                    color: kCardClubGreen,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              Tooltip(
                message: 'Dismiss',
                child: InkWell(
                  key: const ValueKey('dismissPrivateReveal'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _revealDismissed = true),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.close,
                      size: 16,
                      color: Colors.white60,
                      semanticLabel: 'Dismiss reveal',
                    ),
                  ),
                ),
              ),
            ],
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
      sessionId: widget.sessionId,
      matchNumber: widget.matchNumber,
      handSettleMs: widget.handSettleMs,
      grouped: _grouped,
      sortRequest: _sortRequest,
      hand: hand,
      selectedCardIds: _selectedCardIds,
      onSelectionChanged: (nextSelected) {
        if (_blocked) return;
        setState(() {
          final wasNonEmpty = _selectedCardIds.isNotEmpty;
          final addedIds = nextSelected.difference(_selectedCardIds);
          _selectedCardIds
            ..clear()
            ..addAll(nextSelected);
          _pruneRankOrder(hand);
          if (addedIds.isNotEmpty) {
            for (final card in hand) {
              if (addedIds.contains(card.cardId) &&
                  !_selectedRankOrder.contains(card.rank)) {
                _selectedRankOrder.add(card.rank);
              }
            }
          }
          if (wasNonEmpty && _selectedCardIds.isEmpty) {
            _manualEmptyPileRank = null;
          }
        });
      },
    );
  }

  Widget _buildDeclarationPicker(Rank? effectiveRank) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Declare rank',
          style: TextStyle(color: Colors.white70, fontSize: 12),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 4.0;
            final columns = box.maxWidth >= 620 ? 13 : 7;
            final width = math.min(
              58.0,
              ((box.maxWidth - gap * (columns - 1)) / columns).floorToDouble(),
            );
            return Wrap(
              key: const ValueKey('declarationRanks'),
              alignment: WrapAlignment.center,
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final rank in Rank.values)
                  _rankChoice(rank, effectiveRank, width),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _rankChoice(Rank rank, Rank? effectiveRank, double width) {
    final selected = rank == effectiveRank;
    final ink = selected ? Colors.black : Colors.white70;
    return Semantics(
      key: ValueKey('declare_${rank.name}'),
      button: true,
      selected: selected,
      label: rank.name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!_blocked) setState(() => _manualEmptyPileRank = rank);
        },
        child: Container(
          width: width,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: selected ? kCardClubGreen : const Color(0xff151515),
          ),
          alignment: Alignment.center,
          child: ExcludeSemantics(
            child: Text(
              rankShortLabel(rank),
              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoveHint(BluffPlayerView pv, Rank? rank) {
    final table = pv.publicView;
    final count = _selectedCardIds.length;
    final locked = table.pileCount > 0;
    final last = table.lastPlayedByPlayerId;
    final claim = locked && last != null && rank != null
        ? '${last == pv.playerId ? "You" : widget.playerNames[last] ?? last} claimed ${rankClaim(rank, table.lastPlayCount)}'
        : null;
    final hint = count == 0
        ? (rank == null
              ? 'Select cards and declare any rank'
              : 'Select cards to play as ${rankShortLabel(rank)}')
        : (rank == null
              ? 'Choose a rank'
              : 'Playing as ${rankClaim(rank, count)}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.showLatestClaim && claim != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 14,
                  color: kCardClubGreen,
                  semanticLabel: 'Rank locked',
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    claim,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          if (table.winnerPlayerId == null &&
              table.pendingWinnerPlayerId == null &&
              (!locked || count > 0))
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              children: [
                if (count > 0 && rank == null)
                  Text(
                    'Selected: $count',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: count > 0 && rank != null
                        ? kCardClubGreen
                        : Colors.white70,
                    fontSize: 13,
                  ),
                ),
              ],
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
    final isPendingPass = pending is PassAction;
    final isPendingPlay = pending is PlayCardsAction;
    final isPendingChallenge = pending is ChallengeAction;
    final showPassSpinner = isPendingPass && _showPendingSpinner;
    final showPlaySpinner = isPendingPlay && _showPendingSpinner;
    final showChallengeSpinner = isPendingChallenge && _showPendingSpinner;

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
              disabledForegroundColor: isPendingPass
                  ? Colors.white70
                  : Colors.white24,
              side: BorderSide(
                color: canPass
                    ? Colors.white38
                    : (isPendingPass
                          ? Colors.white60
                          : const Color(0xFF222222)),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: _pendingButtonChild(const Text('Pass'), showPassSpinner),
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
                      _selectedRankOrder.clear();
                      _manualEmptyPileRank = null;
                    }
                    widget.onPlay(ids, effectiveRank);
                  }
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: kCardClubGreen,
              foregroundColor: Colors.black,
              disabledBackgroundColor: isPendingPlay
                  ? kCardClubGreen.withValues(alpha: 0.72)
                  : const Color(0xFF18241C),
              disabledForegroundColor: isPendingPlay
                  ? Colors.black87
                  : Colors.white24,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: _pendingButtonChild(
              Text(
                _selectedCardIds.isEmpty
                    ? 'Play'
                    : 'Play ${_selectedCardIds.length}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              showPlaySpinner,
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
              foregroundColor: tableGold,
              disabledForegroundColor: isPendingChallenge
                  ? tableGold.withValues(alpha: 0.8)
                  : Colors.white24,
              side: BorderSide(
                color: canChallenge
                    ? tableGold
                    : (isPendingChallenge
                          ? tableGold.withValues(alpha: 0.8)
                          : const Color(0xFF222222)),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: _pendingButtonChild(
              const Text('Challenge'),
              showChallengeSpinner,
            ),
          ),
        ),
      ],
    );
  }

  Widget _pendingButtonChild(Widget label, bool showSpinner) {
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        ExcludeSemantics(
          excluding: showSpinner,
          child: Opacity(opacity: showSpinner ? 0 : 1, child: label),
        ),
        if (showSpinner) _sending,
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
