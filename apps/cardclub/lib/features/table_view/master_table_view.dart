import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Minimal, pure-black Master Table view consuming ONLY [BluffPublicView].
class MasterTableView extends StatelessWidget {
  /// Creates a Master Table view.
  const MasterTableView({
    super.key,
    required this.publicView,
    required this.gameLog,
    this.playerNames = const <String, String>{},
    this.compact = false,
  });

  /// Public table state (`publicView()`).
  final BluffPublicView publicView;

  /// Human-readable game log (newest first).
  final List<String> gameLog;

  /// Optional display-name lookup keyed by player ID.
  final Map<String, String> playerNames;

  /// Whether rendered inside Mode 1's compact ~35% top split.
  final bool compact;

  String _nameOf(String id) => playerNames[id] ?? id;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      padding: EdgeInsets.all(compact ? 10 : 16),
      child: compact ? _buildCompactLayout() : _buildFullLayout(),
    );
  }

  Widget _buildCompactLayout() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildSeatsWrap(),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              CardBackStackWidget(count: publicView.pileCount),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildPileMeta(),
                    const SizedBox(height: 6),
                    _buildTurnBanner(compact: true),
                  ],
                ),
              ),
            ],
          ),
          if (publicView.lastChallengeSummary != null) ...<Widget>[
            const SizedBox(height: 6),
            _buildChallengeBanner(publicView.lastChallengeSummary!),
          ],
          if (gameLog.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              gameLog.first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFullLayout() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSeatsWrap(),
        const SizedBox(height: 16),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                CardBackStackWidget(count: publicView.pileCount),
                const SizedBox(height: 10),
                _buildPileMeta(),
              ],
            ),
          ),
        ),
        if (publicView.lastChallengeSummary != null) ...<Widget>[
          _buildChallengeBanner(publicView.lastChallengeSummary!),
          const SizedBox(height: 10),
        ],
        _buildTurnBanner(compact: false),
        const SizedBox(height: 12),
        _buildGameLogPanel(),
      ],
    );
  }

  Widget _buildSeatsWrap() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: publicView.players
          .map((player) {
            final isTurn =
                publicView.winnerPlayerId == null &&
                publicView.currentTurnPlayerId == player.playerId;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: isTurn
                    ? const Color(0xFF0A2414)
                    : const Color(0xFF121212),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isTurn ? kCardClubGreen : const Color(0xFF333333),
                  width: isTurn ? 1.8 : 1.0,
                ),
              ),
              child: Text(
                '${_nameOf(player.playerId)} • ${player.cardCount}',
                style: TextStyle(
                  color: isTurn ? kCardClubGreen : Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            );
          })
          .toList(growable: false),
    );
  }

  Widget _buildPileMeta() {
    final declared = publicView.declaredRank;
    return Column(
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: <Widget>[
        Text(
          'Pile: ${publicView.pileCount}',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          declared == null
              ? 'Declared: -'
              : 'Declared: ${rankShortLabel(declared)}',
          style: TextStyle(
            color: declared != null ? kCardClubGreen : Colors.white54,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  Widget _buildTurnBanner({required bool compact}) {
    final String text;
    if (publicView.winnerPlayerId != null) {
      text = '${_nameOf(publicView.winnerPlayerId!)} Wins!';
    } else if (publicView.isOpeningPlay) {
      text = 'Opening Play — Any Player';
    } else {
      text = "${_nameOf(publicView.currentTurnPlayerId!)}'s Turn";
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 7 : 11),
      decoration: BoxDecoration(
        color: const Color(0xFF0A2414),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kCardClubGreen),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          color: kCardClubGreen,
          fontWeight: FontWeight.w700,
          fontSize: compact ? 13 : 15,
        ),
      ),
    );
  }

  Widget _buildChallengeBanner(BluffChallengeSummary summary) {
    final challenger = _nameOf(summary.challengerId);
    final challenged = _nameOf(summary.challengedPlayerId);
    final text = summary.wasBluff
        ? '$challenger caught $challenged bluffing (${summary.pileSizeCollected} cards)'
        : '$challenger challenged $challenged — Truthful (${summary.pileSizeCollected} cards)';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }

  Widget _buildGameLogPanel() {
    final visible = gameLog.take(4).toList(growable: false);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF101010),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF262626)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Game Log',
            style: TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          if (visible.isEmpty)
            const Text(
              'No events yet.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            )
          else
            ...visible.asMap().entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '• ${entry.value}',
                  style: TextStyle(
                    color: entry.key == 0 ? kCardClubGreen : Colors.white60,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
