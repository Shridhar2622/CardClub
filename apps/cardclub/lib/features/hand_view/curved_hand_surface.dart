import 'dart:math' as math;

import 'package:cardclub/features/bluff/collection_motion.dart';

import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Presentation-only rank group for the collapsed lower curved fan.
class RankStackGroup {
  /// Creates a rank stack group.
  const RankStackGroup({
    required this.rank,
    required this.unselectedCards,
    required this.selected,
  });

  /// Cards already raised into the upper fan.
  final List<PlayingCard> selected;

  /// Rank shared by all cards in this stack.
  final Rank rank;

  /// Unselected physical cards currently in this stack.
  final List<PlayingCard> unselectedCards;

  /// Representative card sprite shown for this rank stack.
  PlayingCard get representative =>
      unselectedCards.firstOrNull ?? selected.first;

  /// Total physical cards of this rank.
  int get count => unselectedCards.length + selected.length;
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

  /// Subtle emphasis for the card passing through the center.
  double get scale => 1 + 0.04 * (1 - angle.abs() / 0.1).clamp(0.0, 1.0);
}

/// Layout output for a curved fan row.
class FanLayout {
  /// Creates a fan layout.
  const FanLayout({
    required this.contentWidth,
    required this.slots,
    this.offset = 0,
    this.step = 1,
  });

  /// Total scrollable width (`>= viewportWidth`).
  final double contentWidth;

  /// Clamped scroll position and distance between adjacent snap points.
  final double offset, step;

  /// Slot positions for each item.
  final List<FanSlot> slots;
}

