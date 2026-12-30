import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Physically distinct nonlinear motion curves for card placement.
enum MotionPreset {
  naturalThrow('Natural Throw'),
  magnetic('Magnetic'),
  smoothGlide('Smooth Glide'),
  snappy('Snappy'),
  weightedThrow('Weighted Throw');

  const MotionPreset(this.label);

  /// Human-readable label shown in Animation Lab and copied reports.
  final String label;

  static const Curve _naturalCurve = Cubic(0.22, 0.0, 0.18, 1.0);
  static const Curve _smoothGlideCurve = Cubic(0.42, 0.0, 0.58, 1.0);
  static const Curve _snappyCurve = Cubic(0.12, 0.85, 0.22, 1.0);

  /// Maps normalized linear time `t in [0, 1]` to eased progress.
  double transform(double t) {
    final x = t.clamp(0.0, 1.0);
    return switch (this) {
      MotionPreset.naturalThrow => _naturalCurve.transform(x),
      MotionPreset.magnetic =>
        x < 0.72
            ? 0.82 * math.pow(x / 0.72, 2.1).toDouble()
            : 0.82 + 0.18 * Curves.easeOut.transform((x - 0.72) / 0.28),
      MotionPreset.smoothGlide => _smoothGlideCurve.transform(x),
      MotionPreset.snappy => _snappyCurve.transform(x),
      MotionPreset.weightedThrow =>
        x < 0.14
            ? -0.025 * math.sin((x / 0.14) * math.pi)
            : Curves.easeInOutCubic.transform((x - 0.14) / 0.86),
    };
  }
}

/// User-facing animation speed presets relative to approved production defaults.
enum AnimationSpeed {
  slow('Slow', 1.25),
  normal('Normal', 1.0),
  fast('Fast', 0.75);

  const AnimationSpeed(this.label, this.multiplier);

  /// Human-readable label shown in segmented controls.
  final String label;

  /// Multiplier applied to default placement durations.
  final double multiplier;
}

/// User-facing throw curve styles mapped to approved nonlinear presets.
enum ThrowStyle {
  natural('Natural', MotionPreset.naturalThrow),
  smooth('Smooth', MotionPreset.smoothGlide),
  snappy('Snappy', MotionPreset.snappy);

  const ThrowStyle(this.label, this.preset);

  /// Human-readable label shown in segmented controls.
  final String label;

  /// Underlying nonlinear motion preset.
  final MotionPreset preset;
}

/// Persisted, validated configuration for placement & bundle animations.
@immutable
class AnimationLabConfig {
  const AnimationLabConfig({
    this.singleDurationMs = defaultSingleDurationMs,
    this.multiDurationMs = defaultMultiDurationMs,
    this.staggerMs = defaultStaggerMs,
    this.preset = defaultPreset,
    this.bundleTightness = defaultBundleTightness,
    this.curvature = defaultCurvature,
    this.gatherPct = defaultGatherPct,
    this.flipStartPct = defaultFlipStartPct,
    this.flipDurationPct = defaultFlipDurationPct,
    this.rotationIntensity = defaultRotationIntensity,
    this.landingSettle = defaultLandingSettle,
    this.bundleSpread = defaultBundleSpread,
    this.handSettleMs = defaultHandSettleMs,
  });

  /// Approved FEEL.4D.3 production defaults.
  static const int defaultSingleDurationMs = 550;
  static const int defaultMultiDurationMs = 570;
  static const int defaultStaggerMs = 10;
  static const MotionPreset defaultPreset = MotionPreset.naturalThrow;
  static const int defaultBundleTightness = 80;
  static const int defaultCurvature = 40;
  static const int defaultGatherPct = 20;
  static const int defaultFlipStartPct = 22;
  static const int defaultFlipDurationPct = 28;
  static const int defaultRotationIntensity = 50;
  static const int defaultLandingSettle = 25;
  static const int defaultBundleSpread = 35;
  static const int defaultHandSettleMs = 180;

  /// Builds the runtime config for a user-selected [speed] and [style].
  factory AnimationLabConfig.fromPreferences({
    required AnimationSpeed speed,
    required ThrowStyle style,
  }) {
    if (speed == AnimationSpeed.normal && style == ThrowStyle.natural) {
      return const AnimationLabConfig();
    }
    return AnimationLabConfig(
      singleDurationMs: (defaultSingleDurationMs * speed.multiplier).round(),
      multiDurationMs: (defaultMultiDurationMs * speed.multiplier).round(),
      staggerMs: (defaultStaggerMs * speed.multiplier).round(),
      preset: style.preset,
      handSettleMs: (defaultHandSettleMs * speed.multiplier).round(),
    ).validated();
  }

  final int singleDurationMs;
  final int multiDurationMs;
  final int staggerMs;
  final MotionPreset preset;
  final int bundleTightness;
  final int curvature;
  final int gatherPct;
  final int flipStartPct;
  final int flipDurationPct;
  final int rotationIntensity;
  final int landingSettle;
  final int bundleSpread;
  final int handSettleMs;

