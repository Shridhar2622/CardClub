import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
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

  /// Optional display-name lookup keyed by player ID.
  final Map<String, String> playerNames;

  @override
  State<HandView> createState() => _HandViewState();
}

class _HandViewState extends State<HandView> {
  final Set<String> _selectedCardIds = <String>{};
  Rank? _selectedEmptyPileRank;

  @override
  void didUpdateWidget(covariant HandView oldWidget) {
    super.didUpdateWidget(oldWidget);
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

    final distinctHandRanks = <Rank>[];
    for (final card in pv.hand) {
      if (!distinctHandRanks.contains(card.rank)) {
        distinctHandRanks.add(card.rank);
      }
    }

    final requiredCount = pub.requiredCardCount;
    final canPlay =
        isMyTurn &&
        pub.pendingWinnerPlayerId == null &&
        _selectedCardIds.isNotEmpty &&
        effectiveRank != null &&
        (requiredCount == null || _selectedCardIds.length == requiredCount);

    final canPass = isMyTurn && isActivePile;
    final canChallenge =
        isMyTurn &&
        isActivePile &&
        pub.lastPlayedByPlayerId != null &&
        pub.lastPlayedByPlayerId != pv.playerId;

    return Container(
      color: Colors.black,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildTurnPill(pv, pub, isMyTurn),
            if (pv.lastChallengeReveal != null) ...<Widget>[
              const SizedBox(height: 8),
              _buildPrivateChallengeReveal(pv.lastChallengeReveal!),
            ],
            const SizedBox(height: 10),
            _buildHandCards(pv.hand),
            const SizedBox(height: 12),
            _buildDeclarationPicker(
              distinctHandRanks: distinctHandRanks,
              isActivePile: isActivePile,
              activeDeclaredRank: pub.declaredRank,
            ),
            const SizedBox(height: 10),
            _buildSelectionStatusBar(
              selectedCount: _selectedCardIds.length,
              requiredCount: requiredCount,
              effectiveRank: effectiveRank,
            ),
            const SizedBox(height: 10),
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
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
            children: reveal.revealedCards
                .map((c) => PlayingCardWidget(card: c, compact: true))
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildHandCards(List<PlayingCard> hand) {
    if (hand.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            'No cards in hand',
            style: TextStyle(color: Colors.white54),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = (constraints.maxWidth / 5.4).clamp(58.0, 82.0);
        final cardHeight = cardWidth / CardSpriteAtlas.cardAspectRatio;
        final listHeight = cardHeight + 16;
        return SizedBox(
          height: listHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            itemCount: hand.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final card = hand[index];
              return PlayingCardWidget(
                card: card,
                width: cardWidth,
                isSelected: _selectedCardIds.contains(card.cardId),
                onTap: () {
                  setState(() {
                    if (_selectedCardIds.contains(card.cardId)) {
                      _selectedCardIds.remove(card.cardId);
                    } else {
                      _selectedCardIds.add(card.cardId);
                    }
                  });
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildDeclarationPicker({
    required List<Rank> distinctHandRanks,
    required bool isActivePile,
    required Rank? activeDeclaredRank,
  }) {
    final ranksToShow = List<Rank>.of(distinctHandRanks);
    if (isActivePile &&
        activeDeclaredRank != null &&
        !ranksToShow.contains(activeDeclaredRank)) {
      ranksToShow.insert(0, activeDeclaredRank);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          isActivePile ? 'Declare Rank (Locked to Pile)' : 'Declare Rank',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ranksToShow
              .map((rank) {
                final isSelected = isActivePile
                    ? rank == activeDeclaredRank
                    : rank == _selectedEmptyPileRank;
                final canTap = !isActivePile;

                return GestureDetector(
                  onTap: canTap
                      ? () {
                          setState(() {
                            _selectedEmptyPileRank = rank;
                          });
                        }
                      : null,
                  child: Container(
                    width: 44,
                    height: 40,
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
                        color: isSelected
                            ? kCardClubGreen
                            : (canTap ? Colors.white : Colors.white38),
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
    required int selectedCount,
    required int? requiredCount,
    required Rank? effectiveRank,
  }) {
    final countText = requiredCount == null
        ? 'Selected: $selectedCount'
        : 'Selected: $selectedCount / $requiredCount';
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
    required bool canPass,
    required bool canPlay,
    required bool canChallenge,
    required Rank? effectiveRank,
  }) {
    return Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton(
            onPressed: canPass ? widget.onPass : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white24,
              side: BorderSide(
                color: canPass ? Colors.white38 : const Color(0xFF222222),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: const Text('Pass'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton(
            onPressed: canPlay
                ? () {
                    final ids = _selectedCardIds.toList(growable: false);
                    _selectedCardIds.clear();
                    _selectedEmptyPileRank = null;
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
            child: const Text(
              'Play',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: canChallenge ? widget.onChallenge : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white24,
              side: BorderSide(
                color: canChallenge ? Colors.white38 : const Color(0xFF222222),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: const Text('Challenge'),
          ),
        ),
      ],
    );
  }
}
