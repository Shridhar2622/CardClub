/// Standard playing-card suits, independent of visual theme.
enum Suit {
  spades,
  hearts,
  diamonds,
  clubs,
}

/// Standard playing-card ranks, independent of visual theme.
enum Rank {
  ace,
  two,
  three,
  four,
  five,
  six,
  seven,
  eight,
  nine,
  ten,
  jack,
  queen,
  king,
}

/// Pure-Dart playing card with a unique [cardId] per physical deck copy.
class PlayingCard {
  /// Creates an immutable playing card.
  const PlayingCard({
    required this.cardId,
    required this.suit,
    required this.rank,
  });

  /// Deserializes a [PlayingCard] from JSON.
  factory PlayingCard.fromJson(Map<String, dynamic> json) {
    return PlayingCard(
      cardId: json['cardId'] as String,
      suit: Suit.values.byName(json['suit'] as String),
      rank: Rank.values.byName(json['rank'] as String),
    );
  }

  /// Unique identifier across all decks in a session (e.g. `d0_spades_ace`).
  final String cardId;

  /// Card suit.
  final Suit suit;

  /// Card rank.
  final Rank rank;

  /// Serializes this card to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'cardId': cardId,
        'suit': suit.name,
        'rank': rank.name,
      };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PlayingCard &&
            other.cardId == cardId &&
            other.suit == suit &&
            other.rank == rank;
  }

  @override
  int get hashCode => Object.hash(cardId, suit, rank);

  @override
  String toString() => 'PlayingCard($cardId: ${rank.name} of ${suit.name})';
}
