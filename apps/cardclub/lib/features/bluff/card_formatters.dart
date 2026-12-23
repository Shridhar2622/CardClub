import 'package:shared_models/shared_models.dart';

/// Returns the short display label for a [Rank] (`A`, `2`..`10`, `J`, `Q`, `K`).
String rankShortLabel(Rank rank) {
  return switch (rank) {
    Rank.ace => 'A',
    Rank.two => '2',
    Rank.three => '3',
    Rank.four => '4',
    Rank.five => '5',
    Rank.six => '6',
    Rank.seven => '7',
    Rank.eight => '8',
    Rank.nine => '9',
    Rank.ten => '10',
    Rank.jack => 'J',
    Rank.queen => 'Q',
    Rank.king => 'K',
  };
}

/// Returns the Unicode suit glyph for a [Suit].
String suitGlyph(Suit suit) {
  return switch (suit) {
    Suit.spades => '♠',
    Suit.hearts => '♥',
    Suit.diamonds => '♦',
    Suit.clubs => '♣',
  };
}

/// Returns whether [suit] is traditionally red (`hearts` or `diamonds`).
bool isRedSuit(Suit suit) => suit == Suit.hearts || suit == Suit.diamonds;

/// A public declaration, regardless of the cards actually played.
String rankClaim(Rank rank, int count) {
  final name = rank.name;
  final title = '${name[0].toUpperCase()}${name.substring(1)}';
  final suffix = count == 1
      ? ''
      : rank == Rank.six
      ? 'es'
      : 's';
  return '$count $title$suffix';
}
