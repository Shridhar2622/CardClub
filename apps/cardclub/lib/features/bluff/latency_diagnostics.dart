import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';

/// Opt-in, bounded-memory latency diagnostics store implementing [LatencySink].
///
/// Disabled by default (`enabled == false`), registering zero frame callbacks
/// and zero background probes until explicitly turned on by the user.
class LatencyDiagnosticsStore extends ChangeNotifier implements LatencySink {
  bool _enabled = false;
  bool _renderingEnabled = false;
  bool _inActiveGameplay = false;
  bool _inDiagnosticsScreen = false;
  bool _timingsRegistered = false;
  bool _awaitingGameplayFrame = false;
  final Stopwatch _uiClock = Stopwatch();
  final Stopwatch _measureClock = Stopwatch();
  final Stopwatch _renderClock = Stopwatch();
  int? _lastStateEmitUs;
  String? _sessionId;
  String? _role;
  int? _matchNumber;
  String? _renderContextKey;
  int _generation = 0;
  int _matchDurationMs = 0;
  int _actionTimeouts = 0;
  int _pingTimeouts = 0;
  int _renderFrameCount = 0;
  int _overBudgetFrameCount = 0;
  double? _refreshRateOverride;

  /// Opt-in rendering FrameTiming series (independent of network actions).
  final RollingLatencySeries renderBuildMs = RollingLatencySeries(
    capacity: 512,
  );
  final RollingLatencySeries renderRasterMs = RollingLatencySeries(
    capacity: 512,
  );

  bool get renderingEnabled => _renderingEnabled;
  bool get timingsRegistered => _timingsRegistered;
  int get renderFrameCount => _renderFrameCount;
  int get overBudgetFrameCount => _overBudgetFrameCount;
  int get renderDurationMs => _renderClock.elapsedMilliseconds;

  /// Display refresh rate in Hz (60/90/120 Hz where reported, 60 Hz fallback).
  double get refreshRateHz {
    final override = _refreshRateOverride;
    if (override != null && override > 0) return override;
    final displays = SchedulerBinding.instance.platformDispatcher.displays;
    if (displays.isNotEmpty && displays.first.refreshRate > 0) {
      return displays.first.refreshRate;
    }
    return 60.0;
  }

  /// Frame budget in milliseconds derived from [refreshRateHz].
  double get frameBudgetMs => 1000.0 / refreshRateHz;

  /// Percentage of recorded rendering frames exceeding [frameBudgetMs].
  double get overBudgetPercent => _renderFrameCount == 0
      ? 0.0
      : (_overBudgetFrameCount * 100.0) / _renderFrameCount;

  /// Overrides display refresh rate for deterministic unit testing.
  void setRefreshRateForTesting(double? hz) {
    _refreshRateOverride = hz;
  }

  int get matchDurationMs => _matchDurationMs;
  int get measurementDurationMs => _measureClock.elapsedMilliseconds;
  int get actionTimeouts => _actionTimeouts;
  int get pingTimeouts => _pingTimeouts;
  int? get activeMatchNumber => _matchNumber;
  int get totalSamples =>
      playConfirmMs.summarize().count +
      passConfirmMs.summarize().count +
      challengeConfirmMs.summarize().count +
      hostValidationMs.summarize().count +
      hostLoopbackBroadcastMs.summarize().count +
      hostWebSocketBroadcastMs.summarize().count +
      appPingRttMs.summarize().count +
      guestDecodeMs.summarize().count +
      uiPropagationMs.summarize().count +
      frameBuildMs.summarize().count +
      frameRasterMs.summarize().count +
      animStartDelayMs.summarize().count +
      playBytes.summarize().count +
      passBytes.summarize().count +
      challengeBytes.summarize().count +
      stateUpdateBytes.summarize().count;

  /// Action confirmation series separated by action type.
  final RollingLatencySeries playConfirmMs = RollingLatencySeries();
  final RollingLatencySeries passConfirmMs = RollingLatencySeries();
  final RollingLatencySeries challengeConfirmMs = RollingLatencySeries();

