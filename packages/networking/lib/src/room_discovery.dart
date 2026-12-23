import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// The discovery socket is separate from the dynamically assigned game port.
const roomDiscoveryPort = 8766;
const defaultRoomPort = 8765;
const _tag = 'CardClub/1';

bool isLanAddress(String ip) {
  final address = InternetAddress.tryParse(ip);
  if (address == null || address.type != InternetAddressType.IPv4) return false;
  final bytes = address.rawAddress;
  return bytes[0] == 10 ||
      (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
      (bytes[0] == 192 && bytes[1] == 168);
}

List<String> _fields(Datagram packet) {
  if (packet.data.length > 160 ||
      (!packet.address.isLoopback && !isLanAddress(packet.address.address)))
    return [];
  return ascii.decode(packet.data, allowInvalid: true).split(' ');
}

void _send(RawDatagramSocket socket, String message, InternetAddress address,
    int port) {
  try {
    socket.send(ascii.encode(message), address, port);
  } on SocketException {
    // Wi-Fi can disappear between interface enumeration and a send.
  }
}

/// Listen only while the lobby accepts new players. QR works without UDP.
Future<RawDatagramSocket?> advertiseRoom({
  required String sessionId,
  required String code,
  required int port,
  int discoveryPort = roomDiscoveryPort,
}) async {
  try {
    final socket =
        await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort);
    socket.writeEventsEnabled = false;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = socket.receive();
      if (packet == null) return;
      final parts = _fields(packet);
      if (parts.length < 3 ||
          parts.first != _tag ||
          !RegExp(r'^[0-9]{1,10}$').hasMatch(parts[2])) return;
      final nonce = parts[2];
      if (parts.length == 3 && parts[1] == 'find') {
        _send(socket, '$_tag here $nonce', packet.address, packet.port);
      } else if (parts.length == 4 && parts[1] == 'check') {
        final answer =
            parts[3] == code ? 'room $nonce $sessionId $port' : 'wrong $nonce';
        _send(socket, '$_tag $answer', packet.address, packet.port);
      }
    }, onError: (Object _) {});
    return socket;
  } on SocketException {
    return null;
  }
}

typedef RoomEndpoint = ({String ip, int port, String sessionId});

/// Each search owns its socket. A probe carries no code or player information.
class RoomSearch {
  RawDatagramSocket? _socket;
  final _cancel = Completer<void>();
  bool wrongCode = false;

  void cancel() {
    if (!_cancel.isCompleted) _cancel.complete();
    _socket?.close();
    _socket = null;
  }

  Future<List<RoomEndpoint>> find(String code,
      {required Iterable<String> destinations,
      bool limitedBroadcast = true,
      String? expectedSessionId,
      int discoveryPort = roomDiscoveryPort}) async {
    final found = <String, RoomEndpoint>{};
    final nonce = Random.secure().nextInt(1 << 30).toString();
    final candidates = <String>{};
    try {
      final socket =
          _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      if (_cancel.isCompleted) return [];
      socket.writeEventsEnabled = false;
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event != RawSocketEvent.read || _cancel.isCompleted) return;
        final packet = socket.receive();
        if (packet == null || packet.port != discoveryPort) return;
        final parts = _fields(packet);
        if (parts.length < 3 || parts.first != _tag || parts[2] != nonce)
          return;
        final ip = packet.address.address;
        if (parts[1] == 'here' &&
            candidates.length < 32 &&
            candidates.add(ip)) {
          _send(socket, '$_tag check $nonce $code', packet.address,
              discoveryPort);
        } else if (candidates.contains(ip)) {
          if (parts[1] == 'wrong') wrongCode = true;
          if (parts.length != 5 || parts[1] != 'room') return;
          final port = int.tryParse(parts[4]);
          if (port == null || port < 1 || port > 65535 || parts[3].isEmpty)
            return;
          if (expectedSessionId != null && expectedSessionId != parts[3])
            return;
          found[ip] = (ip: ip, port: port, sessionId: parts[3]);
        }
      }, onError: (Object _) {});
      for (var round = 0; round < 3 && !_cancel.isCompleted; round++) {
        for (final target in {
          if (limitedBroadcast) '255.255.255.255',
          ...destinations
        }) {
          final address = InternetAddress.tryParse(target);
          if (address != null && address.type == InternetAddressType.IPv4) {
            _send(socket, '$_tag find $nonce', address, discoveryPort);
          }
        }
        if (round > 0) {
          for (final ip in candidates.where((ip) => !found.containsKey(ip))) {
            _send(socket, '$_tag check $nonce $code', InternetAddress(ip),
                discoveryPort);
          }
        }
        await Future.any([
          _cancel.future,
          Future<void>.delayed(const Duration(milliseconds: 350))
        ]);
      }
    } on SocketException {
      // Some networks block broadcast. Direct QR remains available.
    } finally {
      cancel();
    }
    return found.values.toList();
  }
}
