import 'dart:math' as math;

import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Covers the entire private projection while keeping the hand mounted.
class HandPrivacy extends StatefulWidget {
  const HandPrivacy({
    super.key,
    required this.hidden,
    required this.foreground,
    required this.myTurn,
    required this.child,
  });

  final bool hidden;
  final bool foreground;
  final bool myTurn;
  final Widget child;

  @override
  State<HandPrivacy> createState() => _HandPrivacyState();
}

class _HandPrivacyState extends State<HandPrivacy> with WidgetsBindingObserver {
  int? _pointer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _pointer != null) {
      setState(() => _pointer = null);
    }
  }

  @override
  void didUpdateWidget(HandPrivacy oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.hidden || !widget.foreground) _pointer = null;
    if (widget.hidden &&
        widget.foreground &&
        widget.myTurn &&
        !oldWidget.myTurn) {
      GameFeedback.turn(context);
    }
  }

  void _release(PointerEvent event) {
    if (_pointer == event.pointer) setState(() => _pointer = null);
  }

  @override
  Widget build(BuildContext context) {
    final covered = widget.hidden && _pointer == null;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Never animate outgoing faces. Hide pixels and semantics immediately.
        Offstage(
          offstage: covered,
          child: ExcludeFocus(
            excluding: widget.hidden,
            child: IgnorePointer(ignoring: widget.hidden, child: widget.child),
          ),
        ),
        if (covered)
          ColoredBox(
            color: Colors.black,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 60),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  children: [
                    Text(
                      widget.myTurn ? 'Hand hidden • Your turn' : 'Hand hidden',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const _PrivacyFan(),
                  ],
                ),
              ),
            ),
          ),
        if (widget.hidden)
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Listener(
                onPointerDown: (event) {
                  if (widget.foreground && _pointer == null) {
                    setState(() => _pointer = event.pointer);
                  }
                },
                onPointerUp: _release,
                onPointerCancel: _release,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xff103926),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    covered ? 'Hold to peek' : 'Release to hide',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Fixed six backs conceal rank distribution and selection counts.
class _PrivacyFan extends StatelessWidget {
  const _PrivacyFan();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: math.pi / 2, end: 0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOut,
        builder: (_, angle, _) => SizedBox(
          width: 258,
          height: 120,
          child: Stack(
            children: [
              for (var i = 0; i < 6; i++)
                Positioned(
                  left: 8 + i * 35.0,
                  top: 4 + 2 * math.pow(i - 2.5, 2).toDouble(),
                  child: Transform.rotate(
                    angle: (i - 2.5) * 0.09,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.002)
                        ..rotateY(angle),
                      child: Container(
                        width: 66,
                        height: 94,
                        decoration: BoxDecoration(
                          color: const Color(0xff0a4937),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xffe8dfba),
                            width: 2,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.lock_outline,
                          color: Color(0xffe8dfba),
                          size: 21,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
