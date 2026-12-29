import 'dart:collection';
import 'dart:math' as math;

/// Summary statistics for a bounded latency or payload-size series.
class LatencySummary {
  /// Creates a summary.
  const LatencySummary({
    required this.count,
    required this.p50,
    required this.p95,
    required this.max,
  });

  /// Empty summary (`count == 0`).
  static const LatencySummary empty = LatencySummary(
    count: 0,
    p50: 0,
    p95: 0,
    max: 0,
  );

  /// Total samples recorded (or retained up to capacity).
  final int count;

  /// Median (50th percentile).
  final double p50;

  /// 95th percentile.
  final double p95;

  /// Maximum observed value.
  final double max;
}

/// Bounded ring-buffer series computing `count`, `p50`, `p95`, and `max`.
class RollingLatencySeries {
  /// Creates a bounded series retaining at most [capacity] recent values.
  RollingLatencySeries({this.capacity = 200}) : assert(capacity > 0);

  /// Maximum retained sample count.
  final int capacity;
  final ListQueue<double> _samples = ListQueue<double>();
  int _totalCount = 0;

  /// Total number of samples added since last [clear].
  int get totalCount => _totalCount;

  /// Adds a single [value] (`>= 0`).
  void add(double value) {
    if (value.isNaN || value.isInfinite) return;
    _totalCount++;
    if (_samples.length >= capacity) {
      _samples.removeFirst();
    }
    _samples.addLast(value);
  }

  /// Clears all samples.
  void clear() {
    _samples.clear();
    _totalCount = 0;
  }

  /// Computes `p50`, `p95`, and `max` over the retained window, reporting [totalCount].
  LatencySummary summarize() {
    if (_samples.isEmpty) return LatencySummary.empty;
    final sorted = _samples.toList(growable: false)..sort();
    final len = sorted.length;
    final p50 = len.isOdd
        ? sorted[len ~/ 2]
        : (sorted[len ~/ 2 - 1] + sorted[len ~/ 2]) / 2.0;
    final p95Index = math.min(len - 1, ((len - 1) * 0.95).ceil());
    return LatencySummary(
      count: _totalCount,
      p50: p50,
      p95: sorted[p95Index],
      max: sorted.last,
    );
  }
}

/// Opt-in sink for networking and authority latency measurements.
///
/// Implementations must ensure [enabled] is `false` by default and short-circuit
/// with negligible overhead when disabled. Never pass private card identities,
/// player names, IP addresses, or session tokens into this sink.
abstract interface class LatencySink {
  /// Whether diagnostics collection is currently enabled.
  bool get enabled;

  /// Records `BluffEngine.apply` duration in microseconds on the host.
  void recordHostValidationUs(int microseconds);

  /// Records `projectViews()` + broadcast enqueue duration in microseconds.
  void recordHostBroadcastUs(
    int microseconds, {
    required bool isLoopback,
    int? payloadBytes,
  });

  /// Records application-level WebSocket `ping` -> `pong` RTT in microseconds.
  void recordAppPingRttUs(int microseconds);

  /// Records guest JSON decode + view model construction in microseconds.
  void recordGuestDecodeUs(int microseconds, {int? payloadBytes});

  /// Records exact action submission -> authoritative confirmation in microseconds.
  void recordActionConfirmedUs(
    String actionType,
    int microseconds, {
    int? stateVersion,
  });

  /// Notifies the sink of the authoritative `(sessionId, isHost, matchNumber)`
  /// context before recording measurements for a match.
  void onMatchContext({
    required String sessionId,
    required bool isHost,
    int? matchNumber,
  }) {}

  /// Records outgoing `action` payload size in UTF-8 bytes.
  void recordOutgoingActionBytes(String actionType, int bytes);

  /// Records an action confirmation timeout.
  void recordActionTimeout() {}

  /// Records an application-level ping timeout.
  void recordPingTimeout() {}
}
