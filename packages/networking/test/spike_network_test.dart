import 'package:networking/networking.dart';
import 'package:test/test.dart';

void main() {
  test('two clients join, exchange messages, and dropped client rejoins',
      () async {
    final server = await SpikeAuthorityServer.start(
      sessionId: 'sess_test',
      joinCode: '4829',
    );
    addTearDown(server.close);

    final alice = SpikeClient(
      host: '127.0.0.1',
      port: server.port,
      sessionId: server.sessionId,
      joinCode: server.joinCode,
      playerName: 'Alice',
    );
    final bob = SpikeClient(
      host: '127.0.0.1',
      port: server.port,
      sessionId: server.sessionId,
      joinCode: server.joinCode,
      playerName: 'Bob',
    );
    addTearDown(alice.dispose);
    addTearDown(bob.dispose);

    final aliceStates = <SpikeStateUpdate>[];
    final bobStates = <SpikeStateUpdate>[];
    alice.states.listen(aliceStates.add);
    bob.states.listen(bobStates.add);

    await alice.connect();
    await bob.connect();

    expect(alice.playerId, isNotNull);
    expect(alice.reconnectToken, isNotNull);
    expect(alice.wasRejoined, isFalse);
    expect(bob.playerId, isNotNull);

    // Alice sends an action; both Alice and Bob receive state_update.
    alice.sendAction('ping');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(aliceStates.last.counter, equals(1));
    expect(bobStates.last.counter, equals(1));

    // Bob drops and Alice sends another action while Bob is offline.
    final originalBobId = bob.playerId;
    final originalBobToken = bob.reconnectToken;
    await bob.disconnect();
    alice.sendAction('ping');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(aliceStates.last.counter, equals(2));

    // Bob rejoins and receives the latest counter (2) with same playerId.
    await bob.connect();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(bob.wasRejoined, isTrue);
    expect(bob.playerId, equals(originalBobId));
    expect(bob.reconnectToken, equals(originalBobToken));
    expect(bobStates.last.counter, equals(2));
  });

  test('wrong join code returns error envelope', () async {
    final server = await SpikeAuthorityServer.start(
      sessionId: 'sess_err',
      joinCode: '1111',
    );
    addTearDown(server.close);

    final badClient = SpikeClient(
      host: '127.0.0.1',
      port: server.port,
      sessionId: server.sessionId,
      joinCode: '9999',
      playerName: 'Mallory',
    );
    addTearDown(badClient.dispose);

    await expectLater(badClient.connect(), throwsA(isA<StateError>()));
  });
}
