import 'dart:async';
import 'dart:math' as math;

import 'package:cardclub/features/bluff/card_flight_overlay.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Temporary Animation Lab for tuning physical card placement on-device
/// without rebuilding the APK.
class AnimationLabScreen extends ConsumerStatefulWidget {
  const AnimationLabScreen({super.key});

  @override
  ConsumerState<AnimationLabScreen> createState() => _AnimationLabScreenState();
}

class _AnimationLabScreenState extends ConsumerState<AnimationLabScreen> {
  static const List<int> _quickDurations = <int>[
    250,
    350,
    450,
    550,
    650,
    800,
    1000,
  ];

  static const List<PlayingCard> _previewCards = <PlayingCard>[
    PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'lab_1'),
    PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'lab_2'),
    PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'lab_3'),
    PlayingCard(suit: Suit.diamonds, rank: Rank.jack, cardId: 'lab_4'),
    PlayingCard(suit: Suit.spades, rank: Rank.ten, cardId: 'lab_5'),
    PlayingCard(suit: Suit.hearts, rank: Rank.seven, cardId: 'lab_6'),
    PlayingCard(suit: Suit.clubs, rank: Rank.three, cardId: 'lab_7'),
  ];

  final GlobalKey<CardFlightOverlayState> _overlayKey =
      GlobalKey<CardFlightOverlayState>();
  final GlobalKey _pileKey = GlobalKey();
  final List<GlobalKey> _cardKeys = List<GlobalKey>.generate(
    7,
    (_) => GlobalKey(),
  );

  int _previewCount = 3;
  int _pileCount = 1;
  bool _advancedExpanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _overlayKey.currentState?.registerPile(_pileKey);
      }
    });
  }

  void _triggerPreview(int count) {
    final cfg = ref.read(animationLabProvider);
    setState(() {
      _previewCount = count;
      _pileCount = 1;
    });
    final origins = <LocalPlayCardOrigin>[];
    for (var i = 0; i < count && i < _previewCards.length; i++) {
      final box = _cardKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final topLeft = box.localToGlobal(Offset.zero);
      final angle = (i - (count - 1) / 2) * 0.05;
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
      pileCountAfter: 1 + count,
    );
    Future<void>.delayed(
      Duration(milliseconds: cfg.totalDurationMs(count)),
      () {
        if (mounted) {
          setState(() => _pileCount = 1 + count);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(animationLabProvider);
    final notifier = ref.read(animationLabProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Animation Lab'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: () {
              unawaited(
                Clipboard.setData(ClipboardData(text: cfg.toClipboardText())),
              );
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Animation settings copied.')),
              );
            },
            icon: const Icon(Icons.copy, size: 16, color: kCardClubGreen),
            label: const Text(
              'Copy Settings',
              style: TextStyle(color: kCardClubGreen, fontSize: 13),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: <Widget>[
          _buildPreviewBox(cfg),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              _actionChip('Preview 1 Card', () => _triggerPreview(1)),
              _actionChip('Preview 3 Cards', () => _triggerPreview(3)),
              _actionChip('Preview 7 Cards', () => _triggerPreview(7)),
              _actionChip('Replay', () => _triggerPreview(_previewCount)),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Motion Preset',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final preset in MotionPreset.values)
                ChoiceChip(
                  label: Text(preset.label),
                  selected: cfg.preset == preset,
                  selectedColor: const Color(0xFF0A2414),
                  backgroundColor: const Color(0xFF141414),
                  side: BorderSide(
                    color: cfg.preset == preset
                        ? kCardClubGreen
                        : const Color(0xFF2A2A2A),
                  ),
                  labelStyle: TextStyle(
                    color: cfg.preset == preset
                        ? kCardClubGreen
                        : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) =>
                      unawaited(notifier.update(cfg.copyWith(preset: preset))),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Quick Durations',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final ms in _quickDurations)
                ActionChip(
                  label: Text('$ms ms'),
                  backgroundColor: cfg.singleDurationMs == ms
                      ? const Color(0xFF0A2414)
                      : const Color(0xFF141414),
                  side: BorderSide(
                    color: cfg.singleDurationMs == ms
                        ? kCardClubGreen
                        : const Color(0xFF2A2A2A),
                  ),
                  labelStyle: TextStyle(
                    color: cfg.singleDurationMs == ms
                        ? kCardClubGreen
                        : Colors.white70,
                    fontSize: 11,
                  ),
                  onPressed: () => unawaited(
                    notifier.update(
                      cfg.copyWith(
                        singleDurationMs: ms,
                        multiDurationMs: math.min(1500, ms + 20),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _slider(
            label: 'Throw duration',
            valueText: '${cfg.singleDurationMs} ms',
            value: cfg.singleDurationMs.toDouble(),
            min: 150,
            max: 1500,
            onChanged: (v) => unawaited(
              notifier.update(cfg.copyWith(singleDurationMs: v.round())),
            ),
          ),
          _slider(
            label: 'Multiple-card duration',
            valueText: '${cfg.multiDurationMs} ms',
            value: cfg.multiDurationMs.toDouble(),
            min: 150,
            max: 1500,
            onChanged: (v) => unawaited(
              notifier.update(cfg.copyWith(multiDurationMs: v.round())),
            ),
          ),
          _slider(
            label: 'Card stagger',
            valueText: '${cfg.staggerMs} ms',
            value: cfg.staggerMs.toDouble(),
            min: 0,
            max: 50,
            onChanged: (v) =>
                unawaited(notifier.update(cfg.copyWith(staggerMs: v.round()))),
          ),
          _slider(
            label: 'Bundle tightness',
            valueText: '${cfg.bundleTightness}%',
            value: cfg.bundleTightness.toDouble(),
            min: 0,
            max: 100,
            onChanged: (v) => unawaited(
              notifier.update(cfg.copyWith(bundleTightness: v.round())),
            ),
          ),
          const SizedBox(height: 6),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: _advancedExpanded,
              onExpansionChanged: (v) => setState(() => _advancedExpanded = v),
              tilePadding: EdgeInsets.zero,
              iconColor: Colors.white54,
              collapsedIconColor: Colors.white54,
              title: const Text(
                'Advanced Controls',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              children: <Widget>[
                _slider(
                  label: 'Throw curvature',
                  valueText: '${cfg.curvature}%',
                  value: cfg.curvature.toDouble(),
                  min: 0,
                  max: 100,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(curvature: v.round())),
                  ),
                ),
                _slider(
                  label: 'Gathering duration',
                  valueText: '${cfg.gatherPct}%',
                  value: cfg.gatherPct.toDouble(),
                  min: 0,
                  max: 35,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(gatherPct: v.round())),
                  ),
                ),
                _slider(
                  label: 'Flip start',
                  valueText: '${cfg.flipStartPct}%',
                  value: cfg.flipStartPct.toDouble(),
                  min: 5,
                  max: 75,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(flipStartPct: v.round())),
                  ),
                ),
                _slider(
                  label: 'Flip duration',
                  valueText: '${cfg.flipDurationPct}%',
                  value: cfg.flipDurationPct.toDouble(),
                  min: 10,
                  max: 60,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(flipDurationPct: v.round())),
                  ),
                ),
                _slider(
                  label: 'Rotation intensity',
                  valueText: '${cfg.rotationIntensity}%',
                  value: cfg.rotationIntensity.toDouble(),
                  min: 0,
                  max: 100,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(rotationIntensity: v.round())),
                  ),
                ),
                _slider(
                  label: 'Landing settle',
                  valueText: '${cfg.landingSettle}%',
                  value: cfg.landingSettle.toDouble(),
                  min: 0,
                  max: 100,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(landingSettle: v.round())),
                  ),
                ),
                _slider(
                  label: 'Bundle spread',
                  valueText: '${cfg.bundleSpread}%',
                  value: cfg.bundleSpread.toDouble(),
                  min: 0,
                  max: 100,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(bundleSpread: v.round())),
                  ),
                ),
                _slider(
                  label: 'Hand settle duration',
                  valueText: '${cfg.handSettleMs} ms',
                  value: cfg.handSettleMs.toDouble(),
                  min: 60,
                  max: 400,
                  onChanged: (v) => unawaited(
                    notifier.update(cfg.copyWith(handSettleMs: v.round())),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => unawaited(notifier.resetDefaults()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Color(0xFF333333)),
                  ),
                  child: const Text('Reset Defaults'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewBox(AnimationLabConfig cfg) {
    return Container(
      height: 230,
      decoration: BoxDecoration(
        color: const Color(0xFF061915),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1F3830)),
      ),
      child: CardBackTheme(
        design: CardBackTheme.defaultDesign,
        child: CardFlightOverlay(
          key: _overlayKey,
          config: cfg,
          playIdentity: 'preview',
          suppressed: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: KeyedSubtree(
                  key: _pileKey,
                  child: TablePile(count: _pileCount),
                ),
              ),
              const Divider(color: Color(0x3362F6AB), height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      for (var i = 0; i < _previewCards.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: KeyedSubtree(
                            key: _cardKeys[i],
                            child: SizedBox(
                              width: 44,
                              height: 44 / CardSpriteAtlas.cardAspectRatio,
                              child: PlayingCardWidget(
                                card: _previewCards[i],
                                width: 44,
                                isSelected: i < _previewCount,
                                minimalHighlight: true,
                                liftOnSelect: false,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionChip(String label, VoidCallback onTap) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: kCardClubGreen,
        side: const BorderSide(color: Color(0xFF28553E)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }

  Widget _slider({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            Text(
              valueText,
              style: const TextStyle(
                color: kCardClubGreen,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          activeColor: kCardClubGreen,
          inactiveColor: const Color(0xFF292929),
          onChanged: onChanged,
        ),
      ],
    );
  }
}
