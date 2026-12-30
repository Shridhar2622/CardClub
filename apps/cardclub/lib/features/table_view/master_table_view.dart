import 'dart:math' as math;

import 'package:cardclub/features/bluff/card_flight_overlay.dart';
import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart'
    show kCardClubGreen;
import 'package:cardclub/features/table_view/table_art.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Responsive public table view consuming ONLY [BluffPublicView].
class MasterTableView extends StatefulWidget {
  /// Creates a Master Table view.
  const MasterTableView({
    super.key,
    required this.publicView,
    required this.gameLog,
    this.playerNames = const <String, String>{},
    this.compact = false,
    this.showTurn = true,
    this.showChallengeBanner = true,
    this.localPlayerId,
    this.placementConfig = const AnimationLabConfig(),
    this.onRemotePlayLanded,
  });

  /// Public table state (`publicView()`).
  final BluffPublicView publicView;

  /// Human-readable game log (newest first).
  final List<String> gameLog;

  /// Optional display-name lookup keyed by player ID.
  final Map<String, String> playerNames;

  /// Whether rendered inside compact split view.
  final bool compact;

  /// A visible hand already provides turn guidance in split view.
  final bool showTurn;

  /// Whether to show the public challenge summary banner below the table.
  final bool showChallengeBanner;

  /// Optional local player ID used to display `"You declared"`.
  final String? localPlayerId;

  /// Active placement timing configuration (from Animation Lab).
  final AnimationLabConfig placementConfig;

  /// Called once when the first card of a remote play lands on the pile.
  final VoidCallback? onRemotePlayLanded;

  @override
  State<MasterTableView> createState() => _MasterTableState();
}

enum _Action { deal, play, pass, discard, challenge }