  /// Outgoing payload bytes separated by action type.
  final RollingLatencySeries playBytes = RollingLatencySeries();
  final RollingLatencySeries passBytes = RollingLatencySeries();
  final RollingLatencySeries challengeBytes = RollingLatencySeries();

  /// Host-side validation & broadcast enqueue series.
  final RollingLatencySeries hostValidationMs = RollingLatencySeries();
  final RollingLatencySeries hostLoopbackBroadcastMs = RollingLatencySeries();
  final RollingLatencySeries hostWebSocketBroadcastMs = RollingLatencySeries();

  /// Guest-side network RTT, decode, and incoming payload bytes.
  final RollingLatencySeries appPingRttMs = RollingLatencySeries();
  final RollingLatencySeries guestDecodeMs = RollingLatencySeries();
  final RollingLatencySeries stateUpdateBytes = RollingLatencySeries();

  /// Flutter UI propagation, FrameTiming, and animation start delay.
  final RollingLatencySeries uiPropagationMs = RollingLatencySeries();
  final RollingLatencySeries frameBuildMs = RollingLatencySeries();
  final RollingLatencySeries frameRasterMs = RollingLatencySeries();
  final RollingLatencySeries animStartDelayMs = RollingLatencySeries();

  @override
  bool get enabled => _enabled;

  void _syncTimingsCallback() {
    final activeRender =
        _renderingEnabled && _inActiveGameplay && !_inDiagnosticsScreen;
    if (activeRender) {
      _renderClock.start();
    } else {
      _renderClock.stop();
    }
    final needTimings = _enabled || activeRender;
    if (needTimings && !_timingsRegistered) {
      SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
      _timingsRegistered = true;
    } else if (!needTimings && _timingsRegistered) {
      SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
      _timingsRegistered = false;
    }
  }

