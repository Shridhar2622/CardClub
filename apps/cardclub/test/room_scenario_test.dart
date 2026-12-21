import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:networking/networking.dart';

import '../tool/room_scenario.dart';

void main() {
  for (final guests in [3, 7]) {
    test(
      'immediate start, reconnect, rematch and shutdown with $guests WebSocket guests',
      () async {
        final room = await BluffSessionAuthority.start(port: 0);
        final port = room.port;
        final ready = Completer<void>();
        final host = hostMatches(room, guests, (s) {
          if (s == 'ready') ready.complete();
        });
        await ready.future;
        await Future.wait([
          host,
          playGuests(
            address: InternetAddress.loopbackIPv4.address,
            port: port,
            code: room.joinCode,
            session: room.sessionId,
            count: guests,
            report: (_) {},
          ),
        ]);
        final rebound = await ServerSocket.bind(InternetAddress.anyIPv4, port);
        await rebound.close();
      },
    );
  }
}
