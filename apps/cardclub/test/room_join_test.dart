import 'dart:io';

import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:networking/networking.dart';

void main() {
  test('host keeps the chosen IP, skips identical scans and clears a lost interface', () {
    LocalIpCandidate addr(String ip, String category) => LocalIpCandidate(
      ip: ip,
      interfaceName: category,
      isLoopback: false,
      isLinkLocal: false,
      category: category,
    );
    final wifi = addr('192.168.1.2', 'hotspot_wifi');
    final other = addr('192.168.1.3', 'other');
    final mobile = addr('10.0.0.1', 'cellular');
    final initial = const SessionUiState().withHostIps([mobile, other, wifi]);
    expect(initial.selectedHostIp, wifi.ip);
    final manual = initial.copyWith(selectedHostIp: other.ip);
    expect(
      manual.withHostIps([mobile, other, addr(wifi.ip, wifi.category)]),
      same(manual),
    );
    expect(manual.withHostIps([other, wifi]).selectedHostIp, other.ip);
    expect(manual.withHostIps([wifi]).selectedHostIp, wifi.ip);
    expect(manual.withHostIps([mobile]).selectedHostIp, isNull);
    expect(manual.withHostIps([]).selectedHostIp, isNull);
  });

  test(
    'stale QR cannot register a seat even when the new room has the same code',
    () async {
      final room = await BluffSessionAuthority.start(port: 0);
      addTearDown(room.close);
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      final session = scope.read(sessionControllerProvider.notifier);
      final ok = await session.joinRemote(
        playerName: 'Sam',
        hostIp: InternetAddress.loopbackIPv4.address,
        port: room.port,
        joinCode: room.joinCode,
        expectedSessionId: 'previous',
      );
      expect(ok, isFalse);
      expect(
        scope.read(sessionControllerProvider).localError,
        contains('Room changed'),
      );
      expect(room.currentLobby.players, hasLength(1));
    },
  );

  test('QR tries a second address after a different room answers and registers once', () async {
    final wrong = await BluffSessionAuthority.start(bindNetwork: false);
    final room = await BluffSessionAuthority.start(
      bindNetwork: false,
      joinCode: wrong.joinCode,
    );
    addTearDown(wrong.close);
    addTearDown(room.close);
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    addTearDown(() => server.close(force: true));
    var connections = 0;
    server.listen((request) async {
      final target = connections++ == 0 ? wrong : room;
      final socket = await WebSocketTransformer.upgrade(request);
      target.attachTransport(WebSocketTransport.fromSocket(socket));
    });
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final session = scope.read(sessionControllerProvider.notifier);
    final ok = await session.joinRemote(
      playerName: 'Sam',
      hostIp: '127.0.0.1',
      fallbackIps: const ['127.0.0.1', '127.0.0.2'],
      port: server.port,
      joinCode: room.joinCode,
      expectedSessionId: room.sessionId,
    );
    expect(
      ok,
      isTrue,
      reason: scope.read(sessionControllerProvider).localError,
    );
    expect(connections, 2);
    expect(wrong.currentLobby.players, hasLength(1));
    expect(room.currentLobby.players, hasLength(2));
    expect(
      scope.read(sessionControllerProvider).snapshot?.sessionId,
      room.sessionId,
    );
    await session.leaveOrCancel();
  });

  test(
    'manual join reports wrong room code without trying another host',
    () async {
      final room = await BluffSessionAuthority.start(port: 0);
      addTearDown(room.close);
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      final session = scope.read(sessionControllerProvider.notifier);
      expect(
        await session.joinRemote(
          playerName: 'Sam',
          hostIp: InternetAddress.loopbackIPv4.address,
          port: room.port,
          joinCode: '0000',
          fallbackIps: const ['127.0.0.2'],
        ),
        isFalse,
      );
      expect(
        scope.read(sessionControllerProvider).localError,
        contains('does not match'),
      );
      expect(room.currentLobby.players, hasLength(1));
    },
  );
}