  /// Enables or disables network/action diagnostics collection.
  void setEnabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (value) {
      _uiClock.start();
      _measureClock.start();
    } else {
      _uiClock.stop();
      if (!_renderingEnabled) _measureClock.stop();
      _lastStateEmitUs = null;
      _awaitingGameplayFrame = false;
    }
    _syncTimingsCallback();
    notifyListeners();
  }

  /// Starts or stops opt-in rendering FrameTiming collection.
  /// Starting a new recording clears any prior rendering samples.
  void setRenderingEnabled(bool value) {
    if (_renderingEnabled == value) return;
    _renderingEnabled = value;
    if (value) {
      _clearRenderSamples();
      _measureClock.start();
    } else if (!_enabled) {
      _measureClock.stop();
    }
    _syncTimingsCallback();
    notifyListeners();
  }

  /// Tracks whether an active gameplay screen is mounted.
  void setInActiveGameplay(bool value) {
    if (_inActiveGameplay == value) return;
    _inActiveGameplay = value;
    _syncTimingsCallback();
  }

  /// Tracks whether the diagnostics screen itself is currently visible.
  void setInDiagnosticsScreen(bool value) {
    if (_inDiagnosticsScreen == value) return;
    _inDiagnosticsScreen = value;
    _syncTimingsCallback();
  }

  /// Isolates rendering diagnostics between offline matches and multiplayer.
  void onRenderSessionContext(String contextKey) {
    if (contextKey.isEmpty || contextKey == _renderContextKey) return;
    _renderContextKey = contextKey;
    _clearRenderSamples();
    notifyListeners();
  }

  void _clearRenderSamples() {
    renderBuildMs.clear();
    renderRasterMs.clear();
    _renderFrameCount = 0;
    _overBudgetFrameCount = 0;
    _renderClock.reset();
    if (_renderingEnabled && _inActiveGameplay && !_inDiagnosticsScreen) {
      _renderClock.start();
    }
  }

  void _clearSamples() {
    playConfirmMs.clear();
    passConfirmMs.clear();
    challengeConfirmMs.clear();
    playBytes.clear();
    passBytes.clear();
    challengeBytes.clear();
    hostValidationMs.clear();
    hostLoopbackBroadcastMs.clear();
    hostWebSocketBroadcastMs.clear();
    appPingRttMs.clear();
    guestDecodeMs.clear();
    stateUpdateBytes.clear();
    uiPropagationMs.clear();
    frameBuildMs.clear();
    frameRasterMs.clear();
    animStartDelayMs.clear();
    _clearRenderSamples();
    _lastStateEmitUs = null;
    _awaitingGameplayFrame = false;
    _actionTimeouts = 0;
    _pingTimeouts = 0;
    _generation++;
    _measureClock.reset();
    if (_enabled || _renderingEnabled) _measureClock.start();
  }

  /// Clears all recorded samples without altering the current match identity.
  void reset() {
    _clearSamples();
    notifyListeners();
  }

  @override
  void onMatchContext({
    required String sessionId,
    required bool isHost,
    int? matchNumber,
  }) {
    if (sessionId.isEmpty) return;
    final role = isHost ? 'Host' : 'Guest';
    if (matchNumber == null) {
      if (_sessionId != sessionId || _role != role) {
        _sessionId = sessionId;
        _role = role;
        _matchNumber = null;
        _renderContextKey = 'mp:$sessionId:$role:0';
        _matchDurationMs = 0;
        _clearSamples();
        notifyListeners();
      }
      return;
    }
    if (_sessionId == sessionId &&
        _role == role &&
        _matchNumber != null &&
        matchNumber < _matchNumber!) {
      return;
    }
    if (_sessionId != sessionId ||
        _role != role ||
        _matchNumber != matchNumber) {
      _sessionId = sessionId;
      _role = role;
      _matchNumber = matchNumber;
      _renderContextKey = 'mp:$sessionId:$role:$matchNumber';
      _matchDurationMs = 0;
      _clearSamples();
      notifyListeners();
    }
  }

  /// Updates the authoritative elapsed match duration in milliseconds.
  void updateMatchDurationMs(int? durationMs) {
    if (durationMs == null || durationMs < 0) return;
    _matchDurationMs = durationMs;
  }

  @override
  void recordActionTimeout() {
    if (!_enabled) return;
    _actionTimeouts++;
    notifyListeners();
  }

  @override
  void recordPingTimeout() {
    if (!_enabled) return;
    _pingTimeouts++;
    notifyListeners();
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (_enabled && _awaitingGameplayFrame) {
      final gen = _generation;
      _awaitingGameplayFrame = false;
      if (gen == _generation) {
        for (final t in timings) {
          frameBuildMs.add(t.buildDuration.inMicroseconds / 1000.0);
          frameRasterMs.add(t.rasterDuration.inMicroseconds / 1000.0);
        }
      }
    }
    if (_renderingEnabled && _inActiveGameplay && !_inDiagnosticsScreen) {
      recordRenderTimings(timings);
    }
  }

  /// Records [FrameTiming] samples into the rendering performance series.
  void recordRenderTimings(List<FrameTiming> timings) {
    if (!_renderingEnabled) return;
    final budgetUs = (1000000.0 / refreshRateHz).round();
    for (final t in timings) {
      final buildUs = t.buildDuration.inMicroseconds;
      final rasterUs = t.rasterDuration.inMicroseconds;
      renderBuildMs.add(buildUs / 1000.0);
      renderRasterMs.add(rasterUs / 1000.0);
      _renderFrameCount++;
      if (buildUs > budgetUs || rasterUs > budgetUs) {
        _overBudgetFrameCount++;
      }
    }
  }

  /// Marks the monotonic timestamp when a new `state_update` enters the UI layer.
  void markStateEmittedToUi() {
    if (!_enabled) return;
    _lastStateEmitUs = _uiClock.elapsedMicroseconds;
    _awaitingGameplayFrame = true;
  }

  /// Marks when the post-frame callback completes after a `state_update`.
  void markUiPostFrame() {
    if (!_enabled) return;
    final start = _lastStateEmitUs;
    if (start == null) return;
    _lastStateEmitUs = null;
    uiPropagationMs.add((_uiClock.elapsedMicroseconds - start) / 1000.0);
    notifyListeners();
  }

  /// Records animation start delay from `state_update` UI emission.
  void recordAnimationStartFromState() {
    if (!_enabled) return;
    final start = _lastStateEmitUs;
    if (start == null) return;
    animStartDelayMs.add((_uiClock.elapsedMicroseconds - start) / 1000.0);
    notifyListeners();
  }

  @override
  void recordHostValidationUs(int microseconds) {
    if (!_enabled) return;
    hostValidationMs.add(microseconds / 1000.0);
    notifyListeners();
  }

  @override
  void recordHostBroadcastUs(
    int microseconds, {
    required bool isLoopback,
    int? payloadBytes,
  }) {
    if (!_enabled) return;
    if (isLoopback) {
      hostLoopbackBroadcastMs.add(microseconds / 1000.0);
    } else {
      hostWebSocketBroadcastMs.add(microseconds / 1000.0);
    }
    notifyListeners();
  }

  @override
  void recordAppPingRttUs(int microseconds) {
    if (!_enabled) return;
    appPingRttMs.add(microseconds / 1000.0);
    notifyListeners();
  }

  @override
  void recordGuestDecodeUs(int microseconds, {int? payloadBytes}) {
    if (!_enabled) return;
    guestDecodeMs.add(microseconds / 1000.0);
    if (payloadBytes != null) {
      stateUpdateBytes.add(payloadBytes.toDouble());
    }
    notifyListeners();
  }

  @override
  void recordActionConfirmedUs(
    String actionType,
    int microseconds, {
    int? stateVersion,
  }) {
    if (!_enabled) return;
    final ms = microseconds / 1000.0;
    switch (actionType) {
      case 'play_cards':
        playConfirmMs.add(ms);
      case 'pass':
        passConfirmMs.add(ms);
      case 'challenge':
        challengeConfirmMs.add(ms);
    }
    notifyListeners();
  }

  @override
  void recordOutgoingActionBytes(String actionType, int bytes) {
    if (!_enabled) return;
    final b = bytes.toDouble();
    switch (actionType) {
      case 'play_cards':
        playBytes.add(b);
      case 'pass':
        passBytes.add(b);
      case 'challenge':
        challengeBytes.add(b);
    }
    notifyListeners();
  }

  /// Generates a sanitized, shareable report containing zero private card data,
  /// player names, IP addresses, or session tokens.
  String buildSanitizedReport({
    required String role,
    required int playerCount,
  }) {
    final ping = appPingRttMs.summarize();
    final isHostRole = role == 'Host';
    final pingLabel = isHostRole
        ? 'App Ping RTT (Host Loopback — not network)'
        : 'App Ping RTT (Guest WebSocket)';
    final buf = StringBuffer()
      ..writeln('CardClub Latency Report (LAT.1)')
      ..writeln(
        'Role: $role | Players: $playerCount | Match: ${_matchNumber ?? "-"}',
      )
      ..writeln(
        'Match Duration: ${_fmtDuration(_matchDurationMs)} | '
        'Measurement Duration: ${_fmtDuration(_measureClock.elapsedMilliseconds)}',
      )
      ..writeln(
        'Total Samples: $totalSamples | '
        'Timeouts: action=$_actionTimeouts, ping=$_pingTimeouts',
      )
      ..writeln(
        'Note: Local durations use monotonic clocks; cross-device clocks are never subtracted.',
      )
      ..writeln()
      ..writeln('[Network (Measured vs Estimated)]')
      ..writeln(_fmtMs(pingLabel, ping))
      ..writeln(
        isHostRole
            ? 'Est. One-Way: N/A (Host Loopback)'
            : (ping.count == 0
                  ? 'Est. One-Way (Guest WebSocket RTT/2): n=0'
                  : 'Est. One-Way (Guest WebSocket RTT/2): n=${ping.count} | '
                        'p50=${(ping.p50 / 2).toStringAsFixed(2)} ms | '
                        'p95=${(ping.p95 / 2).toStringAsFixed(2)} ms | '
                        'max=${(ping.max / 2).toStringAsFixed(2)} ms'),
      )
      ..writeln()
      ..writeln('[Action -> Exact Ack Confirmation]')
      ..writeln(_fmtMs('Play Confirm', playConfirmMs.summarize()))
      ..writeln(_fmtMs('Pass Confirm', passConfirmMs.summarize()))
      ..writeln(_fmtMs('Challenge Confirm', challengeConfirmMs.summarize()))
      ..writeln()
      ..writeln('[Host Authority]')
      ..writeln(_fmtMs('Host Validation (apply)', hostValidationMs.summarize()))
      ..writeln(
        _fmtMs('Host Loopback Enqueue', hostLoopbackBroadcastMs.summarize()),
      )
      ..writeln(
        _fmtMs('Host WebSocket Enqueue', hostWebSocketBroadcastMs.summarize()),
      )
      ..writeln()
      ..writeln('[Guest Decode & Flutter UI / FrameTiming]')
      ..writeln(_fmtMs('Guest JSON Decode', guestDecodeMs.summarize()))
      ..writeln(_fmtMs('UI State -> PostFrame', uiPropagationMs.summarize()))
      ..writeln(_fmtMs('Frame Build (FrameTiming)', frameBuildMs.summarize()))
      ..writeln(_fmtMs('Frame Raster (FrameTiming)', frameRasterMs.summarize()))
      ..writeln(_fmtMs('Anim Start Delay', animStartDelayMs.summarize()))
      ..writeln()
      ..writeln('[Payload Sizes (UTF-8 Bytes)]')
      ..writeln(_fmtBytes('Action: Play', playBytes.summarize()))
      ..writeln(_fmtBytes('Action: Pass', passBytes.summarize()))
      ..writeln(_fmtBytes('Action: Challenge', challengeBytes.summarize()))
      ..writeln(_fmtBytes('State Update (Guest)', stateUpdateBytes.summarize()))
      ..writeln()
      ..writeln('[Rendering Performance (Separated)]')
      ..writeln(
        'Refresh Rate: ${refreshRateHz.toStringAsFixed(0)} Hz | '
        'Frame Budget: ${frameBudgetMs.toStringAsFixed(2)} ms',
      )
      ..writeln(
        'Full Recording: $_renderFrameCount frames | '
        'Duration: ${_fmtDuration(_renderClock.elapsedMilliseconds)} | '
        'Over Budget: $_overBudgetFrameCount/$_renderFrameCount '
        '(${overBudgetPercent.toStringAsFixed(1)}%)',
      )
      ..writeln('Rolling Window (last ${renderBuildMs.capacity} frames):')
      ..writeln(_fmtMs('Render Build (<=512)', renderBuildMs.summarize()))
      ..writeln(_fmtMs('Render Raster (<=512)', renderRasterMs.summarize()));
    return buf.toString();
  }

  static String _fmtMs(String label, LatencySummary s) {
    if (s.count == 0) return '$label: n=0';
    return '$label: n=${s.count} | '
        'p50=${s.p50.toStringAsFixed(2)} ms | '
        'p95=${s.p95.toStringAsFixed(2)} ms | '
        'max=${s.max.toStringAsFixed(2)} ms';
  }

  static String _fmtBytes(String label, LatencySummary s) {
    if (s.count == 0) return '$label: n=0';
    return '$label: n=${s.count} | '
        'p50=${s.p50.toStringAsFixed(0)} B | '
        'p95=${s.p95.toStringAsFixed(0)} B | '
        'max=${s.max.toStringAsFixed(0)} B';
  }

  static String _fmtDuration(int ms) {
    if (ms < 1000) return '$ms ms';
    return '${(ms / 1000.0).toStringAsFixed(1)} s';
  }
}

/// Shared opt-in diagnostics instance.
final LatencyDiagnosticsStore latencyDiagnostics = LatencyDiagnosticsStore();
