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
Sent by a player client to request a Bluff move. Authority validates `sessionId`, `playerId`, `matchNumber`, `seq` idempotency, and `BluffEngine.apply()`.

- **Match isolation & legacy policy:** Updated clients (including host loopback) include `payload.matchNumber`. The authority rejects malformed (`< 1` or non-integer) or mismatched `matchNumber` values with `MALFORMED_ACTION` / `STALE_MATCH` before engine execution. Legacy clients omitting `matchNumber` are accepted only on the first match (`matchNumber <= 1`) and rejected with `STALE_MATCH` on rematches (`matchNumber > 1`).

```json
{
  "v": 1,
  "type": "action",
  "seq": 6,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "matchNumber": 1,
    "actionType": "play_cards",
    "cardIds": ["d0_hearts_ace"],
    "declaredRank": "ace"
  }
}
```

### `return_to_lobby` (Authority → All Clients)
Broadcast by the Authority when the host returns the room to the lobby between matches (`gameStarted: false`). Clients clear match-specific `publicView`, `privateView`, `gameLog`, and pending actions while preserving room identity, players, and `reconnectToken`s.

```json
{
  "v": 1,
  "type": "return_to_lobby",
  "seq": 7,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "version": 3,
    "matchNumber": 1
  }
}
```

### `room_closed` (Authority → All Clients)
Sent by the Authority before closing transports when the host intentionally ends the room. Clients cancel automatic reconnection and pending actions.

```json
{
  "v": 1,
  "type": "room_closed",
  "seq": 8,
  "sessionId": "sess_123456",
  "playerId": "p_1",
  "payload": {
    "message": "Host ended the room."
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

## Phase LAT.1 — Opt-in latency diagnostics

Optional additive fields and messages (fully backwards-compatible with v1 clients):

- `state_update` payload may include `ackPlayerId` (String), `ackSeq` (int), and
  `ackActionType` (`play_cards` | `pass` | `challenge`) identifying the exact client
  action that triggered this state transition. Older clients ignore these fields.
- `ping` (client -> authority): `{ "pingId": "..." }`. Does not advance `lastClientSeq`
  or `stateVersion`.
- `pong` (authority -> client): `{ "pingId": "..." }` echoed immediately with the
  requesting client's `playerId` and `seq`. Older authorities that reject unknown types
  with `UNKNOWN_TYPE` or ignore them do not affect gameplay sequencing.

## Phase 3L.10 — Host-controlled card back designs

`config_update` payload includes an additive optional string field `cardBackId`
(default `"back_07"`). Only the host may set `cardBackId` before match start;
it is locked for the duration of the match, re-sent on reconnect/rematch, and
unknown or missing identifiers fall back safely to the default design.

## Phase 3L.11 — Private remaining card counts

`publicView.players[*].cardCount` is omitted (`null`) so opponents' remaining
hand sizes are never transmitted over the network or exposed to spectators and
dedicated Master Tables. Each player derives only their own remaining card count
locally from `privateView.hand.length`. `lastPlayCount`, `declaredRank`,
`pileCount`, and `lastChallengeSummary.pileSizeCollected` remain public.
Outdated clients that require a non-null `cardCount` in `publicView` are
incompatible by design.

## Phase 3L.13 — Authoritative match number for diagnostics reset

`state_update` payload includes an additive optional integer field `matchNumber`
(`1` on the first successful `startGame()` in a room, incremented by `1` on each
subsequent successful `startGame()` rematch, and omitted in pre-game/lobby states).

- Failed `startGame()` attempts never increment `matchNumber`.
- `matchNumber` remains stable across temporary disconnects, reconnect snapshots,
  and ordinary gameplay within the same match.
- Clients ignore stale `state_update` payloads with `matchNumber` lower than their
  current `matchNumber`.
- Legacy hosts that omit `matchNumber` remain compatible without crashing; reliable
  automatic rematch detection is unavailable when connected to a legacy host.
