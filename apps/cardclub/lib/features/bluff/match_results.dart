import 'package:cardclub/features/bluff/collection_motion.dart';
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
    required this.child,
  });
  final BluffPublicView view;
  final Map<String, String> names;
  final int? durationMs;
  final VoidCallback? rematch;
  final VoidCallback leave;
  final bool network;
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
                    Text(
                      '${stats.played[id] ?? 0} played  ·  ${stats.catches[id] ?? 0}/${stats.challenges[id] ?? 0} calls won',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            if (network && rematch == null)
              const Text(
                'The host can start a rematch.',
                style: TextStyle(color: Colors.white70),
              ),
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
                  child: Text(
                    network ? 'Leave game' : 'Exit match',
                    style: const TextStyle(color: Colors.white),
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