/// Keep a dimmed control for fully selected groups so minus stays available.
List<RankStackGroup> groupHandByRank(
  List<PlayingCard> hand,
  Set<String> selectedCardIds,
) {
  final byRank = <Rank, List<PlayingCard>>{};
  for (final card in hand) {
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
    final selected = cards
        .where((c) => selectedCardIds.contains(c.cardId))
        .toList();
    if (cards.length == 1 && selected.isNotEmpty) continue;
    groups.add(
      RankStackGroup(
        rank: rank,
        selected: selected,
        unselectedCards: cards
            .where((c) => !selectedCardIds.contains(c.cardId))
            .toList(),
      ),
    );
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
  double scrollOffset = 0,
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

  final span = math.max(0.0, viewportWidth - 40 - cardWidth);
  final scrolling = span < minStep * (count - 1);
  final step = scrolling ? minStep : math.min(maxStep, span / (count - 1));
  // Leave a whole number of slots on each side of the central card.
  final side = scrolling
      ? (span / (2 * step)).floorToDouble()
      : (count - 1) / 2;
  final extent = scrolling ? (count - 1 - 2 * side) * step : 0.0;
  final offset = scrollOffset.clamp(0.0, extent);
  final half = math.max(1.0, viewportWidth / 2);
  final radius = math.max(half / maxTotalAngle, half * half / (2 * arcDrop));
  final slots = List<FanSlot>.generate(count, (i) {
    final distance = (i - side) * step - offset;
    // Extend offscreen slots tangentially so large decks never wrap around.
    final visible = distance.clamp(-half - cardWidth, half + cardWidth);
    final angle = visible / radius;
    final x = radius * math.sin(angle) + (distance - visible);
    return FanSlot(
      index: i,
      left: offset + (viewportWidth - cardWidth) / 2 + x,
      top: baseTop + radius * (1 - math.cos(angle)),
      angle: angle,
    );
  }, growable: false);
  return FanLayout(
    contentWidth: viewportWidth + extent,
    slots: slots,
    offset: offset,
    step: step,
  );
}

class _FanPhysics extends ClampingScrollPhysics {
  const _FanPhysics(this.step, {super.parent});
  final double step;

  @override
  _FanPhysics applyTo(ScrollPhysics? ancestor) =>
      _FanPhysics(step, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    final projected = position.pixels + velocity * 0.12;
    final target = ((projected / step).round() * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final tolerance = toleranceFor(position);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}

/// Unclipped quantity pill rendered above overlapping rank stacks.
class CardQuantityBadge extends StatelessWidget {
  /// Creates a quantity badge for a rank stack (`count > 1`).
  const CardQuantityBadge({super.key, required this.count, this.selected = 0});

  /// Selected quantity when a different group has focus.
  final int selected;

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
          selected == 0 ? '$count' : '$selected/$count',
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
    this.playerView,
    required this.hand,
    required this.selectedCardIds,
    required this.onSelectionChanged,
  });

  /// All physical cards in the player's private hand.
  final List<PlayingCard> hand;

  /// Local projection for detecting a live challenge collection.
  final BluffPlayerView? playerView;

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
  Rank? _activeRank;
  late final _collection = CollectionMotion(vsync: this)..addListener(_rotate);
  List<PlayingCard> _incoming = const [];
  final _unseen = <String>{};

  final ScrollController _upperScrollController = ScrollController();
  final ScrollController _lowerScrollController = ScrollController();
  @override
  void initState() {
    super.initState();
    _upperScrollController.addListener(_rotate);
    _lowerScrollController.addListener(_rotate);
  }

  void _rotate() => setState(() {});

  Duration _motion(ScrollController controller) =>
      controller.hasClients && controller.position.isScrollingNotifier.value
      ? Duration.zero
      : const Duration(milliseconds: 260);

  final Map<String, _FlightEntry> _flights = <String, _FlightEntry>{};

  @override
  void didUpdateWidget(covariant CurvedHandSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.hand.any(
      (c) => c.rank == _activeRank && widget.selectedCardIds.contains(c.cardId),
    )) {
      _activeRank = null;
    }
    final validIds = widget.hand.map((c) => c.cardId).toSet();
    final before = oldWidget.playerView;
    final after = widget.playerView;
    if (before?.playerId != after?.playerId ||
        (before != null &&
            after != null &&
            before.publicView.currentTurnPlayerId == before.playerId &&
            after.publicView.currentTurnPlayerId != after.playerId)) {
      _unseen.clear();
    }
    _unseen.retainAll(validIds);
    final recipient = collectionRecipient(
      oldWidget.playerView?.publicView,
      widget.playerView?.publicView,
    );
    if (recipient != null &&
        recipient == widget.playerView?.playerId &&
        recipient == oldWidget.playerView?.playerId) {
      final held = oldWidget.hand.map((c) => c.cardId).toSet();
      final added = widget.hand.where((c) => !held.contains(c.cardId)).toList();
      if (added.length == oldWidget.playerView!.publicView.pileCount) {
        _unseen.addAll(added.map((c) => c.cardId));
        if (!MediaQuery.disableAnimationsOf(context)) {
          _incoming = added;
          _collection.start(added.length);
        }
      }
    }
    if (_collection.isAnimating &&
        _incoming.any(
          (c) =>
              !validIds.contains(c.cardId) ||
              widget.selectedCardIds.contains(c.cardId),
        )) {
      _collection.stop();
    }
    final staleFlightIds = _flights.keys
        .where((id) => !validIds.contains(id))
        .toList(growable: false);
    for (final id in staleFlightIds) {
      _removeFlight(id);
    }
  }

  @override
  void dispose() {
    _collection.dispose();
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
    bool all = false,
    required RankStackGroup group,
    required FanSlot sourceSlot,
    required double viewportWidth,
    required double upperCardWidth,
    required double lowerZoneTop,
    required double upperZoneTop,
  }) {
    _acknowledge(group);
    if (group.count > 1 && _activeRank != group.rank) {
      setState(() => _activeRank = group.rank);
      if (!all && group.selected.isNotEmpty) return;
    }
    if (group.unselectedCards.isEmpty) return;
    GameFeedback.select(context);
    final adding = all ? group.unselectedCards : group.unselectedCards.take(1);
    final nextSelected = <String>{
      ...widget.selectedCardIds,
      ...adding.map((c) => c.cardId),
    };
    final nextUpperCards = orderedSelectedCards(widget.hand, nextSelected);
    final nextUpperLayout = computeFanLayout(
      count: nextUpperCards.length,
      viewportWidth: viewportWidth,
      cardWidth: upperCardWidth,
      baseTop: 6.0,
      arcDrop: 10.0,
      minStep: upperCardWidth * 0.72,
      scrollOffset: _upperScrollOffset,
      maxStep: upperCardWidth * 0.85,
      maxTotalAngle: 0.18,
    );

    final cardsToAnimate = adding.take(_maxSimultaneousFlights);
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
        toLeft: targetSlot.left - nextUpperLayout.offset,
        toTop: upperZoneTop + targetSlot.top,
        toAngle: targetSlot.angle,
        toScale: 1.0,
        toSelected: true,
        duration: Duration(milliseconds: all ? 320 : 210),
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
    GameFeedback.select(context);

    final nextSelected = <String>{...widget.selectedCardIds}
      ..remove(card.cardId);
    final nextGroups = groupHandByRank(widget.hand, nextSelected);
    final nextLowerLayout = computeFanLayout(
      count: nextGroups.length,
      viewportWidth: viewportWidth,
      cardWidth: lowerCardWidth,
      baseTop: 30.0,
      arcDrop: 18.0,
      minStep: lowerCardWidth * 0.72,
      scrollOffset: _lowerScrollOffset,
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
        toLeft: targetSlot.left - nextLowerLayout.offset,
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
    GameFeedback.select(context);

    final emptySelection = <String>{};
    final nextGroups = groupHandByRank(widget.hand, emptySelection);
    final nextLowerLayout = computeFanLayout(
      count: nextGroups.length,
      viewportWidth: viewportWidth,
      cardWidth: lowerCardWidth,
      baseTop: 30.0,
      arcDrop: 18.0,
      minStep: lowerCardWidth * 0.72,
      scrollOffset: _lowerScrollOffset,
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
        toLeft: targetSlot.left - nextLowerLayout.offset,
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
        final pending = <String>{};
        if (_collection.isAnimating) {
          for (var i = 0; i < _incoming.length; i++) {
            if (_collection.progress(i) < 1) {
              pending.add(_incoming[i].cardId);
            }
          }
        }
        // Reserve the new slots at once, but only expose landed cards to taps.
        final waiting = <int>{};
        if (pending.isNotEmpty) {
          for (var i = 0; i < rankGroups.length; i++) {
            final group = rankGroups[i];
            final ready = group.unselectedCards
                .where((c) => !pending.contains(c.cardId))
                .toList();
            if (ready.isEmpty && group.selected.isEmpty) {
              waiting.add(i);
            } else if (ready.length != group.unselectedCards.length) {
              rankGroups[i] = RankStackGroup(
                rank: group.rank,
                selected: group.selected,
                unselectedCards: ready,
              );
            }
          }
        }
        int landed(int i) => waiting.contains(i) ? 0 : rankGroups[i].count;
        final newCounts = [
          for (var i = 0; i < rankGroups.length; i++)
            waiting.contains(i)
                ? 0
                : rankGroups[i].unselectedCards
                      .where((c) => _unseen.contains(c.cardId))
                      .length,
        ];
        final selectedCards = orderedSelectedCards(
          widget.hand,
          widget.selectedCardIds,
        );

        final upperZoneTop = 4.0;
        final upperZoneHeight = upperCardHeight + 18.0;
        final lowerZoneTop = upperZoneTop + upperZoneHeight + 2.0;
        final lowerZoneHeight = lowerCardHeight + 56.0;
        final totalSurfaceHeight = lowerZoneTop + lowerZoneHeight;

        final upperLayout = computeFanLayout(
          count: selectedCards.length,
          viewportWidth: viewportWidth,
          cardWidth: upperCardWidth,
          baseTop: 6.0,
          arcDrop: 10.0,
          minStep: upperCardWidth * 0.72,
          scrollOffset: _upperScrollOffset,
          maxStep: upperCardWidth * 0.85,
          maxTotalAngle: 0.18,
        );

        final lowerLayout = computeFanLayout(
          count: rankGroups.length,
          viewportWidth: viewportWidth,
          cardWidth: lowerCardWidth,
          baseTop: 30.0,
          arcDrop: 18.0,
          minStep: lowerCardWidth * 0.72,
          scrollOffset: _lowerScrollOffset,
          maxStep: lowerCardWidth * 0.82,
        );

        final active = rankGroups.indexWhere(
          (g) => g.rank == _activeRank && g.count > 1 && g.selected.isNotEmpty,
        );
        void add(int i, {bool all = false}) => _handleTapRankStack(
          group: rankGroups[i],
          sourceSlot: lowerLayout.slots[i],
          viewportWidth: viewportWidth,
          upperCardWidth: upperCardWidth,
          lowerZoneTop: lowerZoneTop,
          upperZoneTop: upperZoneTop,
          all: all,
        );

        Widget controls(int i) {
          final group = rankGroups[i];
          final slot = lowerLayout.slots[i];
          final remaining = group.unselectedCards.isNotEmpty;
          final center = slot.left + lowerCardWidth / 2 - lowerLayout.offset;
          final width = math.min(144.0, viewportWidth);
          if (center < -lowerCardWidth / 2 ||
              center > viewportWidth + lowerCardWidth / 2) {
            return const SizedBox.shrink();
          }
          final left = (center - width / 2).clamp(0.0, viewportWidth - width);
          return Positioned(
            key: ValueKey('controls_${group.rank.name}'),
            left: lowerLayout.offset + left,
            top: slot.top - 28,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Transform.translate(
                transformHitTests: false,
                offset: Offset(
                  (1 - t) * (center + lowerCardWidth / 2 - left - width / 2),
                  0,
                ),
                child: Transform.scale(
                  scale: 0.6 + 0.4 * t,
                  transformHitTests: false,
                  child: child,
                ),
              ),
              child: SizedBox(
                width: width,
                child: Row(
                  children: [
                    _QuantityButton(
                      label: 'Remove one',
                      icon: Icons.remove,
                      onTap: () {
                        final card = group.selected.last;
                        _handleTapSelectedCard(
                          card: card,
                          sourceSlot:
                              upperLayout.slots[selectedCards.indexOf(card)],
                          viewportWidth: viewportWidth,
                          lowerCardWidth: lowerCardWidth,
                          lowerZoneTop: lowerZoneTop,
                          upperZoneTop: upperZoneTop,
                        );
                      },
                    ),
                    _QuantityButton(
                      label: 'Select all',
                      count: '${group.selected.length}/${group.count}',
                      onTap: remaining ? () => add(i, all: true) : null,
                    ),
                    _QuantityButton(
                      label: 'Add one',
                      icon: Icons.add,
                      onTap: remaining ? () => add(i) : null,
                    ),
                  ],
                ),
              ),
            ),
          );
        }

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
                        physics: _FanPhysics(upperLayout.step),
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.hardEdge,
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
                                  duration: _motion(_upperScrollController),
                                  curve: Curves.easeOutCubic,
                                  left: slot.left,
                                  top: slot.top,
                                  child: AnimatedRotation(
                                    duration: _motion(_upperScrollController),
                                    curve: Curves.easeOutCubic,
                                    turns: slot.angle / (2 * math.pi),
                                    child: Transform.scale(
                                      scale: slot.scale,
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
                        physics: _FanPhysics(lowerLayout.step),
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.hardEdge,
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
                                  waiting: landed(i) == 0,
                                  highlighted: newCounts[i] > 0,
                                  slot: lowerLayout.slots[i],
                                  lowerCardWidth: lowerCardWidth,
                                  onTap: () => add(i),
                                  onLongPress: rankGroups[i].count > 1
                                      ? () => add(i, all: true)
                                      : null,
                                ),
                              // Pass 2: Quantity badges always above cards
                              for (var i = 0; i < rankGroups.length; i++)
                                if (landed(i) > 1 && i != active)
                                  AnimatedPositioned(
                                    key: ValueKey<String>(
                                      'badge_${rankGroups[i].rank.name}',
                                    ),
                                    duration: _motion(_lowerScrollController),
                                    curve: Curves.easeOutCubic,
                                    left:
                                        lowerLayout.slots[i].left +
                                        lowerCardWidth -
                                        14,
                                    top: lowerLayout.slots[i].top - 6,
                                    child: TweenAnimationBuilder<double>(
                                      key: ValueKey(landed(i)),
                                      duration: const Duration(
                                        milliseconds: 230,
                                      ),
                                      tween: Tween(begin: 1.35, end: 1),
                                      curve: Curves.easeOutBack,
                                      builder: (_, scale, child) =>
                                          Transform.scale(
                                            scale: scale,
                                            child: child,
                                          ),
                                      child: CardQuantityBadge(
                                        count: landed(i),
                                        selected: rankGroups[i].selected.length,
                                      ),
                                    ),
                                  ),
                              for (var i = 0; i < rankGroups.length; i++)
                                if (newCounts[i] > 0)
                                  Positioned(
                                    key: ValueKey(
                                      'received_${rankGroups[i].rank.name}',
                                    ),
                                    left: lowerLayout.slots[i].left,
                                    top:
                                        lowerLayout.slots[i].top +
                                        lowerCardHeight -
                                        36,
                                    child: _ReceivedBadge(
                                      count: newCounts[i],
                                      onTap: () => _acknowledge(rankGroups[i]),
                                    ),
                                  ),
                              if (active >= 0) controls(active),
                            ],
                          ),
                        ),
                      ),
              ),

              for (final index in _collection.airborne)
                _incomingFlight(
                  index,
                  rankGroups,
                  lowerLayout,
                  viewportWidth,
                  lowerCardWidth,
                  lowerZoneTop,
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
                      child: IgnorePointer(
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

  Widget _incomingFlight(
    int index,
    List<RankStackGroup> groups,
    FanLayout layout,
    double width,
    double cardWidth,
    double zoneTop,
  ) {
    final card = _incoming[index];
    final target = layout.slots[groups.indexWhere((g) => g.rank == card.rank)];
    final t = _collection.progress(index);
    final left = target.left - layout.offset;
    final x = left.clamp(0.0, width - cardWidth);
    final point = CollectionMotion.point(
      Offset((width - cardWidth) / 2, 0),
      Offset(x, zoneTop + target.top),
      t,
    );
    return Positioned(
      key: ValueKey('incoming_${card.cardId}'),
      left: point.dx,
      top: point.dy,
      child: IgnorePointer(
        child: Opacity(
          opacity: left == x ? 1 : 1 - t * t,
          child: Transform.rotate(
            angle: target.angle * t + (1 - t) * 0.18,
            child: PlayingCardWidget(
              card: card,
              width: cardWidth,
              isSelected: false,
            ),
          ),
        ),
      ),
    );
  }

  void _acknowledge(RankStackGroup group) {
    if (_unseen.isEmpty) return;
    // Pending cards are excluded from the visible group until they land.
    setState(
      () => _unseen.removeAll(group.unselectedCards.map((c) => c.cardId)),
    );
  }

  Widget _buildLowerStackCard({
    required bool highlighted,
    required bool waiting,
    required RankStackGroup group,
    required FanSlot slot,
    required double lowerCardWidth,
    required VoidCallback onTap,
    required VoidCallback? onLongPress,
  }) {
    return AnimatedPositioned(
      key: ValueKey<String>('lower_${group.rank.name}'),
      duration: _motion(_lowerScrollController),
      curve: Curves.easeOutCubic,
      left: slot.left,
      top: slot.top,
      child: AnimatedRotation(
        duration: _motion(_lowerScrollController),
        curve: Curves.easeOutCubic,
        turns: slot.angle / (2 * math.pi),
        child: Transform.scale(
          scale: slot.scale,
          child: Opacity(
            opacity: waiting
                ? 0
                : group.unselectedCards.isEmpty
                ? 0.35
                : 1,
            child: IgnorePointer(
              ignoring: waiting,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    width: 3,
                    color: highlighted ? kCardClubGreen : Colors.transparent,
                  ),
                  color: highlighted
                      ? kCardClubGreen.withValues(alpha: 0.14)
                      : Colors.transparent,
                ),
                child: PlayingCardWidget(
                  card: group.representative,
                  width: lowerCardWidth,
                  isSelected: false,
                  liftOnSelect: false,
                  minimalHighlight: true,
                  onTap: onTap,
                  onLongPress: onLongPress,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double uiLerp(double a, double b, double t) => a + (b - a) * t;

class _ReceivedBadge extends StatelessWidget {
  const _ReceivedBadge({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$count new. Mark as seen',
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 38,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            decoration: BoxDecoration(
              color: kCardClubGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '+$count',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _QuantityButton extends StatelessWidget {
  const _QuantityButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.count,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? count;

  @override
  Widget build(BuildContext context) {
    final badge = count != null;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        enabled: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Center(
              child: Container(
                width: badge ? 42 : 36,
                height: badge ? 42 : 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: badge
                      ? const Color(0xFF62F6AB)
                      : const Color(0xFF073622),
                  border: Border.all(color: const Color(0xFF62F6AB)),
                  boxShadow: const [
                    BoxShadow(blurRadius: 4, color: Colors.black54),
                  ],
                ),
                child: badge
                    ? Padding(
                        padding: const EdgeInsets.all(4),
                        child: FittedBox(
                          child: Text(
                            count!,
                            style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      )
                    : Icon(
                        icon,
                        color: onTap == null ? Colors.white38 : Colors.white,
                        size: 22,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
