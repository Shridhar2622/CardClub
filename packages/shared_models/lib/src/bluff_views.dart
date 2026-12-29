import 'package:shared_models/src/card.dart';

/// Totals derived exclusively from public actions, keyed by seat ID.
class BluffStats {
  const BluffStats.empty()
      : turns = 0,
        largestPile = 0,
        played = const {},
        challenges = const {},
        catches = const {};

  BluffStats(
      {required this.turns,
      required this.largestPile,
      required Map<String, int> played,
      required Map<String, int> challenges,
      required Map<String, int> catches})
      : played = Map.unmodifiable(played),
        challenges = Map.unmodifiable(challenges),
        catches = Map.unmodifiable(catches);

  final int turns, largestPile;
  final Map<String, int> played, challenges, catches;

  factory BluffStats.fromJson(Map<String, dynamic> json) => BluffStats(
        turns: json['turns'] as int,
        largestPile: json['largestPile'] as int,
        played: (json['played'] as Map).cast<String, int>(),
        challenges: (json['challenges'] as Map).cast<String, int>(),
        catches: (json['catches'] as Map).cast<String, int>(),
      );

  Map<String, dynamic> toJson() => {
        'turns': turns,
        'largestPile': largestPile,
        'played': played,
        'challenges': challenges,
        'catches': catches
      };
}

/// Circular turn order around the table.
enum TurnDirection {
  clockwise,
  anticlockwise,
}

/// Public seat summary for a single player (remaining hand count is omitted
/// for privacy).
class BluffPlayerSummary {
  /// Creates a player summary.
  const BluffPlayerSummary({
    required this.playerId,
    this.cardCount,
  });

  /// Deserializes a [BluffPlayerSummary] from JSON.
  factory BluffPlayerSummary.fromJson(Map<String, dynamic> json) {
    return BluffPlayerSummary(
      playerId: json['playerId'] as String,
      cardCount: (json['cardCount'] as num?)?.toInt(),
    );
  }

  /// Player identifier.
  final String playerId;

  /// Deprecated public field, omitted (`null`) when remaining counts are private.
  final int? cardCount;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerId': playerId,
        if (cardCount != null) 'cardCount': cardCount,
      };
}

/// Public summary of the most recent challenge (contains zero card identities).
class BluffChallengeSummary {
  /// Creates a public challenge summary.
  const BluffChallengeSummary({
    required this.challengerId,
    required this.challengedPlayerId,
    required this.wasBluff,
    required this.pileSizeCollected,
    required this.nextTurnPlayerId,
  });

  /// Deserializes from JSON.
  factory BluffChallengeSummary.fromJson(Map<String, dynamic> json) {
    return BluffChallengeSummary(
      challengerId: json['challengerId'] as String,
      challengedPlayerId: json['challengedPlayerId'] as String,
      wasBluff: json['wasBluff'] as bool,
      pileSizeCollected: (json['pileSizeCollected'] as num).toInt(),
      nextTurnPlayerId: json['nextTurnPlayerId'] as String,
    );
  }

  /// Player who initiated the challenge.
  final String challengerId;

  /// Player whose play was challenged.
  final String challengedPlayerId;

  /// `true` if the challenged play contained at least one non-matching card.
  final bool wasBluff;

  /// Number of cards collected from the pile by the losing party.
  final int pileSizeCollected;

  /// Player who receives the next turn after resolution.
  final String nextTurnPlayerId;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'challengerId': challengerId,
        'challengedPlayerId': challengedPlayerId,
        'wasBluff': wasBluff,
        'pileSizeCollected': pileSizeCollected,
        'nextTurnPlayerId': nextTurnPlayerId,
      };
}

/// Private challenge reveal visible ONLY to the challenger.
class BluffChallengeReveal {
  /// Creates a private challenge reveal.
  const BluffChallengeReveal({
    required this.challengerId,
    required this.challengedPlayerId,
    required this.declaredRank,
    required this.revealedCards,
    required this.wasBluff,
    required this.pileSizeCollected,
  });