  static const int maxCards = 8;

  AnimationLabConfig validated() {
    final sDur = singleDurationMs.clamp(150, 1500);
    final mDur = multiDurationMs.clamp(150, 1500);
    final stag = staggerMs.clamp(0, 50);
    final tight = bundleTightness.clamp(0, 100);
    final curv = curvature.clamp(0, 100);
    final gath = gatherPct.clamp(0, 35);
    final fStart = flipStartPct.clamp(5, 85);
    final fDur = flipDurationPct.clamp(10, 100 - fStart);
    final rot = rotationIntensity.clamp(0, 100);
    final settle = landingSettle.clamp(0, 100);
    final spread = bundleSpread.clamp(0, 100);
    final hSettle = handSettleMs.clamp(60, 400);
    return AnimationLabConfig(
      singleDurationMs: sDur,
      multiDurationMs: mDur,
      staggerMs: stag,
      preset: preset,
      bundleTightness: tight,
      curvature: curv,
      gatherPct: gath,
      flipStartPct: fStart,
      flipDurationPct: fDur,
      rotationIntensity: rot,
      landingSettle: settle,
      bundleSpread: spread,
      handSettleMs: hSettle,
    );
  }

  int flightMsFor(int count) => count <= 1 ? singleDurationMs : multiDurationMs;

  int totalDurationMs(int count) {
    final c = count.clamp(1, maxCards);
    if (c <= 1) return singleDurationMs;
    return multiDurationMs + (c - 1) * staggerMs;
  }

  double progressFor(double elapsedMs, int i, int count) {
    final c = count.clamp(1, maxCards);
    final stagger = c <= 1 ? 0 : i * staggerMs;
    return (elapsedMs - stagger) / flightMsFor(c);
  }

  AnimationLabConfig copyWith({
    int? singleDurationMs,
    int? multiDurationMs,
    int? staggerMs,
    MotionPreset? preset,
    int? bundleTightness,
    int? curvature,
    int? gatherPct,
    int? flipStartPct,
    int? flipDurationPct,
    int? rotationIntensity,
    int? landingSettle,
    int? bundleSpread,
    int? handSettleMs,
  }) {
    return AnimationLabConfig(
      singleDurationMs: singleDurationMs ?? this.singleDurationMs,
      multiDurationMs: multiDurationMs ?? this.multiDurationMs,
      staggerMs: staggerMs ?? this.staggerMs,
      preset: preset ?? this.preset,
      bundleTightness: bundleTightness ?? this.bundleTightness,
      curvature: curvature ?? this.curvature,
      gatherPct: gatherPct ?? this.gatherPct,
      flipStartPct: flipStartPct ?? this.flipStartPct,
      flipDurationPct: flipDurationPct ?? this.flipDurationPct,
      rotationIntensity: rotationIntensity ?? this.rotationIntensity,
      landingSettle: landingSettle ?? this.landingSettle,
      bundleSpread: bundleSpread ?? this.bundleSpread,
      handSettleMs: handSettleMs ?? this.handSettleMs,
    ).validated();
  }

  String toClipboardText() => [
    'CardClub Animation Lab',
    'Motion: ${preset.label}',
    'Single duration: $singleDurationMs ms',
    'Multi duration: $multiDurationMs ms',
    'Stagger: $staggerMs ms',
    'Bundle tightness: $bundleTightness%',
    'Gather: $gatherPct%',
    'Curvature: $curvature%',
    'Flip start: $flipStartPct%',
    'Flip duration: $flipDurationPct%',
    'Rotation: $rotationIntensity%',
    'Landing settle: $landingSettle%',
    'Bundle spread: $bundleSpread%',
    'Hand settle: $handSettleMs ms',
  ].join('\n');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnimationLabConfig &&
          singleDurationMs == other.singleDurationMs &&
          multiDurationMs == other.multiDurationMs &&
          staggerMs == other.staggerMs &&
          preset == other.preset &&
          bundleTightness == other.bundleTightness &&
          curvature == other.curvature &&
          gatherPct == other.gatherPct &&
          flipStartPct == other.flipStartPct &&
          flipDurationPct == other.flipDurationPct &&
          rotationIntensity == other.rotationIntensity &&
          landingSettle == other.landingSettle &&
          bundleSpread == other.bundleSpread &&
          handSettleMs == other.handSettleMs;

  @override
  int get hashCode => Object.hash(
    singleDurationMs,
    multiDurationMs,
    staggerMs,
    preset,
    bundleTightness,
    curvature,
    gatherPct,
    flipStartPct,
    flipDurationPct,
    rotationIntensity,
    landingSettle,
    bundleSpread,
    handSettleMs,
  );
}

final animationLabProvider =
    NotifierProvider<AnimationLabNotifier, AnimationLabConfig>(
      AnimationLabNotifier.new,
    );

