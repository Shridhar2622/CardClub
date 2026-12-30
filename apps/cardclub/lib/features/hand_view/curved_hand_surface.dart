import 'dart:async';
import 'dart:math' as math;

import 'package:cardclub/features/bluff/card_flight_overlay.dart';
import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/feedback/cardclub_feedback.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// Keep a dimmed placeholder for fully selected duplicate ranks.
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
  bool centerOnDeal = false,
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
  // For an even hand put the earlier middle rank at the crown.
  final offset = centerOnDeal && scrolling
      ? ((count - 1) ~/ 2 - side) * step
      : scrollOffset.clamp(0.0, extent);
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

  /// Number of cards currently raised from this rank.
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
    this.grouped = true,
    this.sortRequest = 0,
    required this.hand,
    required this.selectedCardIds,
    required this.onSelectionChanged,
    this.sessionId = 'local',
    this.matchNumber = 1,
    this.handSettleMs = 180,
  });

  /// All physical cards in the player's private hand.
  final List<PlayingCard> hand;

  /// Local projection for detecting a live challenge collection.
  final BluffPlayerView? playerView;

  final String sessionId;
  final int matchNumber;
  final int handSettleMs;

  /// Collapse duplicate ranks into one selectable stack.
  final bool grouped;

  /// Increment to restore automatic sorting for the displayed fan only.
  final int sortRequest;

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
  bool _hasArranged = false;
  double get _emptyUpperHeight => _hasArranged ? 0 : 20;
  late final _collection = CollectionMotion(vsync: this)
    ..addListener(_handleCollectionTick);
  late final AnimationController _penaltyShake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final AnimationController _dealMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 780),
  )..addListener(_onDealTick);
  late final AnimationController _playMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..addListener(_onPlayTick);
  bool _dealChecked = false;
  List<int> _dealSlotIndices = const <int>[];
  List<({PlayingCard card, Offset fromPos, double fromAngle, double width})>
  _outgoingPlay = const [];
  final Map<String, ({Offset pos, double angle, double width})> _lastCardPoses =
      <String, ({Offset pos, double angle, double width})>{};
  bool _penaltyTriggered = false;
  bool _overlayOwnsCollection = false;
  final Map<String, LocalCollectionTarget> _lastCollectionTargets =
      <String, LocalCollectionTarget>{};

  void _onDealTick() {
    if (_dealMotion.status == AnimationStatus.completed) {
      _dealSlotIndices = const <int>[];
    }
  }

  void _onPlayTick() {
    if (_playMotion.status == AnimationStatus.completed) {
      _outgoingPlay = const [];
    }
  }

  List<PlayingCard> _incoming = const [];

  void _handleCollectionTick() {
    if (_incoming.isNotEmpty &&
        !_penaltyTriggered &&
        (_collection.progress(0) >= 1.0 ||
            _collection.status == AnimationStatus.completed)) {
      _penaltyTriggered = true;
      _penaltyShake.forward(from: 0);
      GameFeedback.penalty(context);
    }
    if (_collection.status == AnimationStatus.completed) {
      _overlayOwnsCollection = false;
    }
    _rotate();
  }

  final _unseen = <String>{};
  final _orders = <bool, List<String>>{};
  // Parent updates cover hand, selection, sort and mode changes. Scroll and
  // animation ticks only need geometry, not another sort of the same cards.
  List<RankStackGroup>? _lowerCache;
  List<PlayingCard>? _upperCache;

  // Track the entire hand, including raised cards, in both manual layouts.
  // Existing ranks retain their slots. New ranks or cards join at the end.
  void _syncManualOrders() {
    if (_orders.isEmpty) return;
    final groups = groupHandByRank(widget.hand, const {});
    for (final entry in _orders.entries) {
      final incoming = <String>{
        for (final group in groups)
          if (entry.key)
            group.rank.name
          else
            for (final card in group.unselectedCards) 'card_${card.cardId}',
      };
      entry.value.removeWhere((id) => !incoming.remove(id));
      entry.value.addAll(incoming);
    }
  }

  String? _dragId;
  Offset _liftOrigin = Offset.zero;
  Offset _liftCenter = Offset.zero;
  int _edgeDirection = 0;

  List<RankStackGroup> _lowerGroups(Set<String> selected) {
    final groups = groupHandByRank(widget.hand, selected);
    final slots = widget.grouped
        ? groups
        : [
            for (final group in groups)
              for (final card in group.unselectedCards)
                RankStackGroup(
                  rank: card.rank,
                  selected: const [],
                  unselectedCards: [card],
                ),
          ];
    final order = _orders[widget.grouped];
    if (order == null) return slots;
    final remaining = {for (final group in slots) _slotId(group): group};
    return [for (final id in order) ?remaining.remove(id), ...remaining.values];
  }

  void _stopDrag() {
    if (_edgeDirection != 0 && _lowerScrollController.hasClients) {
      _lowerScrollController.jumpTo(_lowerScrollOffset);
    }
    _edgeDirection = 0;
    _dragId = null;
  }

  void _moveDrag(Offset delta, double width) {
    if (_dragId == null) return;
    setState(() => _liftCenter = _liftOrigin + delta);
    final x = _liftCenter.dx;
    final direction = x < 32
        ? -1
        : x > width - 32
        ? 1
        : 0;
    if (direction == _edgeDirection) return;
    _edgeDirection = direction;
    if (!_lowerScrollController.hasClients) return;
    final position = _lowerScrollController.position;
    if (direction == 0) {
      position.jumpTo(position.pixels);
      return;
    }
    final end = direction > 0 ? position.maxScrollExtent : 0.0;
    final ms = ((end - position.pixels).abs() * 4).round();
    if (ms > 0) {
      unawaited(
        position.animateTo(
          end,
          duration: Duration(milliseconds: ms),
          curve: Curves.linear,
        ),
      );
    }
  }

  void _drop(List<RankStackGroup> slots) {
    if (_dragId == null) return;
    final before = _lowerGroups(widget.selectedCardIds).map(_slotId).toList();
    final after = slots.map(_slotId).toList();
    if (before.indexOf(_dragId!) != after.indexOf(_dragId!)) {
      // Leave temporarily raised cards in their existing positions.
      final all = _lowerGroups(const {}).map(_slotId).toList();
      final visible = before.toSet();
      var i = 0;
      _hasArranged = true;
      _orders[widget.grouped] = [
        for (final id in all) visible.contains(id) ? after[i++] : id,
      ];
      _lowerCache = null;
      GameFeedback.slide(context);
    }
    setState(_stopDrag);
  }

  String _slotId(RankStackGroup group) =>
      widget.grouped ? group.rank.name : 'card_${group.representative.cardId}';

  bool _targets(RankStackGroup group, PlayingCard card) => widget.grouped
      ? group.rank == card.rank
      : group.representative.cardId == card.cardId;

  final ScrollController _upperScrollController = ScrollController();
  ScrollController? _lowerController;
  ScrollController get _lowerScrollController => _lowerController!;
  @override
  void initState() {
    super.initState();
  }

  void _rotate() => setState(() {});

  Duration _motion(ScrollController controller) =>
      controller.hasClients && controller.position.isScrollingNotifier.value
      ? Duration.zero
      : Duration(milliseconds: widget.handSettleMs);

  final Map<String, _FlightEntry> _flights = <String, _FlightEntry>{};

  void _maybeStartDeal() {
    if (_dealChecked) return;
    _dealChecked = true;
    final pv = widget.playerView;
    if (pv == null ||
        !pv.publicView.isOpeningPlay ||
        pv.publicView.stats.turns != 0 ||
        widget.hand.isEmpty ||
        widget.selectedCardIds.isNotEmpty ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    var shouldAnimate = true;
    try {
      shouldAnimate = ProviderScope.containerOf(context, listen: false)
          .read(cardClubFeedbackProvider.notifier)
          .markDealAnimated(
            sessionId: widget.sessionId,
            matchNumber: widget.matchNumber,
            playerId: pv.playerId,
          );
    } on Object {
      shouldAnimate = true;
    }
    if (!shouldAnimate) return;
    final count = _lowerGroups(widget.selectedCardIds).length;
    if (count == 0) return;
    if (count <= 12) {
      _dealSlotIndices = List<int>.generate(count, (i) => i);
    } else {
      _dealSlotIndices = List<int>.generate(
        12,
        (k) => ((k * (count - 1)) / 11).round(),
      );
    }
    _dealMotion.forward(from: 0);
  }

  double _dealFlightProgress(int slotIndex, int groupCount) {
    if (!_dealMotion.isAnimating || _dealSlotIndices.isEmpty) return 1.0;
    final reps = _dealSlotIndices.length;
    final wave = groupCount <= 12 || reps <= 1
        ? slotIndex.clamp(0, reps - 1)
        : ((slotIndex * (reps - 1)) / math.max(1, groupCount - 1)).round();
    final start = reps <= 1 ? 0.0 : 0.46 * wave / (reps - 1);
    return ((_dealMotion.value - start) / 0.54).clamp(0.0, 1.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStartDeal();
  }

  @override
  void didUpdateWidget(covariant CurvedHandSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.matchNumber != oldWidget.matchNumber ||
        widget.sessionId != oldWidget.sessionId ||
        widget.playerView?.playerId != oldWidget.playerView?.playerId) {
      _dealChecked = false;
      _dealMotion.stop();
      _dealSlotIndices = const <int>[];
      _playMotion.stop();
      _outgoingPlay = const [];
      _lastCardPoses.clear();
      _overlayOwnsCollection = false;
      _collection.stop();
      CardFlightOverlay.maybeOf(context)?.cancel();
    }
    if (widget.selectedCardIds.isNotEmpty ||
        widget.playerView?.publicView.isOpeningPlay == false) {
      if (_dealMotion.isAnimating) {
        _dealMotion.stop();
        _dealSlotIndices = const <int>[];
      }
    }
    if (!_dealChecked) {
      _maybeStartDeal();
    }
    _lowerCache = null;
    _upperCache = null;
    if (widget.playerView?.playerId != oldWidget.playerView?.playerId) {
      _orders.clear();
      _hasArranged = false;
      _stopDrag();
    }
    final sorting = widget.sortRequest != oldWidget.sortRequest;
    if (sorting) {
      _stopDrag();
      _orders.remove(widget.grouped);
    }
    _syncManualOrders();
    if (_dragId != null &&
        (widget.grouped != oldWidget.grouped ||
            widget.hand.length != oldWidget.hand.length ||
            !_lowerGroups(widget.selectedCardIds)
                .any((g) => _slotId(g) == _dragId))) {
      _stopDrag();
    }
    if (sorting || widget.grouped != oldWidget.grouped) {
      // In-flight coordinates refer to the old arrangement.
      for (final id in _flights.keys.toList()) {
        _removeFlight(id);
      }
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
    if (recipient != null) {
      _playMotion.stop();
      _outgoingPlay = const [];
      CardFlightOverlay.maybeOf(context)?.cancel();
    } else if (before != null &&
        after != null &&
        oldWidget.sessionId == widget.sessionId &&
        oldWidget.matchNumber == widget.matchNumber &&
        before.playerId == after.playerId &&
        after.publicView.pileCount > before.publicView.pileCount &&
        after.publicView.lastPlayedByPlayerId == after.playerId) {
      final played = oldWidget.hand
          .where((c) => !validIds.contains(c.cardId))
          .take(PlacementTiming.maxCards)
          .toList(growable: false);
      if (played.isNotEmpty) {
        final overlay = CardFlightOverlay.maybeOf(context);
        final handBox = context.findRenderObject() as RenderBox?;
        if (overlay != null && handBox != null && handBox.hasSize) {
          final origins = <LocalPlayCardOrigin>[
            for (final card in played)
              () {
                final cached = _lastCardPoses[card.cardId];
                final localPos = cached?.pos ?? Offset.zero;
                final width = cached?.width ?? 56.0;
                final height = width / CardSpriteAtlas.cardAspectRatio;
                final globalTopLeft = handBox.localToGlobal(localPos);
                return LocalPlayCardOrigin(
                  card: card,
                  globalRect: globalTopLeft & Size(width, height),
                  angle: cached?.angle ?? 0.0,
                );
              }(),
          ];
          overlay.launchLocalPlay(
            origins: origins,
            pileCountAfter: after.publicView.pileCount,
            suppressed: MediaQuery.disableAnimationsOf(context),
          );
        } else if (!MediaQuery.disableAnimationsOf(context)) {
          _outgoingPlay = [
            for (final card in played)
              (
                card: card,
                fromPos: _lastCardPoses[card.cardId]?.pos ?? Offset.zero,
                fromAngle: _lastCardPoses[card.cardId]?.angle ?? 0.0,
                width: _lastCardPoses[card.cardId]?.width ?? 56.0,
              ),
          ];
          _playMotion.forward(from: 0);
        }
      }
    }
    if (recipient != null &&
        recipient == widget.playerView?.playerId &&
        recipient == oldWidget.playerView?.playerId) {
      final held = oldWidget.hand.map((c) => c.cardId).toSet();
      final added = widget.hand.where((c) => !held.contains(c.cardId)).toList();
      if (added.length == oldWidget.playerView!.publicView.pileCount) {
        _unseen.addAll(added.map((c) => c.cardId));
        if (!MediaQuery.disableAnimationsOf(context)) {
          double speedMult = 1.0;
          try {
            final cfg = ProviderScope.containerOf(
              context,
              listen: false,
            ).read(animationLabProvider);
            speedMult =
                cfg.singleDurationMs /
                AnimationLabConfig.defaultSingleDurationMs;
          } on Object {
            speedMult = 1.0;
          }
          _penaltyTriggered = false;
          _incoming = added;
          _collection.start(added.length, speedMultiplier: speedMult);
          final overlay = CardFlightOverlay.maybeOf(context);
          _overlayOwnsCollection =
              overlay?.launchLocalCollection(
                cards: added,
                speedMultiplier: speedMult,
                resolveTargets: () => Map<String, LocalCollectionTarget>.of(
                  _lastCollectionTargets,
                ),
              ) ??
              false;
        } else {
          _overlayOwnsCollection = false;
          GameFeedback.penalty(context);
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
      _overlayOwnsCollection = false;
      CardFlightOverlay.maybeOf(context)?.cancelCollection();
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
    _penaltyShake.dispose();
    _dealMotion.dispose();
    _playMotion.dispose();
    for (final entry in _flights.values) {
      entry.controller.dispose();
    }
    _flights.clear();
    _upperScrollController.dispose();
    _lowerController?.dispose();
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

  double get _lowerScrollOffset => _lowerController?.hasClients == true
      ? _lowerScrollController.offset
      : 0.0;

  void _handleTapRankStack({
    required RankStackGroup group,
    required FanSlot sourceSlot,
    required double viewportWidth,
    required double upperCardWidth,
    required double lowerZoneTop,
    required double upperZoneTop,
  }) {
    _acknowledge(group);
    if (group.unselectedCards.isEmpty) return;
    GameFeedback.select(context);
    final adding = group.unselectedCards;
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
        duration: Duration(milliseconds: adding.length > 1 ? 320 : 210),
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
    GameFeedback.deselect(context);

    final nextSelected = <String>{...widget.selectedCardIds}
      ..remove(card.cardId);
    final nextGroups = _lowerGroups(nextSelected);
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

    final targetGroupIndex = nextGroups.indexWhere((g) => _targets(g, card));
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
    GameFeedback.deselect(context);

    final emptySelection = <String>{};
    final nextGroups = _lowerGroups(emptySelection);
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
      final targetGroupIndex = nextGroups.indexWhere((g) => _targets(g, card));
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

    return AnimatedBuilder(
      animation: _penaltyShake,
      builder: (context, child) {
        final active = _penaltyShake.isAnimating || _penaltyShake.value > 0;
        final t = _penaltyShake.value;
        final dx = active ? math.sin(t * math.pi * 6.0) * (1.0 - t) * 6.0 : 0.0;
        final alpha = active ? (1.0 - t) * 0.55 : 0.0;
        return Transform.translate(
          offset: Offset(dx, 0),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              if (active)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFEF4444)
                              .withValues(alpha: alpha),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = constraints.maxWidth;
          final lowerCardWidth = (viewportWidth / 5.8).clamp(54.0, 74.0);
          final lowerCardHeight =
              lowerCardWidth / CardSpriteAtlas.cardAspectRatio;
          final upperCardWidth = (lowerCardWidth * 0.86).clamp(48.0, 66.0);
          final upperCardHeight =
              upperCardWidth / CardSpriteAtlas.cardAspectRatio;

          final cached = _lowerCache ??= _lowerGroups(widget.selectedCardIds);
          // Drag previews and partial landings mutate the temporary list only.
          final rankGroups = _dragId != null || _collection.isAnimating
              ? cached.toList()
              : cached;
          final lowerLayout = computeFanLayout(
            centerOnDeal:
                _lowerController == null &&
                widget.playerView?.publicView.isOpeningPlay == true,
            count: rankGroups.length,
            viewportWidth: viewportWidth,
            cardWidth: lowerCardWidth,
            baseTop: 30.0,
            arcDrop: 18.0,
            minStep: lowerCardWidth * 0.72,
            scrollOffset: _lowerScrollOffset,
            maxStep: lowerCardWidth * 0.82,
          );

          // Start the viewport at the same offset used for the very first paint.
          _lowerController ??= ScrollController(
            initialScrollOffset: lowerLayout.offset,
          );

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
          final selectedCards = _upperCache ??= orderedSelectedCards(
            widget.hand,
            widget.selectedCardIds,
          );

          final upperZoneTop = 4.0;
          final upperZoneHeight = selectedCards.isEmpty
              ? _emptyUpperHeight
              : upperCardHeight + 18.0;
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

          _lastCardPoses.clear();
          for (var i = 0; i < rankGroups.length; i++) {
            final slot = lowerLayout.slots[i];
            for (final card in rankGroups[i].unselectedCards) {
              _lastCardPoses[card.cardId] = (
                pos: Offset(
                  slot.left - lowerLayout.offset,
                  lowerZoneTop + slot.top,
                ),
                angle: slot.angle,
                width: lowerCardWidth,
              );
            }
          }

          // Leave two card widths beyond either edge for fast swipes.
          bool visible(FanLayout layout, int i, double width) {
            if (layout.slots.length <= 13) return true;
            final x = layout.slots[i].left - layout.offset;
            return x >= -3 * width && x <= viewportWidth + 2 * width;
          }

          return SizedBox(
            height: totalSurfaceHeight,
            width: viewportWidth,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                // Upper selected fan
                if (selectedCards.isNotEmpty || !_hasArranged)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: upperZoneTop,
                    height: upperZoneHeight,
                    child: selectedCards.isEmpty
                        ? const Center(
                            child: Text(
                              'Tap to select · Hold and drag to arrange',
                              style: TextStyle(
                                color: Color(0xFFA1A1AA),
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
                              child: ListenableBuilder(
                                listenable: _upperScrollController,
                                builder: (context, _) {
                                  final liveUpper = computeFanLayout(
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
                                  for (final slot in liveUpper.slots) {
                                    final width = upperCardWidth * slot.scale;
                                    final inset = (upperCardWidth - width) / 2;
                                    _lastCardPoses[selectedCards[slot.index]
                                        .cardId] = (
                                      pos: Offset(
                                        slot.left - liveUpper.offset + inset,
                                        upperZoneTop +
                                            slot.top +
                                            inset /
                                                CardSpriteAtlas.cardAspectRatio,
                                      ),
                                      angle: slot.angle,
                                      width: width,
                                    );
                                  }
                                  return Stack(
                                    clipBehavior: Clip.none,
                                    children: liveUpper.slots
                                        .where(
                                          (slot) => visible(
                                            liveUpper,
                                            slot.index,
                                            upperCardWidth,
                                          ),
                                        )
                                        .map<Widget>((slot) {
                                          final i = slot.index;
                                          final card = selectedCards[i];
                                          final inFlight =
                                              _flights[card.cardId]
                                                  ?.toSelected ??
                                              false;
                                          return AnimatedPositioned(
                                            key: ValueKey<String>(
                                              'upper_${card.cardId}',
                                            ),
                                            duration: _motion(
                                              _upperScrollController,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            left: slot.left,
                                            top: slot.top,
                                            child: AnimatedRotation(
                                              duration: _motion(
                                                _upperScrollController,
                                              ),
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
                                                    onTap: () =>
                                                        _handleTapSelectedCard(
                                                          card: card,
                                                          sourceSlot: slot,
                                                          viewportWidth:
                                                              viewportWidth,
                                                          lowerCardWidth:
                                                              lowerCardWidth,
                                                          lowerZoneTop:
                                                              selectedCards
                                                                      .length ==
                                                                  1
                                                              ? upperZoneTop +
                                                                    _emptyUpperHeight +
                                                                    2
                                                              : lowerZoneTop,
                                                          upperZoneTop:
                                                              upperZoneTop,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        })
                                        .toList(),
                                  );
                                },
                              ),
                            ),
                          ),
                  ),

                // Lower rank-grouped fan + dedicated badge overlay pass
                Positioned(
                  // Keep the horizontal scroll position when the hint disappears.
                  key: const ValueKey('lowerFan'),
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
                            child: ListenableBuilder(
                              listenable: Listenable.merge([
                                _lowerScrollController,
                                _dealMotion,
                              ]),
                              builder: (context, _) {
                                final liveLower = computeFanLayout(
                                  count: rankGroups.length,
                                  viewportWidth: viewportWidth,
                                  cardWidth: lowerCardWidth,
                                  baseTop: 22.0,
                                  arcDrop: 18.0,
                                  minStep: lowerCardWidth * 0.72,
                                  scrollOffset: _lowerScrollOffset,
                                  maxStep: lowerCardWidth * 0.82,
                                );
                                Offset liveCenter(int i) {
                                  final slot = liveLower.slots[i];
                                  return Offset(
                                    slot.left -
                                        liveLower.offset +
                                        lowerCardWidth / 2,
                                    slot.top + lowerCardHeight / 2,
                                  );
                                }

                                List<RankStackGroup> liveGroups = rankGroups;
                                RankStackGroup? lifted;
                                if (_dragId != null) {
                                  final source = rankGroups.indexWhere(
                                    (g) => _slotId(g) == _dragId,
                                  );
                                  if (source >= 0) {
                                    liveGroups = List<RankStackGroup>.of(
                                      rankGroups,
                                    );
                                    var target = 0;
                                    for (
                                      var i = 1;
                                      i < liveGroups.length;
                                      i++
                                    ) {
                                      if ((liveCenter(i).dx - _liftCenter.dx)
                                              .abs() <
                                          (liveCenter(target).dx -
                                                  _liftCenter.dx)
                                              .abs()) {
                                        target = i;
                                      }
                                    }
                                    lifted = liveGroups.removeAt(source);
                                    liveGroups.insert(target, lifted);
                                  }
                                }
                                final lowerIndices = [
                                  for (var i = 0; i < liveGroups.length; i++)
                                    if (visible(liveLower, i, lowerCardWidth) ||
                                        liveGroups[i] == lifted)
                                      i,
                                ];

                                // Record screen-space collection destinations for
                                // every card (clamped to viewport edges when offscreen).
                                final handBox =
                                    this.context.findRenderObject()
                                        as RenderBox?;
                                if (handBox != null && handBox.hasSize) {
                                  _lastCollectionTargets.clear();
                                  for (var i = 0; i < liveGroups.length; i++) {
                                    final slot = liveLower.slots[i];
                                    final rawLeft =
                                        slot.left - liveLower.offset;
                                    final clampedLeft = rawLeft.clamp(
                                      0.0,
                                      math.max(
                                        0.0,
                                        viewportWidth - lowerCardWidth,
                                      ),
                                    );
                                    final isOffscreen =
                                        (rawLeft - clampedLeft).abs() > 0.5;
                                    final localCenter = Offset(
                                      clampedLeft + lowerCardWidth / 2,
                                      lowerZoneTop +
                                          slot.top +
                                          lowerCardHeight / 2,
                                    );
                                    final target = LocalCollectionTarget(
                                      globalCenter: handBox.localToGlobal(
                                        localCenter,
                                      ),
                                      size: Size(
                                        lowerCardWidth * slot.scale,
                                        lowerCardHeight * slot.scale,
                                      ),
                                      angle: slot.angle,
                                      isOffscreen: isOffscreen,
                                    );
                                    for (final c
                                        in liveGroups[i].unselectedCards) {
                                      _lastCollectionTargets[c.cardId] = target;
                                    }
                                    for (final c in _incoming) {
                                      if (_targets(liveGroups[i], c)) {
                                        _lastCollectionTargets[c.cardId] =
                                            target;
                                      }
                                    }
                                  }
                                }

                                void add(int i) => _handleTapRankStack(
                                  group: liveGroups[i],
                                  sourceSlot: liveLower.slots[i],
                                  viewportWidth: viewportWidth,
                                  upperCardWidth: upperCardWidth,
                                  lowerZoneTop: lowerZoneTop,
                                  upperZoneTop: upperZoneTop,
                                );
                                return Stack(
                                  clipBehavior: Clip.none,
                                  children: <Widget>[
                                    // Pass 1: Rank stack cards
                                    for (final i in lowerIndices)
                                      _buildLowerStackCard(
                                        group: liveGroups[i],
                                        waiting: landed(i) == 0,
                                        dealing:
                                            _dealFlightProgress(
                                              i,
                                              liveGroups.length,
                                            ) <
                                            1.0,
                                        highlighted: newCounts[i] > 0,
                                        slot: liveLower.slots[i],
                                        lowerCardWidth: lowerCardWidth,
                                        onTap: () => add(i),
                                        onLift:
                                            liveGroups.length < 2 ||
                                                pending.isNotEmpty
                                            ? null
                                            : () {
                                                if (_dragId != null) return;
                                                GameFeedback.select(context);
                                                setState(() {
                                                  _dragId = _slotId(
                                                    liveGroups[i],
                                                  );
                                                  _liftOrigin = _liftCenter =
                                                      liveCenter(i);
                                                });
                                              },
                                        onMove: (details) => _moveDrag(
                                          details.offsetFromOrigin,
                                          viewportWidth,
                                        ),
                                        onDrop: () => _drop(liveGroups),
                                      ),
                                    // Pass 2: Quantity badges always above cards
                                    for (final i in lowerIndices)
                                      if (landed(i) > 1 &&
                                          _dealFlightProgress(
                                                i,
                                                liveGroups.length,
                                              ) >=
                                              1.0 &&
                                          liveGroups[i] != lifted)
                                        AnimatedPositioned(
                                          key: ValueKey<String>(
                                            'badge_${liveGroups[i].rank.name}',
                                          ),
                                          duration: _motion(
                                            _lowerScrollController,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          left:
                                              liveLower.slots[i].left +
                                              2 +
                                              math.sin(
                                                    liveLower.slots[i].angle,
                                                  ) *
                                                  lowerCardHeight /
                                                  2,
                                          top:
                                              liveLower.slots[i].top -
                                              21 -
                                              math.sin(
                                                    liveLower.slots[i].angle,
                                                  ) *
                                                  lowerCardWidth /
                                                  2,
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
                                              selected:
                                                  liveGroups[i].selected.length,
                                            ),
                                          ),
                                        ),
                                    for (final i in lowerIndices)
                                      if (newCounts[i] > 0 &&
                                          liveGroups[i] != lifted)
                                        Positioned(
                                          key: ValueKey(
                                            'received_${_slotId(liveGroups[i])}',
                                          ),
                                          left: liveLower.slots[i].left,
                                          top:
                                              liveLower.slots[i].top +
                                              lowerCardHeight -
                                              36,
                                          child: _ReceivedBadge(
                                            count: newCounts[i],
                                            onTap: () =>
                                                _acknowledge(liveGroups[i]),
                                          ),
                                        ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                ),

                if (!_overlayOwnsCollection)
                  for (final index in _collection.airborne)
                    _incomingFlight(
                      index,
                      rankGroups,
                      lowerLayout,
                      viewportWidth,
                      lowerCardWidth,
                      lowerZoneTop,
                    ),

                AnimatedBuilder(
                  animation: _playMotion,
                  builder: (context, _) {
                    if (!_playMotion.isAnimating || _outgoingPlay.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    final pileTarget = Offset(
                      viewportWidth / 2 - lowerCardWidth * 0.3,
                      -lowerCardHeight * 0.45,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var k = 0; k < _outgoingPlay.length; k++)
                          () {
                            final item = _outgoingPlay[k];
                            final start = _outgoingPlay.length <= 1
                                ? 0.0
                                : 0.28 * k / (_outgoingPlay.length - 1);
                            final t = ((_playMotion.value - start) / 0.72)
                                .clamp(0.0, 1.0);
                            if (t >= 1.0) return const SizedBox.shrink();
                            final eased = Curves.easeOutCubic.transform(t);
                            final p = CollectionMotion.point(
                              item.fromPos,
                              pileTarget,
                              eased,
                            );
                            final angle = uiLerp(
                              item.fromAngle,
                              k.isEven ? 0.12 : -0.12,
                              eased,
                            );
                            final scale = uiLerp(1.0, 0.58, eased);
                            final cardH =
                                item.width / CardSpriteAtlas.cardAspectRatio;
                            return Positioned(
                              key: ValueKey<String>('play_flight_$k'),
                              left: p.dx,
                              top: p.dy,
                              child: IgnorePointer(
                                child: Transform.rotate(
                                  angle: angle,
                                  child: Transform.scale(
                                    scale: scale,
                                    child: t >= 0.35
                                        ? SizedBox(
                                            width: item.width,
                                            height: cardH,
                                            child: const CardBack(),
                                          )
                                        : PlayingCardWidget(
                                            card: item.card,
                                            width: item.width,
                                            isSelected: true,
                                            liftOnSelect: false,
                                          ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                      ],
                    );
                  },
                ),

                AnimatedBuilder(
                  animation: _dealMotion,
                  builder: (context, _) {
                    if (!_dealMotion.isAnimating ||
                        _dealSlotIndices.isEmpty ||
                        rankGroups.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    final deckOrigin = Offset(
                      viewportWidth / 2 - lowerCardWidth / 2,
                      -lowerCardHeight * 0.35,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var k = 0; k < _dealSlotIndices.length; k++)
                          () {
                            final slotIdx = _dealSlotIndices[k].clamp(
                              0,
                              rankGroups.length - 1,
                            );
                            final t = _dealFlightProgress(
                              slotIdx,
                              rankGroups.length,
                            );
                            if (t >= 1.0) return const SizedBox.shrink();
                            final eased = Curves.easeOutCubic.transform(t);
                            final slot = lowerLayout.slots[slotIdx];
                            final target = Offset(
                              slot.left - lowerLayout.offset,
                              lowerZoneTop + slot.top,
                            );
                            final p = CollectionMotion.point(
                              deckOrigin,
                              target,
                              eased,
                            );
                            final angle = uiLerp(
                              -0.18 + (k.isEven ? 0.08 : -0.08),
                              slot.angle,
                              eased,
                            );
                            final scale = uiLerp(0.62, 1.0, eased);
                            return Positioned(
                              key: ValueKey<String>('deal_flight_$k'),
                              left: p.dx,
                              top: p.dy,
                              child: IgnorePointer(
                                child: Transform.rotate(
                                  angle: angle,
                                  child: Transform.scale(
                                    scale: scale,
                                    child: PlayingCardWidget(
                                      card: rankGroups[slotIdx].representative,
                                      width: lowerCardWidth,
                                      isSelected: false,
                                      liftOnSelect: false,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                      ],
                    );
                  },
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

                if (_dragId != null)
                  for (final lifted in rankGroups.where(
                    (g) => _slotId(g) == _dragId,
                  ))
                    Positioned(
                      key: const ValueKey('liftedCard'),
                      left: (_liftCenter.dx - lowerCardWidth / 2).clamp(
                        0.0,
                        math.max(0.0, viewportWidth - lowerCardWidth),
                      ),
                      top:
                          lowerZoneTop +
                          _liftCenter.dy -
                          lowerCardHeight / 2 -
                          26,
                      child: IgnorePointer(
                        child: Transform.scale(
                          scale: 1.09,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              PlayingCardWidget(
                                card: lifted.representative,
                                width: lowerCardWidth,
                                isSelected: true,
                                liftOnSelect: false,
                              ),
                              if (lifted.count > 1)
                                Positioned(
                                  top: -15,
                                  left: 2,
                                  child: CardQuantityBadge(
                                    count: lifted.count,
                                    selected: lifted.selected.length,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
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
                        lowerZoneTop: upperZoneTop + _emptyUpperHeight + 2,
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
      ),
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
    final target = layout.slots[groups.indexWhere((g) => _targets(g, card))];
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
    bool dealing = false,
    required RankStackGroup group,
    required FanSlot slot,
    required double lowerCardWidth,
    required VoidCallback onTap,
    required VoidCallback? onLift,
    required GestureLongPressMoveUpdateCallback onMove,
    required VoidCallback onDrop,
  }) {
    return AnimatedPositioned(
      key: ValueKey<String>('lower_${_slotId(group)}'),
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
            opacity: (waiting || dealing)
                ? 0
                : _dragId == _slotId(group)
                ? .15
                : group.unselectedCards.isEmpty
                ? 0.35
                : 1,
            child: IgnorePointer(
              ignoring: waiting,
              child: GestureDetector(
                onLongPressStart: onLift == null ? null : (_) => onLift(),
                onLongPressMoveUpdate: onLift == null ? null : onMove,
                onLongPressEnd: onLift == null ? null : (_) => onDrop(),
                onLongPressCancel: () {
                  if (_dragId == _slotId(group)) setState(_stopDrag);
                },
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
                  ),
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