  /// Deserializes from JSON.
  factory BluffChallengeReveal.fromJson(Map<String, dynamic> json) {
    final rawCards = json['revealedCards'] as List<dynamic>;
    return BluffChallengeReveal(
      challengerId: json['challengerId'] as String,
      challengedPlayerId: json['challengedPlayerId'] as String,
      declaredRank: Rank.values.byName(json['declaredRank'] as String),
      revealedCards: rawCards
          .cast<Map<String, dynamic>>()
          .map(PlayingCard.fromJson)
          .toList(growable: false),
      wasBluff: json['wasBluff'] as bool,
      pileSizeCollected: (json['pileSizeCollected'] as num).toInt(),
    );
  }

  /// Challenger who receives this private reveal.
  final String challengerId;

  /// Player whose play was challenged.
  final String challengedPlayerId;

  /// Rank declared on the challenged play.
  final Rank declaredRank;

  /// Actual cards played in the challenged play.
  final List<PlayingCard> revealedCards;

  /// Whether the play was a bluff.
  final bool wasBluff;

  /// Number of cards collected from the pile.
  final int pileSizeCollected;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'challengerId': challengerId,
        'challengedPlayerId': challengedPlayerId,
        'declaredRank': declaredRank.name,
        'revealedCards': revealedCards.map((c) => c.toJson()).toList(),
        'wasBluff': wasBluff,
        'pileSizeCollected': pileSizeCollected,
      };
}

/// Public table projection for Bluff (`publicView()`).
class BluffPublicView {
  /// Creates a public table view.
  const BluffPublicView({
    this.stats = const BluffStats.empty(),
    this.durationMs,
    required this.playerIds,
    required this.direction,
    required this.players,
    required this.currentTurnPlayerId,
    required this.isOpeningPlay,
    required this.pileCount,
    required this.declaredRank,
    required this.requiredCardCount,
    required this.lastPlayedByPlayerId,
    required this.lastPlayCount,
    required this.firstPasserId,
    required this.consecutivePasses,
    required this.pendingWinnerPlayerId,
    required this.winnerPlayerId,
    required this.lastChallengeSummary,
  });

  /// Deserializes from JSON.
  factory BluffPublicView.fromJson(Map<String, dynamic> json) {
    final rawPlayers = json['players'] as List<dynamic>;
    final rawDeclared = json['declaredRank'] as String?;
    final rawSummary = json['lastChallengeSummary'] as Map<String, dynamic>?;
    return BluffPublicView(
      stats: json['stats'] == null
          ? const BluffStats.empty()
          : BluffStats.fromJson(json['stats'] as Map<String, dynamic>),
      durationMs: json['durationMs'] as int?,
      playerIds: (json['playerIds'] as List<dynamic>).cast<String>(),
      direction: TurnDirection.values.byName(json['direction'] as String),
      players: rawPlayers
          .cast<Map<String, dynamic>>()
          .map(BluffPlayerSummary.fromJson)
          .toList(growable: false),
      currentTurnPlayerId: json['currentTurnPlayerId'] as String?,
      isOpeningPlay: json['isOpeningPlay'] as bool,
      pileCount: (json['pileCount'] as num).toInt(),
      declaredRank:
          rawDeclared != null ? Rank.values.byName(rawDeclared) : null,
      requiredCardCount: (json['requiredCardCount'] as num?)?.toInt(),
      lastPlayedByPlayerId: json['lastPlayedByPlayerId'] as String?,
      lastPlayCount: (json['lastPlayCount'] as num).toInt(),
      firstPasserId: json['firstPasserId'] as String?,
      consecutivePasses: (json['consecutivePasses'] as num).toInt(),
      pendingWinnerPlayerId: json['pendingWinnerPlayerId'] as String?,
      winnerPlayerId: json['winnerPlayerId'] as String?,
      lastChallengeSummary: rawSummary != null
          ? BluffChallengeSummary.fromJson(rawSummary)
          : null,
    );
  }