class _MasterTableState extends State<MasterTableView>
    with TickerProviderStateMixin {
  BluffPublicView get publicView => widget.publicView;
  List<String> get gameLog => widget.gameLog;
  Map<String, String> get playerNames => widget.playerNames;
  bool get compact => widget.compact;
  final _pile = GlobalKey();
  final _seats = <String, GlobalKey>{};
  CardFlightOverlayState? _overlay;

  late final _motion = CollectionMotion(vsync: this)
    ..addListener(_onMotionTick);
  late final AnimationController _declAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  String? _recipient;
  _Action? _action;
  int _quantity = 0;
  TablePile? _settled;
  bool _initialized = false;
  bool _suppressPlayBacks = false;
  bool _remoteLandedNotified = false;
  bool _waitingForLayout = false;

  void _onMotionTick() {
    if (_action == _Action.play &&
        !_suppressPlayBacks &&
        !_remoteLandedNotified &&
        (_flightTime(0) >= 0.90 ||
            _motion.status == AnimationStatus.completed)) {
      _remoteLandedNotified = true;
      widget.onRemotePlayLanded?.call();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _overlay = CardFlightOverlay.maybeOf(context)?..registerPile(_pile);
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
      _action = null;
    } else if (!_initialized && publicView.isOpeningPlay) {
      _deal();
    }
    _initialized = true;
  }

  void _deal() {
    // Use a fixed decorative count per seat so deal animation never leaks
    // private hand sizes.
    final count = publicView.players.length * 3;
    if (count > 0) _start(_Action.deal, count, 1550);
  }

  void _start(
    _Action action,
    int count,
    int ms, {
    String? seat,
    bool suppressPlayBacks = false,
  }) {
    _action = action;
    _recipient = seat;
    _quantity = count;
    _suppressPlayBacks = suppressPlayBacks;
    _remoteLandedNotified = false;
    _motion.duration = Duration(milliseconds: ms);
    // The screen overlay resolves the destination after this frame's layout.
    // Start both tickers in the same phase, even on a slow first frame.
    _waitingForLayout = suppressPlayBacks && _overlay != null;
    if (_waitingForLayout) {
      _motion.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_waitingForLayout) return;
        _waitingForLayout = false;
        if (_action == _Action.play && _suppressPlayBacks) {
          _motion.forward(from: 0);
        }
      });
      return;
    }
    _motion.forward(from: 0);
  }

  @override
  void didUpdateWidget(MasterTableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (MediaQuery.disableAnimationsOf(context)) return;
    final before = oldWidget.publicView;
    final id = collectionRecipient(before, publicView);
    if (id != null) {
      _action = _Action.challenge;
      _recipient = id;
      _suppressPlayBacks =
          widget.localPlayerId != null &&
          id == widget.localPlayerId &&
          _overlay != null;
      final mult =
          widget.placementConfig.singleDurationMs /
          AnimationLabConfig.defaultSingleDurationMs;
      _motion.start(before.pileCount, speedMultiplier: mult);
      latencyDiagnostics.recordAnimationStartFromState();
    } else if (publicView.isOpeningPlay && !before.isOpeningPlay) {
      _deal();
    } else if (publicView.pileCount > before.pileCount &&
        publicView.lastPlayedByPlayerId != null) {
      final isLocalPlay =
          widget.localPlayerId != null &&
          publicView.lastPlayedByPlayerId == widget.localPlayerId;
      _declAnim.forward(from: 0);
      _start(
        _Action.play,
        publicView.pileCount - before.pileCount,
        isLocalPlay
            ? PlacementTiming.durationMs(
                publicView.pileCount - before.pileCount,
                widget.placementConfig,
              )
            : 560,
        seat: publicView.lastPlayedByPlayerId,
        suppressPlayBacks: isLocalPlay,
      );
      latencyDiagnostics.recordAnimationStartFromState();
    } else if (before.pileCount > 0 && publicView.pileCount == 0) {
      _start(_Action.discard, before.pileCount, 650);
    } else if (publicView.pileCount > 0 &&
        before.currentTurnPlayerId != publicView.currentTurnPlayerId) {
      _start(_Action.pass, 1, 650, seat: before.currentTurnPlayerId);
    }
  }

  @override
  void dispose() {
    _overlay?.unregisterPile(_pile);
    _declAnim.dispose();
    _motion.dispose();
    super.dispose();
  }

  // Share the same timeline between airborne cards and settled layers.
  double _flightTime(int i) {
    if (_action == _Action.play && _suppressPlayBacks) {
      // Excess cards are represented by the last eight visible flights.
      final index = math.max<int>(
        0,
        i - math.max<int>(0, _quantity - PlacementTiming.maxCards),
      );
      return PlacementTiming.progress(
        _motion.value * _motion.duration!.inMilliseconds,
        index,
        _quantity,
        widget.placementConfig,
      );
    }
    final span = _quantity == 1
        ? 0.0
        : _action == _Action.deal
        ? .76
        : .32;
    final delay = span * i / math.max(1, _quantity - 1);
    return (_motion.value - delay) / (1 - span);
  }

  Widget _backs(BuildContext context, Widget? child) {
    if (!_motion.isAnimating) return const SizedBox.shrink();
    final root = this.context.findRenderObject() as RenderBox?;
    final pile = _pile.currentContext?.findRenderObject() as RenderBox?;
    if (root == null || pile == null || !root.hasSize || !pile.hasSize) {
      return const SizedBox.shrink();
    }
    final from = pile.localToGlobal(
      pile.size.center(Offset.zero),
      ancestor: root,
    );
    Offset centerOf(String? id) {
      final seat = _seats[id]?.currentContext?.findRenderObject() as RenderBox?;
      if (seat == null || !seat.hasSize) return from;
      return seat.localToGlobal(seat.size.center(Offset.zero), ancestor: root);
    }

    final to = centerOf(_recipient);
    final action = _action;
    if (action == null) return const SizedBox.shrink();
    if (action == _Action.challenge) {
      final result = publicView.lastChallengeSummary;
      if (result == null) return const SizedBox.shrink();
      final elapsed = _motion.value * _motion.duration!.inMilliseconds;
      if (elapsed < CollectionMotion.revealMs) {
        final announce = elapsed < 700;
        final title = announce
            ? '${_nameOf(result.challengerId)} challenges ${_nameOf(result.challengedPlayerId)}'
            : result.wasBluff
            ? 'Bluff caught'
            : 'Truthful play';
        return ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Transform.scale(
              scale:
                  .9 +
                  .1 *
                      Curves.easeOutBack.transform(
                        ((elapsed - (announce ? 0 : 700)) / 290).clamp(
                          0.0,
                          1.0,
                        ),
                      ),
              child: Container(
                margin: const EdgeInsets.all(8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xff06261f),
                  border: Border.all(color: tableGold),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: tableGold,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (!announce)
                        Text(
                          '${_nameOf(_recipient!)} collects ${result.pileSizeCollected} ${result.pileSizeCollected == 1 ? "card" : "cards"}',
                          style: const TextStyle(color: Colors.white),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
      if (_suppressPlayBacks) {
        // Local recipient's continuous pile-to-hand collection is rendered on
        // the shared CardFlightOverlay; suppress duplicate local-seat backs.
        return const SizedBox.shrink();
      }
      return Stack(
        children: [for (final i in _motion.airborne) _back(i, from, to)],
      );
    }
    if (action == _Action.pass) {
      return Stack(
        children: [
          Positioned(
            left: (to.dx - 32).clamp(0.0, math.max(0.0, root.size.width - 64)),
            top: math.max(0.0, to.dy - 12 - 18 * _motion.value),
            child: Opacity(
              opacity: 1 - math.pow(_motion.value, 4).toDouble(),
              child: Container(
                width: 64,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(5),
                color: tableGold,
                child: const Text(
                  'PASS',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final playing = action == _Action.play;
    if (playing && _suppressPlayBacks) return const SizedBox.shrink();
    final discarding = action == _Action.discard;
    final pileScale =
        (pile.localToGlobal(
                  pile.size.center(Offset.zero) + const Offset(1, 0),
                  ancestor: root,
                ) -
                from)
            .distance;
    final cards = <Widget>[];
    for (var i = 0; i < _quantity; i++) {
      final t = _flightTime(i);
      if (t < 0) break;
      if (t >= 1) continue;
      final pose = pilePose(
        playing
            ? publicView.pileCount - _quantity + i
            : discarding
            ? _quantity - 1 - i
            : 0,
      );
      final resting = from + pose.offset * pileScale;
      final target = switch (action) {
        _Action.deal => centerOf(
          publicView.players[i % publicView.players.length].playerId,
        ),
        _Action.discard => Offset(root.size.width + 45, from.dy + 35),
        _ => resting,
      };
      final p = CollectionMotion.point(playing ? to : resting, target, t);
      final lift = playing
          ? math.sin(math.pi * ((t - .77) / .23).clamp(0.0, 1.0))
          : 0.0;
      final scale = playing
          ? (.5 + .5 * Curves.easeOut.transform(t) - .055 * lift) * pileScale
          : discarding
          ? pileScale * (1 - .4 * t)
          : .65 - .4 * t;
      cards.add(
        Positioned(
          key: ValueKey('${action.name}_$i'),
          left: p.dx - 38,
          top: p.dy - 41 - lift * 1.8,
          child: Transform.rotate(
            angle: pose.angle + (discarding ? t : 1 - t) * .25,
            child: Transform.scale(
              scale: scale,
              child: const TableFan(count: 1, pile: true),
            ),
          ),
        ),
      );
    }
    return Stack(children: cards);
  }

  Widget _back(int i, Offset from, Offset to) {
    final t = _motion.progress(i);
    final p = CollectionMotion.point(from, to, t);
    return Positioned(
      key: ValueKey('collectionBack_$i'),
      left: p.dx - 38,
      top: p.dy - 41,
      child: Transform.scale(
        scale: 0.85 - 0.6 * t,
        child: const TableFan(count: 1, pile: true),
      ),
    );
  }

  String _nameOf(String id) => playerNames[id] ?? id;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ColoredBox(
          color: const Color(0xff061915),
          child: LayoutBuilder(
            builder: (context, box) {
              final height = box.hasBoundedHeight ? box.maxHeight : 0.0;
              final boardHeight = math.max(320.0, height - 108);
              final width = box.maxWidth;
              final positions = compact
                  ? null
                  : _seatPositions(Size(width, boardHeight));
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (positions == null)
                      _felt(
                        false,
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: _rows(width - 20),
                        ),
                      )
                    else
                      _felt(
                        true,
                        SizedBox(
                          height: boardHeight,
                          child: Stack(
                            children: [
                              Center(
                                child: SizedBox(
                                  width: 102,
                                  height: 138,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _centerPile(),
                                  ),
                                ),
                              ),
                              for (var i = 0; i < positions.length; i++)
                                Positioned.fromRect(
                                  rect: positions[i],
                                  child: _seat(i, false),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (!compact && widget.showTurn)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: _buildTurnBanner(compact: false),
                      ),
                    if (widget.showChallengeBanner &&
                        publicView.lastChallengeSummary != null &&
                        !(_motion.isAnimating && _action == _Action.challenge))
                      _buildChallengeBanner(publicView.lastChallengeSummary!),
                    if (!compact) _buildGameLogPanel(),
                  ],
                ),
              );
            },
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(animation: _motion, builder: _backs),
            ),
          ),
        ),
      ],
    );
  }

  Widget _felt(bool oval, Widget child) => Stack(
    children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: CustomPaint(painter: TableFelt(oval: oval)),
        ),
      ),
      child,
    ],
  );

  // Fall back to wrapping rows when either the pile or another seat
  // would intersect a seat. No fixed player limit.
  List<Rect>? _seatPositions(Size size) {
    final players = publicView.players.length;
    final center = size.center(Offset.zero);
    final pile = Rect.fromCenter(center: center, width: 110, height: 146);
    final seats = <Rect>[];
    final width = (size.width * .22).clamp(96.0, 144.0);
    const height = 80.0;
    for (var i = 0; i < players; i++) {
      final angle = math.pi / 2 + 2 * math.pi * i / players;
      final point =
          center +
          Offset(
            (center.dx - width / 2 - 6) * math.cos(angle),
            (center.dy - height / 2 - 6) * math.sin(angle),
          );
      final rect = Rect.fromCenter(center: point, width: width, height: height);
      if (rect.left < 0 ||
          rect.right > size.width ||
          rect.overlaps(pile) ||
          seats.any(rect.inflate(5).overlaps)) {
        return null;
      }
      seats.add(rect);
    }
    return seats;
  }

  Widget _rows(double width) {
    final columns = math.max(1, (width / 100).floor());
    final seatWidth = math.min(152.0, (width - (columns - 1) * 6) / columns);
    return Column(
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < publicView.players.length; i++)
              SizedBox(
                width: seatWidth,
                height: compact ? 38 : 80,
                child: _seat(i, compact),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _buildPileAndDeclaration(compact: true),
        if (compact && widget.showTurn) ...[
          const SizedBox(height: 4),
          _buildTurnBanner(compact: true),
        ],
      ],
    );
  }

  Widget _pileCards() => KeyedSubtree(
    key: _pile,
    child: AnimatedBuilder(
      animation: _motion,
      builder: (_, _) {
        var count = publicView.pileCount;
        if ((_motion.isAnimating || _waitingForLayout) &&
            (_action == _Action.play || _action == _Action.discard)) {
          final playing = _action == _Action.play;
          count = playing ? count - _quantity : _quantity;
          for (var i = 0; i < _quantity; i++) {
            if (_flightTime(i) < (playing ? 1 : 0)) break;
            count += playing ? 1 : -1;
          }
        }
        if (_settled?.count != count) {
          _settled = TablePile(key: const ValueKey('tablePile'), count: count);
        }
        return _settled!;
      },
    ),
  );

  Widget _centerPile() => _buildPileAndDeclaration(compact: false);

  Widget _seat(int i, bool small) {
    final player = publicView.players[i];
    final id = player.playerId;
    final name = _nameOf(id);
    final active =
        (publicView.winnerPlayerId ?? publicView.currentTurnPlayerId) == id;
    const colors = [
      0xff854834,
      0xff354d85,
      0xff805482,
      0xff23665b,
      0xff78592c,
      0xff425d74,
    ];
    final avatar = CircleAvatar(
      radius: small ? 11 : 15,
      backgroundColor: Color(colors[i % colors.length]),
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
        style: TextStyle(
          fontSize: small ? 11 : 14,
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final label = DefaultTextStyle(
      style: TextStyle(
        color: active ? kCardClubGreen : Colors.white,
        fontSize: small ? 12 : 15,
        fontWeight: FontWeight.w600,
      ),
      child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    final seat = AnimatedContainer(
      key: _seats.putIfAbsent(id, () => GlobalKey()),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 210),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF0A2414) : const Color(0xf0082925),
        borderRadius: BorderRadius.circular(small ? 20 : 16),
        border: Border.all(
          color: active ? kCardClubGreen : Colors.white24,
          width: active ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: active
                ? kCardClubGreen.withValues(alpha: 0.35)
                : Colors.black26,
            blurRadius: active ? 12 : 4,
            spreadRadius: active ? 1 : 0,
          ),
        ],
      ),
      child: Tooltip(
        message: name,
        child: small
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  avatar,
                  const SizedBox(width: 4),
                  Flexible(child: label),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        avatar,
                        if (publicView.winnerPlayerId != id) ...[
                          const SizedBox(width: 6),
                          const TableFan(count: 3),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  Flexible(child: label),
                ],
              ),
      ),
    );

    final description = name;
    return Semantics(
      key: ValueKey('seat_$id'),
      selected: active,
      label: description,
      excludeSemantics: true,
      child: seat,
    );
  }

  Widget _buildPileAndDeclaration({required bool compact}) {
    final declared = publicView.declaredRank;
    final lastPlayerId = publicView.lastPlayedByPlayerId;
    final hasDeclaration =
        publicView.pileCount > 0 &&
        declared != null &&
        lastPlayerId != null &&
        publicView.lastPlayCount > 0;

    final Widget declarationContent;
    if (hasDeclaration) {
      final actor = lastPlayerId == widget.localPlayerId
          ? 'You'
          : _nameOf(lastPlayerId);
      final shortRank = rankShortLabel(declared);
      final qty = publicView.lastPlayCount;
      final readable = rankClaim(declared, qty);
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final column = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '$actor declared',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$qty × $shortRank',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: kCardClubGreen,
              fontSize: compact ? 20 : 24,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            readable,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      );
      declarationContent = reduceMotion
          ? column
          : FadeTransition(
              opacity: CurvedAnimation(
                parent: _declAnim,
                curve: Curves.easeOut,
              ),
              child: SlideTransition(
                position:
                    Tween<Offset>(
                      begin: const Offset(0, 0.12),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(parent: _declAnim, curve: Curves.easeOut),
                    ),
                child: column,
              ),
            );
    } else {
      declarationContent = const Text(
        'No cards played',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: Colors.white54, fontSize: 13),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _pileCards(),
            const SizedBox(height: 4),
            Text(
              'Pile: ${publicView.pileCount}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
        SizedBox(width: compact ? 14 : 18),
        Flexible(child: declarationContent),
      ],
    );
  }

  Widget _buildTurnBanner({required bool compact}) {
    final String text;
    if (publicView.winnerPlayerId != null) {
      text = '${_nameOf(publicView.winnerPlayerId!)} Wins!';
    } else if (publicView.isOpeningPlay) {
      text = 'Anyone can start';
    } else {
      text = "${_nameOf(publicView.currentTurnPlayerId!)}'s turn";
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 7 : 11),
      decoration: BoxDecoration(
        color: const Color(0xFF092C25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tableGold),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          color: tableGold,
          fontWeight: FontWeight.w700,
          fontSize: compact ? 13 : 15,
        ),
      ),
    );
  }

  Widget _buildChallengeBanner(BluffChallengeSummary summary) {
    final challenger = _nameOf(summary.challengerId);
    final challenged = _nameOf(summary.challengedPlayerId);
    final recipient = summary.wasBluff ? challenged : challenger;
    final count = summary.pileSizeCollected;
    final result = summary.wasBluff
        ? '$challenger caught $challenged bluffing'
        : '$challenged told the truth';
    final text =
        '$result · $recipient took $count ${count == 1 ? "card" : "cards"}';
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
        color: const Color(0xFF061915),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF16362E)),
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
                    color: entry.key == 0 ? tableGold : Colors.white60,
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
