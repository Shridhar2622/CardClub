import 'dart:math' as math;

import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Presentation-only rank group for the collapsed lower curved fan.
class RankStackGroup {
  /// Creates a rank stack group.
  const RankStackGroup({required this.rank, required this.unselectedCards});

  /// Rank shared by all cards in this stack.
  final Rank rank;

  /// Unselected physical cards currently in this stack.
  final List<PlayingCard> unselectedCards;

  /// Representative card sprite shown for this rank stack.
  PlayingCard get representative => unselectedCards.first;

  /// Number of unselected cards in this stack.
  int get count => unselectedCards.length;
}

/// Computed slot geometry for a single item in a curved fan.
class FanSlot {
  /// Creates a fan slot.
  const FanSlot({
    required this.index,
    required this.left,
    required this.top,
    required this.angle,
  });

  /// Zero-based index inside the fan.
  final int index;

  /// Left offset inside the fan's scrollable content.
  final double left;

  /// Top offset inside the fan's container.
  final double top;

  /// Rotation in radians around the card center.
  final double angle;
}

/// Layout output for a curved fan row.
class FanLayout {
  /// Creates a fan layout.
  const FanLayout({required this.contentWidth, required this.slots});

  /// Total scrollable width (`>= viewportWidth`).
  final double contentWidth;

  /// Slot positions for each item.
  final List<FanSlot> slots;
}

/// Groups [hand] by [Rank] in standard rank order, keeping only unselected
/// cards for the lower fan. Every physical card keeps its unique `cardId`.
List<RankStackGroup> groupHandByRank(
  List<PlayingCard> hand,
  Set<String> selectedCardIds,
) {
  final byRank = <Rank, List<PlayingCard>>{};
  for (final card in hand) {
    if (selectedCardIds.contains(card.cardId)) continue;
    (byRank[card.rank] ??= <PlayingCard>[]).add(card);
  }

  final groups = <RankStackGroup>[];
  for (final rank in Rank.values) {
    final cards = byRank[rank];
    if (cards == null || cards.isEmpty) continue;
    cards.sort((a, b) {
      final suitCmp = a.suit.index.compareTo(b.suit.index);
      return suitCmp != 0 ? suitCmp : a.cardId.compareTo(b.cardId);
    });
    groups.add(RankStackGroup(rank: rank, unselectedCards: cards));
  }
  return groups;
}

/// Returns all selected physical cards ordered deterministically by rank & suit.
List<PlayingCard> orderedSelectedCards(
  List<PlayingCard> hand,
  Set<String> selectedCardIds,
) {
  final selected = hand
      .where((c) => selectedCardIds.contains(c.cardId))
      .toList(growable: false);
  selected.sort((a, b) {
    final rankCmp = a.rank.index.compareTo(b.rank.index);
    if (rankCmp != 0) return rankCmp;
    final suitCmp = a.suit.index.compareTo(b.suit.index);
    return suitCmp != 0 ? suitCmp : a.cardId.compareTo(b.cardId);
  });
  return selected;
}

/// Computes curved arc positions for [count] cards or rank stacks.
FanLayout computeFanLayout({
  required int count,
  required double viewportWidth,
  required double cardWidth,
  required double baseTop,
  required double arcDrop,
  required double minStep,
  required double maxStep,
  double maxTotalAngle = 0.24,
}) {
  if (count <= 0) {
    return FanLayout(contentWidth: viewportWidth, slots: const <FanSlot>[]);
  }
  if (count == 1) {
    final left = math.max(12.0, (viewportWidth - cardWidth) / 2.0);
    return FanLayout(
      contentWidth: viewportWidth,
      slots: <FanSlot>[FanSlot(index: 0, left: left, top: baseTop, angle: 0.0)],
    );
  }

  const horizontalMargin = 20.0;
  final availableSpan = math.max(
    cardWidth,
    viewportWidth - horizontalMargin * 2 - cardWidth,
  );
  final step = (availableSpan / (count - 1)).clamp(minStep, maxStep);
  final totalSpan = (count - 1) * step + cardWidth;
  final contentWidth = math.max(
    viewportWidth,
    totalSpan + horizontalMargin * 2,
  );
  final startX = (contentWidth - totalSpan) / 2.0;
  final spreadAngle = math.min(maxTotalAngle, count * 0.032);

  final slots = List<FanSlot>.generate(count, (i) {
    final t = (i / (count - 1)) * 2.0 - 1.0;
    return FanSlot(
      index: i,
      left: startX + i * step,
      top: baseTop + (t * t) * arcDrop,
      angle: t * spreadAngle,
    );
  }, growable: false);

  return FanLayout(contentWidth: contentWidth, slots: slots);
}

