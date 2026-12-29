import 'dart:async';

import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';

/// Opt-in latency diagnostics screen with Copy Report for PC-free sharing.
class LatencyDiagnosticsScreen extends ConsumerStatefulWidget {
  /// Creates the latency diagnostics screen.
  const LatencyDiagnosticsScreen({
    super.key,
    this.roleOverride,
    this.playerCountOverride,
  });

  /// Optional role override for offline bot matches.
  final String? roleOverride;

  /// Optional player count override for offline bot matches.
  final int? playerCountOverride;

  @override
  ConsumerState<LatencyDiagnosticsScreen> createState() =>
      _LatencyDiagnosticsScreenState();
}

class _LatencyDiagnosticsScreenState
    extends ConsumerState<LatencyDiagnosticsScreen> {
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    latencyDiagnostics.setInDiagnosticsScreen(true);
  }

  @override
  void dispose() {
    latencyDiagnostics.setInDiagnosticsScreen(false);
    super.dispose();
  }

  Future<void> _runPingProbe() async {
    if (_probing) return;
    setState(() => _probing = true);
    await ref.read(sessionControllerProvider.notifier).runPingProbe();
    if (mounted) setState(() => _probing = false);
  }

  Future<void> _copyReport(String report) async {
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sanitized latency report copied to clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final role = widget.roleOverride ?? (session.isHost ? 'Host' : 'Guest');
    final playerCount =
        widget.playerCountOverride ??
        (session.snapshot?.lobby?.players.length ?? 0);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Latency Diagnostics'),
      ),
      body: ListenableBuilder(
        listenable: latencyDiagnostics,
        builder: (context, _) {
          final ping = latencyDiagnostics.appPingRttMs.summarize();
          final report = latencyDiagnostics.buildSanitizedReport(
            role: role,
            playerCount: playerCount,
          );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Material(
                color: const Color(0xFF121212),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFF292929)),
                ),
                child: SwitchListTile(
                  title: const Text(
                    'Enable Latency Diagnostics',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Off by default. No private cards, names, IPs, or tokens are logged.',
                    style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 12),
                  ),
                  value: latencyDiagnostics.enabled,
                  activeThumbColor: kCardClubGreen,
                  onChanged: latencyDiagnostics.setEnabled,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ElevatedButton.icon(
                    onPressed: (latencyDiagnostics.enabled && !_probing)
                        ? _runPingProbe
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kCardClubGreen,
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.network_ping, size: 18),
                    label: Text(_probing ? 'Probing...' : 'Run 20x Ping Probe'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => unawaited(_copyReport(report)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF292929)),
                    ),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy Report'),
                  ),
                  OutlinedButton(
                    onPressed: latencyDiagnostics.reset,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFA1A1AA),
                      side: const BorderSide(color: Color(0xFF292929)),
                    ),
                    child: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Material(
                color: const Color(0xFF121212),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFF292929)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Expanded(
                            child: Text(
                              'Rendering Performance',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () =>
                                latencyDiagnostics.setRenderingEnabled(
                                  !latencyDiagnostics.renderingEnabled,
                                ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  latencyDiagnostics.renderingEnabled
                                  ? const Color(0xFFF87171)
                                  : kCardClubGreen,
                              foregroundColor: Colors.black,
                            ),
                            child: Text(
                              latencyDiagnostics.renderingEnabled
                                  ? 'Stop'
                                  : 'Start',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${latencyDiagnostics.refreshRateHz.toStringAsFixed(0)} Hz • '
                        'Budget ${latencyDiagnostics.frameBudgetMs.toStringAsFixed(2)} ms • '
                        'Full: ${latencyDiagnostics.renderFrameCount} frames '
                        '(${latencyDiagnostics.overBudgetPercent.toStringAsFixed(1)}% over)',
                        style: const TextStyle(
                          color: Color(0xFFA1A1AA),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _row(
                        'Render Build (last 512)',
                        latencyDiagnostics.renderBuildMs.summarize(),
                      ),
                      _row(
                        'Render Raster (last 512)',
                        latencyDiagnostics.renderRasterMs.summarize(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _section('Network (Measured vs Estimated)', <Widget>[
                _row(
                  session.isHost
                      ? 'App Ping RTT (Host Loopback)'
                      : 'App Ping RTT (Guest WebSocket)',
                  ping,
                ),
                if (!session.isHost)
                  _estHalfRow('Est. One-Way (Guest RTT/2)', ping),
              ]),
              _section('Action -> Exact Ack Confirmation', <Widget>[
                _row(
                  'Play Confirm',
                  latencyDiagnostics.playConfirmMs.summarize(),
                ),
                _row(
                  'Pass Confirm',
                  latencyDiagnostics.passConfirmMs.summarize(),
                ),
                _row(
                  'Challenge Confirm',
                  latencyDiagnostics.challengeConfirmMs.summarize(),
                ),
              ]),
              _section('Host Authority', <Widget>[
                _row(
                  'Host Validation (apply)',
                  latencyDiagnostics.hostValidationMs.summarize(),
                ),
                _row(
                  'Host Loopback Enqueue',
                  latencyDiagnostics.hostLoopbackBroadcastMs.summarize(),
                ),
                _row(
                  'Host WebSocket Enqueue',
                  latencyDiagnostics.hostWebSocketBroadcastMs.summarize(),
                ),
              ]),
              _section('Guest Decode & Flutter UI / FrameTiming', <Widget>[
                _row(
                  'Guest JSON Decode',
                  latencyDiagnostics.guestDecodeMs.summarize(),
                ),
                _row(
                  'UI State -> PostFrame',
                  latencyDiagnostics.uiPropagationMs.summarize(),
                ),
                _row(
                  'Frame Build (FrameTiming)',
                  latencyDiagnostics.frameBuildMs.summarize(),
                ),
                _row(
                  'Frame Raster (FrameTiming)',
                  latencyDiagnostics.frameRasterMs.summarize(),
                ),
                _row(
                  'Anim Start Delay',
                  latencyDiagnostics.animStartDelayMs.summarize(),
                ),
              ]),
              _section('Payload Sizes (UTF-8 Bytes)', <Widget>[
                _bytesRow(
                  'Action: Play',
                  latencyDiagnostics.playBytes.summarize(),
                ),
                _bytesRow(
                  'Action: Pass',
                  latencyDiagnostics.passBytes.summarize(),
                ),
                _bytesRow(
                  'Action: Challenge',
                  latencyDiagnostics.challengeBytes.summarize(),
                ),
                _bytesRow(
                  'State Update (Guest)',
                  latencyDiagnostics.stateUpdateBytes.summarize(),
                ),
              ]),
            ],
          );
        },
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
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
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, LatencySummary s) {
    final text = s.count == 0
        ? 'n=0'
        : 'n=${s.count} | p50=${s.p50.toStringAsFixed(2)} | p95=${s.p95.toStringAsFixed(2)} | max=${s.max.toStringAsFixed(2)} ms';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          Expanded(
            flex: 6,
            child: Text(
              text,
              textAlign: TextAlign.right,
              style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _estHalfRow(String label, LatencySummary s) {
    final text = s.count == 0
        ? 'n=0'
        : 'n=${s.count} | p50=${(s.p50 / 2).toStringAsFixed(2)} | p95=${(s.p95 / 2).toStringAsFixed(2)} | max=${(s.max / 2).toStringAsFixed(2)} ms';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
          Expanded(
            flex: 6,
            child: Text(
              text,
              textAlign: TextAlign.right,
              style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bytesRow(String label, LatencySummary s) {
    final text = s.count == 0
        ? 'n=0'
        : 'n=${s.count} | p50=${s.p50.toStringAsFixed(0)} | p95=${s.p95.toStringAsFixed(0)} | max=${s.max.toStringAsFixed(0)} B';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          Expanded(
            flex: 6,
            child: Text(
              text,
              textAlign: TextAlign.right,
              style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
