# CardClub Protocol v1

Every protocol change must be documented in this file.

## 1. Message Envelope

All messages between clients (Hand/Table views) and the Authority use this JSON envelope, regardless of whether they travel over `LoopbackTransport` or `WebSocketTransport`:

```json
{
  "v": 1,
  "type": "...",
  "seq": 42,
  "sessionId": "...",
  "playerId": "...",
  "payload": {}
}
```

### Envelope Fields

| Field | Type | Description |
|---|---|---|
| `v` | `int` | Protocol version. Currently `1`. |
| `type` | `string` | Message type identifier. |
| `seq` | `int` | Monotonic sequence number for ordering, deduplication, and idempotency. |
| `sessionId` | `string` | Unique identifier of the active game session. |
| `playerId` | `string` | Sender or target player identifier (empty on initial `join`). |
| `payload` | `object` | Type-specific JSON payload. |

## 2. Message Types

### `join` (Client → Authority)
QR joins send the scanned room identifier in the existing v1 `sessionId` field. Manual first joins may leave it empty. The authority rejects a nonempty mismatched identifier with `SESSION_MISMATCH` before assigning a seat. QR clients check the response identifier before accepting snapshots and can try another advertised address if a different room answers. A wrong code from the expected room stops retries. No new envelope fields are required.

Sent when connecting for the first time or reconnecting with a stored token.

```json
{
  "v": 1,
  "type": "join",
  "seq": 1,
  "sessionId": "",
  "playerId": "",
  "payload": {
    "playerName": "Aarav",
    "joinCode": "4829",
    "singlePublicView": true,
    "reconnectToken": null
  }
}
```

### `joined` (Authority → Client)
Confirms join/rejoin, returns the authoritative `sessionId`, assigned `playerId`, and `reconnectToken`.

One registered connection owns one seat. Repeating `join` on that connection resends the same identity and current snapshots without adding a seat or incrementing the lobby version. A successful reconnect replaces the previous connection. The host seat is reserved for the local loopback. Only the current connection with matching player and session IDs may send `action` or `leave`.

```json
{
  "v": 1,
  "type": "joined",
  "seq": 1,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "reconnectToken": "tok_secret_xyz",
    "rejoined": false
  }
}
```

### `lobby_update` (Authority → All Clients)
Broadcast whenever a player joins, leaves, disconnects, or reconnects. Uses monotonic `version` to prevent stale snapshots from overwriting newer state.

```json
{
  "v": 1,
  "type": "lobby_update",
  "seq": 2,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "version": 2,
    "joinCode": "4829",
    "hostPlayerId": "host",
    "gameStarted": false,
    "players": [
      { "playerId": "host", "name": "Host", "isHost": true, "connected": true },
      { "playerId": "p_1", "name": "Aarav", "isHost": false, "connected": true }
    ]
  }
}
```

### `config_update` (Authority → All Clients)
Broadcast by the Authority when the host updates game configuration.

```json
{
  "v": 1,
  "type": "config_update",
  "seq": 3,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "version": 1,
    "deckCount": 1,
    "distributionMode": "equalAll",
    "cardsPerPlayer": 8,
    "direction": "clockwise",
    "hostPlays": true
  }
}
```

### `start_game` (Authority → All Clients)
Signals connected clients to transition from the Waiting Lobby to the Bluff game screen. Followed immediately by per-player `state_update`.

```json
{
  "v": 1,
  "type": "start_game",
  "seq": 4,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "hostPlays": true
  }
}
```

### `state_update` (Authority → Per-Client)
The optional boolean `join.payload.singlePublicView` is negotiated on each join, including reconnects. Only literal `true` allows the authority to omit `privateView.publicView`. The complete table remains in `payload.publicView` in the same message. Clients use that table when decoding their private view. No earlier message is needed. Missing or unsupported flags preserve the original nested copy. An older authority may ignore the flag and send both copies.

Pushes a full projected snapshot to a single client. Players receive `publicView()` and their own `viewFor(playerId)`. Dedicated hosts and returning players who missed the current deal receive only the public view. A null `privateView` clears any previous hand. The snapshot never contains another player's private hand.

```json
{
  "v": 1,
  "type": "state_update",
  "seq": 5,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "version": 1,
    "publicView": {},
    "privateView": {},
    "gameLog": ["Game started — any player may lead"]
  }
}
```

### `action` (Client → Authority)
Sent by a player client to request a Bluff move. Authority validates `sessionId`, `playerId`, `seq` idempotency, and `BluffEngine.apply()`.

```json
{
  "v": 1,
  "type": "action",
  "seq": 6,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "actionType": "play_cards",
    "cardIds": ["d0_hearts_ace"],
    "declaredRank": "ace"
  }
}
```

### `leave` (Client → Authority)
Sent when a client voluntarily leaves the lobby.

### `error` (Authority → Client)
Sent when a `join` or `action` is rejected or malformed.

```json
{
  "v": 1,
  "type": "error",
  "seq": 6,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "code": "INVALID_ACTION",
    "message": "It is not your turn."
  }
}
```

## Bluff flexible quantities (Phase 3C.1)

The v1 public view keeps requiredCardCount as a legacy field set to null.
Only declaredRank is locked on an active pile. lastPlayCount reports the
actual size of the latest play. The authority accepts any nonempty set of
distinct owned cards on a legal play turn. A challenge checks only the
latest play and awards the entire pile to the losing side.

## Bluff public match totals (Phase 3C.13)

Every public view in v1 state updates includes an additive `stats` object.
`turns` counts accepted plays, passes and challenges. `largestPile` is the peak card count.
`played`, `challenges` and `catches` map seat IDs to cards played, challenges made and
successful challenges respectively. Missing entries count as zero. Older snapshots
without stats decode to empty totals. Completed multiplayer views also include
`durationMs`, the authority's elapsed milliseconds from deal to confirmed win.
Rematches use the existing start and snapshot messages with reset stats and advancing versions.

## Phase 3K — Local discovery and display names

Before WebSocket registration, a joinable host listens on UDP 8766. The guest sends
`CardClub/1 find N` with a random decimal request ID N to local broadcasts and
the Wi-Fi gateway when available. The host unicasts `CardClub/1 here N`.
The guest unicasts `CardClub/1 check N CODE` to responding endpoints. A matching
host returns `CardClub/1 room N SESSION PORT`, otherwise `CardClub/1 wrong N`.
The guest collects responses across three 350 ms intervals. Different matching
sessions require QR selection. No discovery packet registers a player. Discovery
stops at match start or lobby closure. These messages use plaintext on a trusted LAN.
The request ID correlates responses and does not authenticate a host. A responding
device can see the submitted code. No identity, reconnect token or cards go in probes.

The existing v1 QR and WebSocket join remain supported. Scan uses direct addresses
and the expected session. Discovery and live renaming require updated peers.
A connected seat may send a v1 `rename` envelope with payload `{"name":"Kai"}`.
Validate session, bound transport, seat and sequence. Accept trimmed names of
1–24 UTF-16 units without ASCII controls. Update only that seat and broadcast
a versioned lobby_update. The Host suffix is derived from isHost on the client.