/// Unclipped quantity pill rendered above overlapping rank stacks.
class CardQuantityBadge extends StatelessWidget {
  /// Creates a quantity badge for a rank stack (`count > 1`).
  const CardQuantityBadge({super.key, required this.count});

  /// Number of cards in the stack.
  final int count;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        constraints: const BoxConstraints(minWidth: 22, minHeight: 20),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF121212),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF292929), width: 1.2),
        ),
        alignment: Alignment.center,
        child: Text(
          '$count',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

class _FlightEntry {
  _FlightEntry({
    required this.card,
    required this.fromLeft,
    required this.fromTop,
    required this.fromAngle,
    required this.fromScale,
    required this.toLeft,
    required this.toTop,
    required this.toAngle,
    required this.toScale,
    required this.toSelected,
    required this.controller,
  });

  final PlayingCard card;
  final double fromLeft;
  final double fromTop;
  final double fromAngle;
  final double fromScale;
  final double toLeft;
  final double toTop;
  final double toAngle;
  final double toScale;
  final bool toSelected;
  final AnimationController controller;
}

/// Interactive dual-fan card surface with rank grouping, animated stack
/// expansion, individual card deselection, regrouping, and large-hand scroll.
class CurvedHandSurface extends StatefulWidget {
  /// Creates a curved dual-fan hand surface.
  const CurvedHandSurface({
    super.key,
    required this.hand,
    required this.selectedCardIds,
    required this.onSelectionChanged,
  });

  /// All physical cards in the player's private hand.
  final List<PlayingCard> hand;

  /// Currently selected `cardId`s.
  final Set<String> selectedCardIds;

  /// Called whenever selection changes.
  final ValueChanged<Set<String>> onSelectionChanged;

  @override
  State<CurvedHandSurface> createState() => _CurvedHandSurfaceState();
}

class _CurvedHandSurfaceState extends State<CurvedHandSurface>
    with TickerProviderStateMixin {
  static const int _maxSimultaneousFlights = 12;

  final ScrollController _upperScrollController = ScrollController();
  final ScrollController _lowerScrollController = ScrollController();
  final Map<String, _FlightEntry> _flights = <String, _FlightEntry>{};

  @override
  void didUpdateWidget(covariant CurvedHandSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    final validIds = widget.hand.map((c) => c.cardId).toSet();
    final staleFlightIds = _flights.keys
        .where((id) => !validIds.contains(id))
        .toList(growable: false);
    for (final id in staleFlightIds) {
      _removeFlight(id);
    }
  }

  @override
  void dispose() {
    for (final entry in _flights.values) {
      entry.controller.dispose();
    }
    _flights.clear();
    _upperScrollController.dispose();
    _lowerScrollController.dispose();
    super.dispose();
  }

  void _removeFlight(String cardId) {
    final removed = _flights.remove(cardId);
    removed?.controller.dispose();
  }

  void _launchFlight({
    required PlayingCard card,
    required double fromLeft,
    required double fromTop,
    required double fromAngle,
    required double fromScale,
    required double toLeft,
    required double toTop,
    required double toAngle,
    required double toScale,
    required bool toSelected,
    required Duration duration,
  }) {
    // Rapid-tap safety: cancel any previous flight for this exact cardId.
    _removeFlight(card.cardId);

    final controller = AnimationController(vsync: this, duration: duration);
    final entry = _FlightEntry(
      card: card,
      fromLeft: fromLeft,
      fromTop: fromTop,
      fromAngle: fromAngle,
      fromScale: fromScale,
      toLeft: toLeft,
      toTop: toTop,
      toAngle: toAngle,
      toScale: toScale,
      toSelected: toSelected,
      controller: controller,
    );
    _flights[card.cardId] = entry;
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted && identical(_flights[card.cardId], entry)) {
          setState(() {
            _removeFlight(card.cardId);
          });
        }
      }
    });
    controller.forward();
  }

  double get _upperScrollOffset =>
      _upperScrollController.hasClients ? _upperScrollController.offset : 0.0;

  double get _lowerScrollOffset =>
      _lowerScrollController.hasClients ? _lowerScrollController.offset : 0.0;

  void _handleTapRankStack({
    required RankStackGroup group,
    required FanSlot sourceSlot,
    required double viewportWidth,
    required double upperCardWidth,
    required double lowerZoneTop,
    required double upperZoneTop,
  }) {
    HapticFeedback.selectionClick();

    final nextSelected = <String>{
      ...widget.selectedCardIds,
      ...group.unselectedCards.map((c) => c.cardId),
    };
    final nextUpperCards = orderedSelectedCards(widget.hand, nextSelected);
    final nextUpperLayout = computeFanLayout(
      count: nextUpperCards.length,
      viewportWidth: viewportWidth,
      cardWidth: upperCardWidth,
      baseTop: 6.0,
      arcDrop: 10.0,
      minStep: upperCardWidth * 0.56,
      maxStep: upperCardWidth * 0.85,
      maxTotalAngle: 0.18,
    );

    final cardsToAnimate = group.unselectedCards.take(_maxSimultaneousFlights);
    for (final card in cardsToAnimate) {
      final targetIndex = nextUpperCards.indexWhere(
        (c) => c.cardId == card.cardId,
      );
      if (targetIndex < 0) continue;
      final targetSlot = nextUpperLayout.slots[targetIndex];
      _launchFlight(
        card: card,
        fromLeft: sourceSlot.left - _lowerScrollOffset,
        fromTop: lowerZoneTop + sourceSlot.top,
        fromAngle: sourceSlot.angle,
        fromScale: 1.0,
        toLeft: targetSlot.left - _upperScrollOffset,
        toTop: upperZoneTop + targetSlot.top,
        toAngle: targetSlot.angle,
        toScale: 1.0,
        toSelected: true,
        duration: Duration(
          milliseconds: group.unselectedCards.length > 1 ? 320 : 210,
        ),
      );
    }

    widget.onSelectionChanged(nextSelected);
  }

  void _handleTapSelectedCard({
    required PlayingCard card,
    required FanSlot sourceSlot,
    required double viewportWidth,
    required double lowerCardWidth,
    required double lowerZoneTop,
    required double upperZoneTop,
  }) {
    HapticFeedback.selectionClick();

    final nextSelected = <String>{...widget.selectedCardIds}
      ..remove(card.cardId);
    final nextGroups = groupHandByRank(widget.hand, nextSelected);
    final nextLowerLayout = computeFanLayout(
      count: nextGroups.length,
      viewportWidth: viewportWidth,
      cardWidth: lowerCardWidth,
      baseTop: 12.0,
      arcDrop: 18.0,
      minStep: lowerCardWidth * 0.52,
      maxStep: lowerCardWidth * 0.82,
    );

    final targetGroupIndex = nextGroups.indexWhere((g) => g.rank == card.rank);
    if (targetGroupIndex >= 0) {
      final targetSlot = nextLowerLayout.slots[targetGroupIndex];
      _launchFlight(
        card: card,
        fromLeft: sourceSlot.left - _upperScrollOffset,
        fromTop: upperZoneTop + sourceSlot.top,
        fromAngle: sourceSlot.angle,
        fromScale: 1.0,
        toLeft: targetSlot.left - _lowerScrollOffset,
        toTop: lowerZoneTop + targetSlot.top,
        toAngle: targetSlot.angle,
        toScale: 1.0,
        toSelected: false,
        duration: const Duration(milliseconds: 220),
      );
    }

    widget.onSelectionChanged(nextSelected);
  }

  void _handleClearSelection({
    required List<PlayingCard> currentUpperCards,
    required FanLayout currentUpperLayout,
    required double viewportWidth,
    required double lowerCardWidth,
    required double lowerZoneTop,
    required double upperZoneTop,
  }) {
    if (currentUpperCards.isEmpty) return;
    HapticFeedback.selectionClick();

    final emptySelection = <String>{};
    final nextGroups = groupHandByRank(widget.hand, emptySelection);
    final nextLowerLayout = computeFanLayout(
      count: nextGroups.length,
      viewportWidth: viewportWidth,
      cardWidth: lowerCardWidth,
      baseTop: 12.0,
      arcDrop: 18.0,
      minStep: lowerCardWidth * 0.52,
      maxStep: lowerCardWidth * 0.82,
    );

    final countToAnimate = math.min(
      currentUpperCards.length,
      _maxSimultaneousFlights,
    );
    for (var i = 0; i < countToAnimate; i++) {
      final card = currentUpperCards[i];
      final sourceSlot = currentUpperLayout.slots[i];
      final targetGroupIndex = nextGroups.indexWhere(
        (g) => g.rank == card.rank,
      );
      if (targetGroupIndex < 0) continue;
      final targetSlot = nextLowerLayout.slots[targetGroupIndex];
      _launchFlight(
        card: card,
        fromLeft: sourceSlot.left - _upperScrollOffset,
        fromTop: upperZoneTop + sourceSlot.top,
        fromAngle: sourceSlot.angle,
        fromScale: 1.0,
        toLeft: targetSlot.left - _lowerScrollOffset,
        toTop: lowerZoneTop + targetSlot.top,
        toAngle: targetSlot.angle,
        toScale: 1.0,
        toSelected: false,
        duration: const Duration(milliseconds: 260),
      );
    }

    widget.onSelectionChanged(emptySelection);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hand.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Text(
            'No cards in hand',
            style: TextStyle(color: Color(0xFFA1A1AA)),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth;
        final lowerCardWidth = (viewportWidth / 5.8).clamp(54.0, 74.0);
        final lowerCardHeight =
            lowerCardWidth / CardSpriteAtlas.cardAspectRatio;
        final upperCardWidth = (lowerCardWidth * 0.86).clamp(48.0, 66.0);
        final upperCardHeight =
            upperCardWidth / CardSpriteAtlas.cardAspectRatio;

        final rankGroups = groupHandByRank(widget.hand, widget.selectedCardIds);
        final selectedCards = orderedSelectedCards(
          widget.hand,
          widget.selectedCardIds,
        );

        final upperZoneTop = 4.0;
        final upperZoneHeight = upperCardHeight + 18.0;
        final lowerZoneTop = upperZoneTop + upperZoneHeight + 2.0;
        final lowerZoneHeight = lowerCardHeight + 32.0;
        final totalSurfaceHeight = lowerZoneTop + lowerZoneHeight;

        final upperLayout = computeFanLayout(
          count: selectedCards.length,
          viewportWidth: viewportWidth,
          cardWidth: upperCardWidth,
          baseTop: 6.0,
          arcDrop: 10.0,
          minStep: upperCardWidth * 0.56,
          maxStep: upperCardWidth * 0.85,
          maxTotalAngle: 0.18,
        );

        final lowerLayout = computeFanLayout(
          count: rankGroups.length,
          viewportWidth: viewportWidth,
          cardWidth: lowerCardWidth,
          baseTop: 12.0,
          arcDrop: 18.0,
          minStep: lowerCardWidth * 0.52,
          maxStep: lowerCardWidth * 0.82,
        );

        return SizedBox(
          height: totalSurfaceHeight,
          width: viewportWidth,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Upper selected fan
              Positioned(
                left: 0,
                right: 0,
                top: upperZoneTop,
                height: upperZoneHeight,
                child: selectedCards.isEmpty
                    ? const Center(
                        child: Text(
                          'Tap cards below to select',
                          style: TextStyle(
                            color: Color(0xFF52525B),
                            fontSize: 12,
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _upperScrollController,
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        child: SizedBox(
                          width: upperLayout.contentWidth,
                          height: upperZoneHeight,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: List<Widget>.generate(
                              selectedCards.length,
                              (i) {
                                final card = selectedCards[i];
                                final slot = upperLayout.slots[i];
                                final inFlight =
                                    _flights[card.cardId]?.toSelected ?? false;
                                return AnimatedPositioned(
                                  key: ValueKey<String>('upper_${card.cardId}'),
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                  left: slot.left,
                                  top: slot.top,
                                  child: AnimatedRotation(
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOutCubic,
                                    turns: slot.angle / (2 * math.pi),
                                    child: Opacity(
                                      opacity: inFlight ? 0.0 : 1.0,
                                      child: PlayingCardWidget(
                                        card: card,
                                        width: upperCardWidth,
                                        isSelected: true,
                                        liftOnSelect: false,
                                        minimalHighlight: true,
                                        onTap: () => _handleTapSelectedCard(
                                          card: card,
                                          sourceSlot: slot,
                                          viewportWidth: viewportWidth,
                                          lowerCardWidth: lowerCardWidth,
                                          lowerZoneTop: lowerZoneTop,
                                          upperZoneTop: upperZoneTop,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
              ),

              // Lower rank-grouped fan + dedicated badge overlay pass
              Positioned(
                left: 0,
                right: 0,
                top: lowerZoneTop,
                height: lowerZoneHeight,
                child: rankGroups.isEmpty
                    ? const SizedBox.shrink()
                    : SingleChildScrollView(
                        controller: _lowerScrollController,
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        child: SizedBox(
                          width: lowerLayout.contentWidth,
                          height: lowerZoneHeight,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              // Pass 1: Rank stack cards
                              for (var i = 0; i < rankGroups.length; i++)
                                _buildLowerStackCard(
                                  group: rankGroups[i],
                                  slot: lowerLayout.slots[i],
                                  lowerCardWidth: lowerCardWidth,
                                  viewportWidth: viewportWidth,
                                  upperCardWidth: upperCardWidth,
                                  lowerZoneTop: lowerZoneTop,
                                  upperZoneTop: upperZoneTop,
                                ),
                              // Pass 2: Quantity badges always above cards
                              for (var i = 0; i < rankGroups.length; i++)
                                if (rankGroups[i].count > 1)
                                  AnimatedPositioned(
                                    key: ValueKey<String>(
                                      'badge_${rankGroups[i].rank.name}',
                                    ),
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOutCubic,
                                    left:
                                        lowerLayout.slots[i].left +
                                        lowerCardWidth -
                                        14,
                                    top: lowerLayout.slots[i].top - 6,
                                    child: CardQuantityBadge(
                                      count: rankGroups[i].count,
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ),
              ),

              // Active flight layer spanning both fans
              for (final flight in _flights.values)
                AnimatedBuilder(
                  key: ValueKey<String>('flight_${flight.card.cardId}'),
                  animation: flight.controller,
                  builder: (context, _) {
                    final t = Curves.easeOutCubic.transform(
                      flight.controller.value,
                    );
                    final left = uiLerp(flight.fromLeft, flight.toLeft, t);
                    final top = uiLerp(flight.fromTop, flight.toTop, t);
                    final angle = uiLerp(flight.fromAngle, flight.toAngle, t);
                    final cardW = uiLerp(
                      flight.toSelected ? lowerCardWidth : upperCardWidth,
                      flight.toSelected ? upperCardWidth : lowerCardWidth,
                      t,
                    );
                    return Positioned(
                      left: left,
                      top: top,
                      child: Transform.rotate(
                        angle: angle,
                        child: PlayingCardWidget(
                          card: flight.card,
                          width: cardW,
                          isSelected: flight.toSelected,
                          liftOnSelect: false,
                          minimalHighlight: true,
                        ),
                      ),
                    );
                  },
                ),

              // Unobtrusive Clear control when cards are selected
              if (selectedCards.isNotEmpty)
                Positioned(
                  right: 0,
                  top: 0,
                  child: GestureDetector(
                    onTap: () => _handleClearSelection(
                      currentUpperCards: selectedCards,
                      currentUpperLayout: upperLayout,
                      viewportWidth: viewportWidth,
                      lowerCardWidth: lowerCardWidth,
                      lowerZoneTop: lowerZoneTop,
                      upperZoneTop: upperZoneTop,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121212),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF292929)),
                      ),
                      child: const Text(
                        'Clear',
                        style: TextStyle(
                          color: Color(0xFFA1A1AA),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLowerStackCard({
    required RankStackGroup group,
    required FanSlot slot,
    required double lowerCardWidth,
    required double viewportWidth,
    required double upperCardWidth,
    required double lowerZoneTop,
    required double upperZoneTop,
  }) {
    return AnimatedPositioned(
      key: ValueKey<String>('lower_${group.rank.name}'),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      left: slot.left,
      top: slot.top,
      child: AnimatedRotation(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        turns: slot.angle / (2 * math.pi),
        child: PlayingCardWidget(
          card: group.representative,
          width: lowerCardWidth,
          isSelected: false,
          liftOnSelect: false,
          minimalHighlight: true,
          onTap: () => _handleTapRankStack(
            group: group,
            sourceSlot: slot,
            viewportWidth: viewportWidth,
            upperCardWidth: upperCardWidth,
            lowerZoneTop: lowerZoneTop,
            upperZoneTop: upperZoneTop,
          ),
        ),
      ),
    );
  }
}

double uiLerp(double a, double b, double t) => a + (b - a) * t;