  /// Ordered seat IDs around the table.
  final List<String> playerIds;

  /// Configured turn direction.
  final TurnDirection direction;

  /// Public card counts per player.
  final List<BluffPlayerSummary> players;

  /// Player whose turn it is (`null` during opening play or after game over).
  final String? currentTurnPlayerId;

  /// `true` before the very first play of the game (any player may initiate).
  final bool isOpeningPlay;

  /// Total face-down cards currently in the center pile.
  final int pileCount;

  /// Declared rank for the current pile (`null` if pile is empty).
  final Rank? declaredRank;

  /// Legacy v1 field. Flexible-count authorities send null.
  final int? requiredCardCount;

  /// Player who made the most recent play on the current pile.
  final String? lastPlayedByPlayerId;

  /// Number of cards in the most recent play.
  final int lastPlayCount;

  /// Remembered first passer in the current passing sequence.
  final String? firstPasserId;

  /// Number of consecutive passes since the last play.
  final int consecutivePasses;

  /// Player who played their last card(s) and is awaiting challenge check.
  final String? pendingWinnerPlayerId;

  /// Winning player ID once the game is finished.
  final String? winnerPlayerId;

  /// Public summary of the most recent challenge (if any).
  final BluffChallengeSummary? lastChallengeSummary;
  final BluffStats stats;
  final int? durationMs;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerIds': playerIds,
        'direction': direction.name,
        'players': players.map((p) => p.toJson()).toList(),
        'currentTurnPlayerId': currentTurnPlayerId,
        'isOpeningPlay': isOpeningPlay,
        'pileCount': pileCount,
        'declaredRank': declaredRank?.name,
        'requiredCardCount': requiredCardCount,
        'lastPlayedByPlayerId': lastPlayedByPlayerId,
        'lastPlayCount': lastPlayCount,
        'firstPasserId': firstPasserId,
        'consecutivePasses': consecutivePasses,
        'pendingWinnerPlayerId': pendingWinnerPlayerId,
        'winnerPlayerId': winnerPlayerId,
        'lastChallengeSummary': lastChallengeSummary?.toJson(),
        'stats': stats.toJson(),
        if (durationMs != null) 'durationMs': durationMs,
      };
}

/// Private player projection for Bluff (`viewFor(playerId)`).
class BluffPlayerView {
  /// Creates a private player view.
  const BluffPlayerView({
    required this.playerId,
    required this.publicView,
    required this.hand,
    required this.lastChallengeReveal,
  });

  /// Deserializes from JSON.
  factory BluffPlayerView.fromJson(Map<String, dynamic> json,
      {BluffPublicView? table}) {
    final rawHand = json['hand'] as List<dynamic>;
    final rawReveal = json['lastChallengeReveal'] as Map<String, dynamic>?;
    return BluffPlayerView(
      playerId: json['playerId'] as String,
      publicView: table ??
          BluffPublicView.fromJson(
            json['publicView'] as Map<String, dynamic>,
          ),
      hand: rawHand
          .cast<Map<String, dynamic>>()
          .map(PlayingCard.fromJson)
          .toList(growable: false),
      lastChallengeReveal:
          rawReveal != null ? BluffChallengeReveal.fromJson(rawReveal) : null,
    );
  }

  /// Target player ID.
  final String playerId;

  /// Embedded public table view.
  final BluffPublicView publicView;

  /// Private hand belonging exclusively to [playerId].
  final List<PlayingCard> hand;

  /// Challenged card identities, visible ONLY when [playerId] was the challenger.
  final BluffChallengeReveal? lastChallengeReveal;

  /// Serializes to JSON.
  Map<String, dynamic> toJson({Map<String, dynamic>? publicJson}) =>
      <String, dynamic>{
        'playerId': playerId,
        'publicView': publicJson ?? publicView.toJson(),
        'hand': hand.map((c) => c.toJson()).toList(),
        'lastChallengeReveal': lastChallengeReveal?.toJson(),
      };
}
