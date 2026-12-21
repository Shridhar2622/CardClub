import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';

import 'room_scenario.dart';

// Use the same throwaway configuration on both devices. The phone owning
// ROOM_HOST runs the authority. The other runs three independent clients.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final status = ValueNotifier<String>('Preparing');
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder<String>(
            valueListenable: status,
            builder: (_, message, _) => Text(
              'CardClub network test\n$message',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
  void report(String message) {
    status.value = message;
    debugPrint('CCRoom $message');
  }

  const host = String.fromEnvironment('ROOM_HOST');
  const port = int.fromEnvironment('ROOM_PORT');
  const code = String.fromEnvironment('ROOM_CODE');
  const session = String.fromEnvironment('ROOM_ID');
  try {
    check(
      host.isNotEmpty && port > 0 && code.length == 4 && session.isNotEmpty,
      'missing test configuration',
    );
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    if (interfaces.any((i) => i.addresses.any((a) => a.address == host))) {
      final room = await BluffSessionAuthority.start(
        port: port,
        joinCode: code,
        sessionId: session,
      );
      await hostMatches(room, 3, report);
    } else {
      await playGuests(
        address: host,
        port: port,
        code: code,
        session: session,
        count: 3,
        report: report,
      );
    }
    report('PASS');
  } catch (e, stack) {
    report('FAIL $e');
    debugPrintStack(stackTrace: stack);
  }
}
