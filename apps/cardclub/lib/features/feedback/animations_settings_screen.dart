import 'dart:async';

import 'package:cardclub/features/bluff/card_flight_overlay.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Polished user-facing Animations settings screen.
///
/// Exposes only [AnimationSpeed] and [ThrowStyle], a 3-card production preview
/// reusing [CardFlightOverlay], and Reset to Defaults.
class AnimationsSettingsScreen extends ConsumerStatefulWidget {
  /// Creates the Animations settings screen.
  const AnimationsSettingsScreen({super.key});

  @override
  ConsumerState<AnimationsSettingsScreen> createState() =>
      _AnimationsSettingsScreenState();
}

class _AnimationsSettingsScreenState
    extends ConsumerState<AnimationsSettingsScreen> {
  static const List<PlayingCard> _previewCards = <PlayingCard>[
    PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'anim_prev_1'),
    PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'anim_prev_2'),
    PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'anim_prev_3'),
  ];

  final GlobalKey<CardFlightOverlayState> _overlayKey =
      GlobalKey<CardFlightOverlayState>();
  final GlobalKey _pileKey = GlobalKey();
  final List<GlobalKey> _cardKeys = List<GlobalKey>.generate(
    3,
    (_) => GlobalKey(),
  );

  int _pileCount = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _overlayKey.currentState?.registerPile(_pileKey);
      }
    });
  }

  void _playPreview() {
    final cfg = ref.read(animationLabProvider);
    setState(() => _pileCount = 1);
    final origins = <LocalPlayCardOrigin>[];
    for (var i = 0; i < _previewCards.length; i++) {
      final box = _cardKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final topLeft = box.localToGlobal(Offset.zero);
      final angle = (i - 1) * 0.06;
      origins.add(
        LocalPlayCardOrigin(
          card: _previewCards[i],
          globalRect: topLeft & box.size,
          angle: angle,
        ),
      );
    }
    if (origins.isEmpty) return;
    _overlayKey.currentState?.launchLocalPlay(
      origins: origins,
      pileCountAfter: 1 + origins.length,
    );
    Future<void>.delayed(
      Duration(milliseconds: cfg.totalDurationMs(origins.length)),
      () {
        if (mounted) {
          setState(() => _pileCount = 1 + origins.length);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(animationLabProvider);
    final notifier = ref.read(animationLabProvider.notifier);
    final selectedSpeed = notifier.speed;
    final selectedStyle = notifier.style;
    final isDefault =
        selectedSpeed == AnimationSpeed.normal &&
        selectedStyle == ThrowStyle.natural;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Animations'),
      ),
      body: SafeArea(
        child: CardBackTheme(
          design: CardBackTheme.defaultDesign,
          child: CardFlightOverlay(
            key: _overlayKey,
            playIdentity: const ('animations_preview', 1, 'preview'),
            config: cfg,
            suppressed: MediaQuery.disableAnimationsOf(context),
            onFirstCardLanded: () {
              if (!mounted) return;
              setState(() => _pileCount = 4);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: <Widget>[
                _buildPreviewStage(),
                const SizedBox(height: 16),
                SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _playPreview,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kCardClubGreen,
                      side: const BorderSide(color: Color(0xFF234B32)),
                      backgroundColor: const Color(0xFF0A1D12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    label: const Text(
                      'Preview Animation',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Animation Speed',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                _SegmentedOptionRow<AnimationSpeed>(
                  values: AnimationSpeed.values,
                  selected: selectedSpeed,
                  labelOf: (v) => v.label,
                  onSelected: (v) => unawaited(notifier.setSpeed(v)),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Throw Style',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                _SegmentedOptionRow<ThrowStyle>(
                  values: ThrowStyle.values,
                  selected: selectedStyle,
                  labelOf: (v) => v.label,
                  onSelected: (v) => unawaited(notifier.setStyle(v)),
                ),
                const SizedBox(height: 32),
                TextButton(
                  onPressed: isDefault
                      ? null
                      : () => unawaited(notifier.resetDefaults()),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white70,
                    disabledForegroundColor: Colors.white24,
                  ),
                  child: const Text('Reset to Defaults'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewStage() {
    const double cardW = 46;
    const double cardH = cardW / CardSpriteAtlas.cardAspectRatio;
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF222222)),
      ),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: KeyedSubtree(
                key: _pileKey,
                child: TablePile(count: _pileCount),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (var i = 0; i < _previewCards.length; i++)
                  Transform.translate(
                    offset: Offset((i - 1) * -6, (i - 1).abs() * 3.0),
                    child: Transform.rotate(
                      angle: (i - 1) * 0.06,
                      child: SizedBox(
                        key: _cardKeys[i],
                        width: cardW,
                        height: cardH,
                        child: PlayingCardWidget(
                          card: _previewCards[i],
                          width: cardW,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedOptionRow<T> extends StatelessWidget {
  const _SegmentedOptionRow({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF262626)),
      ),
      child: Row(
        children: <Widget>[
          for (final value in values)
            Expanded(
              child: Semantics(
                button: true,
                selected: value == selected,
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onSelected(value),
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      color: value == selected
                          ? const Color(0xFF0E2A19)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: value == selected
                            ? kCardClubGreen
                            : Colors.transparent,
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        labelOf(value),
                        maxLines: 1,
                        style: TextStyle(
                          color: value == selected
                              ? kCardClubGreen
                              : Colors.white70,
                          fontSize: 13,
                          fontWeight: value == selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
