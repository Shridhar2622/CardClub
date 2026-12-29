import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/bluff/latency_diagnostics_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LatencyDiagnosticsStore is off by default and sanitizes reports', () {
    final store = LatencyDiagnosticsStore();
    expect(store.enabled, isFalse);

    // Disabled store ignores incoming samples.
    store.recordActionConfirmedUs('play_cards', 5000);
    expect(store.playConfirmMs.totalCount, 0);

    store.setEnabled(true);
    addTearDown(() => store.setEnabled(false));

    store.recordAppPingRttUs(12000);
    store.recordActionConfirmedUs('play_cards', 18500);
    store.recordActionConfirmedUs('pass', 9200);
    store.recordActionConfirmedUs('challenge', 24000);
    store.recordHostValidationUs(350);
    store.recordHostBroadcastUs(900, isLoopback: false);
    store.recordOutgoingActionBytes('play_cards', 128);
    store.recordGuestDecodeUs(1400, payloadBytes: 980);
    store.markStateEmittedToUi();
    store.recordAnimationStartFromState();

    final report = store.buildSanitizedReport(role: 'Guest', playerCount: 4);
    expect(report, contains('Role: Guest | Players: 4'));
    expect(report, contains('App Ping RTT (Guest WebSocket): n=1'));
    expect(report, contains('Est. One-Way (Guest WebSocket RTT/2): n=1'));
    expect(report, contains('Play Confirm: n=1'));
    expect(report, contains('Pass Confirm: n=1'));
    expect(report, contains('Challenge Confirm: n=1'));
    expect(report, contains('Host Validation (apply): n=1'));
    expect(report, contains('Host WebSocket Enqueue: n=1'));
    expect(report, contains('Guest JSON Decode: n=1'));
    expect(report, contains('Frame Build (FrameTiming):'));
    expect(report, contains('Anim Start Delay: n=1'));
    expect(report, contains('State Update (Guest): n=1'));

    // Never leaks private cards, player names, IPs, or session tokens.
    expect(report, isNot(contains('cardId')));
    expect(report, isNot(contains('192.168.')));
    expect(report, isNot(contains('tok_')));
    expect(report, isNot(contains('sess_')));

    store.reset();
    expect(store.playConfirmMs.totalCount, 0);
    expect(store.hostValidationMs.totalCount, 0);
    expect(store.animStartDelayMs.totalCount, 0);
  });

  testWidgets('LatencyDiagnosticsScreen toggles and copies report', (
    tester,
  ) async {
    latencyDiagnostics.setEnabled(false);
    latencyDiagnostics.reset();
    addTearDown(() {
      latencyDiagnostics.setEnabled(false);
      latencyDiagnostics.reset();
    });

    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LatencyDiagnosticsScreen())),
    );

    expect(find.text('Enable Latency Diagnostics'), findsOneWidget);
    expect(latencyDiagnostics.enabled, isFalse);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    expect(latencyDiagnostics.enabled, isTrue);

    await tester.tap(find.text('Copy Report'));
    await tester.pump();
    expect(copiedText, contains('CardClub Latency Report (LAT.1)'));
  });
}
