import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Celebrates only confirmed wins, after the final public animation.
class MatchResults extends StatelessWidget {
  const MatchResults({
    super.key,
    required this.view,
    required this.names,
    required this.durationMs,
    required this.rematch,
    required this.leave,
    required this.network,
    this.isHost = false,
    this.hostName,
    this.eligiblePlayerCount = 2,
    this.onChangeSettings,
    this.onChooseAnotherGame,
    this.onEndRoom,
    required this.child,
  });
  final BluffPublicView view;
  final Map<String, String> names;
  final int? durationMs;
  final VoidCallback? rematch;
  final VoidCallback leave;
  final bool network;
  final bool isHost;
  final String? hostName;
  final int eligiblePlayerCount;
  final VoidCallback? onChangeSettings;
  final VoidCallback? onChooseAnotherGame;
  final VoidCallback? onEndRoom;
  final Widget child;

  String _name(String id) => names[id] ?? id;
  String _time(int ms) {
    final d = Duration(milliseconds: ms);
    return '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _award(String title, Map<String, int> scores) {
    final best = scores.values.fold<int>(0, (a, b) => a > b ? a : b);
    if (best == 0) return const SizedBox.shrink();
    final leaders = view.playerIds
        .where((id) => scores[id] == best)
        .map(_name)
        .join(', ');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        '$title  ·  $leaders ($best)',
        textAlign: TextAlign.center,
        style: const TextStyle(color: tableGold, fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final winner = view.winnerPlayerId;
    final result = view.lastChallengeSummary;
    final wait = result == null
        ? 650
        : CollectionMotion.totalTime(result.pileSizeCollected).inMilliseconds;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (winner != null)
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: reduced
                ? Duration.zero
                : Duration(milliseconds: wait + 380),
            builder: (context, t, panel) {
              final progress = ((t * (wait + 380) - wait) / 380).clamp(
                0.0,
                1.0,
              );
              if (progress == 0) return const SizedBox.shrink();
              return BlockSemantics(
                child: Opacity(
                  opacity: progress,
                  child: ColoredBox(
                    color: const Color(0xff06271f),
                    child: Center(
                      child: Transform.scale(
                        scale:
                            .87 + .13 * Curves.easeOutBack.transform(progress),
                        child: panel,
                      ),
                    ),
                  ),
                ),
              );
            },
            child: _panel(winner),
          ),
      ],
    );
  }

  Widget _panel(String winner) {
    final stats = view.stats;
    final attempts = stats.challenges.values.fold<int>(0, (a, b) => a + b);
    final caught = stats.catches.values.fold<int>(0, (a, b) => a + b);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.emoji_events_rounded, size: 62, color: tableGold),
            Text(
              '${_name(winner)} wins!',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 28,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (durationMs != null) _metric('Duration', _time(durationMs!)),
                _metric('Turns', '${stats.turns}'),
                _metric('Largest pile', '${stats.largestPile}'),
                _metric('Challenges', '$attempts'),
                _metric('Bluffs caught', '$caught'),
              ],
            ),
            _award('Most cards played', stats.played),
            _award('Most bluffs caught', stats.catches),
            const SizedBox(height: 18),
            for (final id in view.playerIds)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _name(id),
                        style: TextStyle(
                          color: id == winner ? tableGold : Colors.white,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        '${stats.played[id] ?? 0} played  ·  ${stats.catches[id] ?? 0}/${stats.challenges[id] ?? 0} calls won',
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            if (network && isHost) ...<Widget>[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: eligiblePlayerCount >= 2 ? rematch : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kCardClubGreen,
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: const Color(0xFF1A2A1E),
                    disabledForegroundColor: Colors.white38,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Play Again',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ),
              if (eligiblePlayerCount < 2)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Waiting for at least 2 players.',
                    style: TextStyle(color: Colors.amberAccent, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onChangeSettings,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF292929)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Change Settings'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onChooseAnotherGame,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF292929)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Choose Another Game'),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: onEndRoom ?? leave,
                child: const Text(
                  'End Room',
                  style: TextStyle(color: Color(0xFFF87171)),
                ),
              ),
            ] else if (network) ...<Widget>[
              Text(
                'Waiting for ${hostName?.trim().isNotEmpty == true ? hostName!.trim() : 'host'}…',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: leave,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: const BorderSide(color: Color(0xFF292929)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Leave Room'),
              ),
            ] else
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                children: [
                  if (rematch != null)
                    ElevatedButton(
                      onPressed: rematch,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tableGold,
                        foregroundColor: Colors.black,
                      ),
                      child: const Text('Rematch'),
                    ),
                  TextButton(
                    onPressed: leave,
                    child: const Text(
                      'Exit match',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) => Container(
    width: 112,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xff124537),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 21,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    ),
  );
}