class AnimationLabNotifier extends Notifier<AnimationLabConfig> {
  static const MethodChannel _channel = MethodChannel('cardclub/feedback');

  /// Preference schema version; bumped in FEEL.4D.3 to retire temporary
  /// Animation Lab experimental overrides exactly once.
  static const int prefsVersion = 2;

  bool _loaded = false;
  Future<void>? _loadFuture;
  AnimationSpeed _speed = AnimationSpeed.normal;
  ThrowStyle _style = ThrowStyle.natural;

  /// Currently selected user-facing animation speed.
  AnimationSpeed get speed => _speed;

  /// Currently selected user-facing throw style.
  ThrowStyle get style => _style;

  @override
  AnimationLabConfig build() {
    unawaited(Future<void>.microtask(ensureLoaded));
    return const AnimationLabConfig();
  }

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _loadFromPlatform();
  }

  Future<void> _loadFromPlatform() async {
    var nextSpeed = AnimationSpeed.normal;
    var nextStyle = ThrowStyle.natural;
    var needsMigrationSave = false;
    try {
      final saved = await _channel.invokeMethod<Object?>('read');
      if (saved is Map) {
        final version = saved['anim_prefs_version'];
        if (version == prefsVersion) {
          final rawSpeed = saved['anim_speed'];
          final rawStyle = saved['anim_style'];
          nextSpeed =
              AnimationSpeed.values
                  .where((s) => s.name == rawSpeed)
                  .firstOrNull ??
              AnimationSpeed.normal;
          nextStyle =
              ThrowStyle.values.where((s) => s.name == rawStyle).firstOrNull ??
              ThrowStyle.natural;
        } else {
          // One-time migration: ignore old experimental Animation Lab values
          // and persist the approved production defaults without touching any
          // unrelated preferences (display name, card backs, sounds, haptics).
          needsMigrationSave = true;
        }
      } else {
        needsMigrationSave = true;
      }
    } on MissingPluginException {
      // Outside Android channel.
    } on PlatformException {
      // Keep defaults.
    }
    _loaded = true;
    _speed = nextSpeed;
    _style = nextStyle;
    final nextConfig = AnimationLabConfig.fromPreferences(
      speed: nextSpeed,
      style: nextStyle,
    );
    if (needsMigrationSave) {
      await _saveUserPreferences(nextSpeed, nextStyle);
    }
    if (!ref.mounted) return;
    state = nextConfig;
  }

  /// Updates the user-facing animation speed and persists it locally.
  Future<void> setSpeed(AnimationSpeed speed) =>
      setPreferences(speed: speed, style: _style);

  /// Updates the user-facing throw style and persists it locally.
  Future<void> setStyle(ThrowStyle style) =>
      setPreferences(speed: _speed, style: style);

  /// Updates both user-facing preferences and persists them locally.
  Future<void> setPreferences({
    required AnimationSpeed speed,
    required ThrowStyle style,
  }) async {
    _speed = speed;
    _style = style;
    _loaded = true;
    state = AnimationLabConfig.fromPreferences(speed: speed, style: style);
    await _saveUserPreferences(speed, style);
  }

  /// Debug-only fine-grained configuration update for Animation Lab.
  Future<void> update(AnimationLabConfig config) async {
    final validated = config.validated();
    state = validated;
    _loaded = true;
    await _saveDebugConfig(validated);
  }

  /// Resets animation speed and throw style to the approved production defaults.
  Future<void> resetDefaults() =>
      setPreferences(speed: AnimationSpeed.normal, style: ThrowStyle.natural);

  Future<void> _saveUserPreferences(
    AnimationSpeed speed,
    ThrowStyle style,
  ) async {
    try {
      await _channel.invokeMethod<Object?>('save', <String, Object>{
        'anim_prefs_version': prefsVersion,
        'anim_speed': speed.name,
        'anim_style': style.name,
      });
    } on MissingPluginException {
      // Outside Android channel.
    } on PlatformException {
      // Ignore write failures.
    }
  }

  Future<void> _saveDebugConfig(AnimationLabConfig c) async {
    try {
      await _channel.invokeMethod<Object?>('save', <String, Object>{
        'anim_preset': c.preset.name,
        'anim_singleMs': c.singleDurationMs,
        'anim_multiMs': c.multiDurationMs,
        'anim_staggerMs': c.staggerMs,
        'anim_tightness': c.bundleTightness,
        'anim_curvature': c.curvature,
        'anim_gatherPct': c.gatherPct,
        'anim_flipStartPct': c.flipStartPct,
        'anim_flipDurPct': c.flipDurationPct,
        'anim_rotation': c.rotationIntensity,
        'anim_settle': c.landingSettle,
        'anim_spread': c.bundleSpread,
        'anim_handSettleMs': c.handSettleMs,
      });
    } on MissingPluginException {
      // Outside Android channel.
    } on PlatformException {
      // Ignore write failures.
    }
  }
}
