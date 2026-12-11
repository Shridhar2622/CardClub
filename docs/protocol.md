# CardClub Protocol v1 (Draft)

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
| `playerId` | `string` | Sender or target player identifier (empty/omitted only before assignment on initial `join`). |
| `payload` | `object` | Type-specific JSON payload. |

## 2. Initial Message Types

### `join` (Client → Authority)
Sent by a client when connecting to a session for the first time or reconnecting after a drop.

```json
{
  "v": 1,
  "type": "join",
  "seq": 1,
  "sessionId": "sess_abc123",
  "playerId": "",
  "payload": {
    "playerName": "Aarav",
    "role": "hand_and_table",
    "joinCode": "4829",
    "reconnectToken": null
  }
}
```

### `joined` (Authority → Client)
Sent by the Authority in response to a valid `join`. Confirms identity, issues/confirms the per-player `reconnectToken`, and establishes the session baseline.

```json
{
  "v": 1,
  "type": "joined",
  "seq": 1,
  "sessionId": "sess_abc123",
  "playerId": "p_1",
  "payload": {
    "reconnectToken": "tok_secret_xyz",
    "rejoined": false
  }
}
```

### `state_update` (Authority → Client)
Pushes a full projected snapshot to the client (`publicView()` for table views, `viewFor(playerId)` for hand views). Used both after state transitions and on rejoin (full-state snapshot, not event replay).

```json
{
  "v": 1,
  "type": "state_update",
  "seq": 15,
  "sessionId": "sess_abc123",
  "playerId": "p_1",
  "payload": {
    "publicView": {},
    "privateView": {}
  }
}
```

### `action` (Client → Authority)
Sent by a player client to request a game action. The Authority validates the action against the current state and uses `seq` to ensure idempotency.

```json
{
  "v": 1,
  "type": "action",
  "seq": 16,
  "sessionId": "sess_abc123",
  "playerId": "p_1",
  "payload": {
    "actionType": "play_cards",
    "data": {}
  }
}
```

### `error` (Authority → Client)
Sent by the Authority when a `join` or `action` is rejected or malformed.

```json
{
  "v": 1,
  "type": "error",
  "seq": 16,
  "sessionId": "sess_abc123",
  "playerId": "p_1",
  "payload": {
    "code": "INVALID_ACTION",
    "message": "It is not your turn."
  }
}
```
