import 'dart:async';
import 'dart:io';

import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  test(
    'WebSocketTransport configures 5s default pingInterval on both client and server sockets',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final serverTransportCompleter = Completer<WebSocketTransport>();
      server.listen((req) async {
        // Closed via serverTransport.close() in addTearDown.
        // ignore: close_sinks
        final ws = await WebSocketTransformer.upgrade(req);
        serverTransportCompleter.complete(WebSocketTransport.fromSocket(ws));
      });

      final clientTransport = await WebSocketTransport.connect(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      );
      addTearDown(clientTransport.close);

      final serverTransport = await serverTransportCompleter.future;
      addTearDown(serverTransport.close);

      expect(clientTransport.pingInterval, const Duration(seconds: 5));
      expect(serverTransport.pingInterval, const Duration(seconds: 5));
    },
  );

  test(
    'stalled unjoined WebSocket connection is closed after unjoinedTimeout while host loopback stays alive',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '1234',
        unjoinedTimeout: const Duration(milliseconds: 120),
      );
      addTearDown(authority.close);

      final hostPair = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostPair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: '1234',
        isHost: true,
      );
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        transport: hostPair.clientSide,
        expectedSessionId: authority.sessionId,
      );

      // Raw WebSocket connects without sending join.
      final rawTransport = await WebSocketTransport.connect(
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(rawTransport.close);

      final closedCompleter = Completer<bool>();
      final sub = rawTransport.connectionChanges.listen((connected) {
        if (!connected && !closedCompleter.isCompleted) {
          closedCompleter.complete(true);
        }
      });
      addTearDown(sub.cancel);

      expect(
        await closedCompleter.future.timeout(const Duration(seconds: 2)),
        isTrue,
      );
      expect(hostPair.clientSide.isConnected, isTrue);
      expect(authority.currentLobby.players.length, 1);
    },
  );

  test(
    'successful join cancels unjoinedTimeout and healthy idle connection remains usable',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '1234',
        unjoinedTimeout: const Duration(milliseconds: 100),
      );
      addTearDown(authority.close);

      final guestClient = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '1234',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guestClient.dispose);
      await guestClient.connect(expectedSessionId: authority.sessionId);

      // Wait well past the 100 ms unjoinedTimeout while idle.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(guestClient.currentSnapshot.connected, isTrue);
      expect(authority.currentLobby.players.length, 2);

      // Connection is still usable for ping/pong.
      final rtt = await guestClient.sendPing();
      expect(rtt, isNotNull);
    },
  );

  test(
    'failed join attempt does not cancel unjoinedTimeout and cleans up stalled socket',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '1234',
        unjoinedTimeout: const Duration(milliseconds: 120),
      );
      addTearDown(authority.close);

      final badTransport = await WebSocketTransport.connect(
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(badTransport.close);

      final closedCompleter = Completer<bool>();
      final sub = badTransport.connectionChanges.listen((connected) {
        if (!connected && !closedCompleter.isCompleted) {
          closedCompleter.complete(true);
        }
      });
      addTearDown(sub.cancel);

      await badTransport.send(
        ProtocolEnvelope(
          type: 'join',
          seq: 1,
          sessionId: authority.sessionId,
          playerId: '',
          payload: const {'joinCode': '9999', 'playerName': 'Bad'},
        ),
      );

      expect(
        await closedCompleter.future.timeout(const Duration(seconds: 2)),
        isTrue,
      );
      expect(authority.currentLobby.players.length, 1);
    },
  );

  test(
    'disconnect preserves player identity, token, private hand, and game state; late close of replaced socket does not disconnect rejoined player',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '1234',
        unjoinedTimeout: const Duration(milliseconds: 200),
      );
      addTearDown(authority.close);

      final hostPair = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostPair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: '1234',
        isHost: true,
      );
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        transport: hostPair.clientSide,
        expectedSessionId: authority.sessionId,
      );

      final guest1 = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '1234',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest1.dispose);
      await guest1.connect(expectedSessionId: authority.sessionId);

      authority.startGame(
        config: const BluffSessionConfig(
          deckCount: 1,
          fixedDistribution: false,
          direction: TurnDirection.clockwise,
          hostPlays: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final initialSnap = guest1.currentSnapshot;
      final playerId = initialSnap.playerId;
      final token = initialSnap.reconnectToken!;
      final originalHandIds =
          initialSnap.privateView!.hand.map((c) => c.cardId).toList();

      // Rejoin on a replacement socket while old socket is still open.
      final guest2 = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '1234',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest2.dispose);
      await guest2.connect(
        expectedSessionId: authority.sessionId,
        playerId: playerId,
        reconnectToken: token,
      );

      // Explicitly close old client; late disconnect must NOT mark player disconnected.
      await guest1.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final playerAfterReplace = authority.currentLobby.players
          .firstWhere((p) => p.playerId == playerId);
      expect(playerAfterReplace.connected, isTrue);

      // Now disconnect the active replacement socket; player is marked disconnected
      // while seat, hand, and game state remain preserved.
      await guest2.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final playerAfterDrop = authority.currentLobby.players
          .firstWhere((p) => p.playerId == playerId);
      expect(playerAfterDrop.connected, isFalse);

      // Manual reconnect restores exact seat and private hand.
      final guest3 = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '1234',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest3.dispose);
      await guest3.connect(
        expectedSessionId: authority.sessionId,
        playerId: playerId,
        reconnectToken: token,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final restoredSnap = guest3.currentSnapshot;
      expect(restoredSnap.connected, isTrue);
      expect(
        restoredSnap.privateView!.hand.map((c) => c.cardId).toList(),
        originalHandIds,
      );
    },
  );

  test(
    'room disposal cancels pending unjoined timers and closes sockets cleanly',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '1234',
        unjoinedTimeout: const Duration(seconds: 10),
      );

      final raw = await WebSocketTransport.connect(
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(raw.close);

      final closedCompleter = Completer<bool>();
      final sub = raw.connectionChanges.listen((connected) {
        if (!connected && !closedCompleter.isCompleted) {
          closedCompleter.complete(true);
        }
      });
      addTearDown(sub.cancel);

      await authority.close();
      expect(
        await closedCompleter.future.timeout(const Duration(seconds: 2)),
        isTrue,
      );
    },
  );
}
