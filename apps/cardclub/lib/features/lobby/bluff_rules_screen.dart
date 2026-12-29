import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:material_ui/material_ui.dart';

/// Concise, beginner-friendly How to Play guide matching [BluffEngine].
class BluffRulesScreen extends StatelessWidget {
  /// Creates the Bluff rules guide.
  const BluffRulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('How to Play Bluff'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: const <Widget>[
                _RuleSection(
                  title: 'Objective',
                  body: 'Be the first player to empty your hand and survive any final-card challenge.',
                ),
                _RuleSection(
                  title: 'Dealing & Starting',
                  body: 'The host picks 1 or more decks, Deals All cards evenly or a Fixed Count per player, and sets Clockwise or Anticlockwise turns. Any player may make the opening play.',
                ),
                _RuleSection(
                  title: 'Declaring a Rank',
                  body: 'When the center pile is empty, play 1 or more cards face down and declare any rank. Every later play on that pile must declare the exact same rank.',
                  example:
                      'Example: Alex opens with 2 cards and declares "Kings".',
                ),
                _RuleSection(
                  title: 'Truth or Bluff & Flexible Quantities',
                  body: 'You may play matching cards truthfully or bluff with other cards. On an active pile, you can play any number of cards (1 or more) while keeping the declared rank.',
                  example: 'Example: On a "Kings" pile, Sam plays 1 card (even a 7) and declares "1 × K".',
                ),
                _RuleSection(
                  title: 'Passing & Clearing the Pile',
                  body: 'On your turn, you may Pass instead of playing or challenging (you cannot pass on an empty pile). If every player passes in a row after the last play, the pile is discarded and the first player who passed starts the next round.',
                ),
                _RuleSection(
                  title: 'Challenging & Penalties',
                  body: 'On your turn, you may Challenge the most recent play (never your own). Only you privately see those revealed cards.',
                  example: '• Bluff caught: the challenged player takes the whole pile, and you play next.\n• Truthful play: you take the whole pile, and the challenged player plays next.',
                ),
                _RuleSection(
                  title: 'Winning & Final-Card Challenge',
                  body: 'When you play your last card(s), the other players each get one turn to Challenge or Pass (no plays allowed). If all pass—or a challenge finds you were truthful—you win. If caught bluffing, you take the pile and play continues.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RuleSection extends StatelessWidget {
  const _RuleSection({required this.title, required this.body, this.example});

  final String title;
  final String body;
  final String? example;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF292929)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              color: kCardClubGreen,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          if (example != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              example!,
              style: const TextStyle(
                color: Color(0xFFA1A1AA),
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
