import 'package:cardclub/features/role_select/home_card_fan.dart';
import 'package:shared_models/shared_models.dart';

/// Entry context for [GameLibraryScreen].
enum GameLibraryContext {
  /// Host picking a game for an active multiplayer room.
  multiplayer,

  /// Player browsing games offline from the homepage.
  explore,
}

/// Lightweight game metadata shared across the library and details views.
class CardGameInfo {
  /// Creates game metadata.
  const CardGameInfo({
    required this.id,
    required this.title,
    required this.shortDescription,
    required this.fullDescription,
    required this.playerSummary,
    required this.previewCards,
    this.cascadePreview = false,
  });

  /// Stable game identifier.
  final String id;

  /// Display title.
  final String title;

  /// Concise one-line description for library cards.
  final String shortDescription;

  /// Expanded summary for the details view.
  final String fullDescription;

  /// Supported player range derived from engine rules.
  final String playerSummary;

  /// Three sprite cards used for the game's preview artwork.
  final List<PlayingCard> previewCards;

  /// Whether the preview uses an asymmetric cascade.
  final bool cascadePreview;
}

/// Available CardClub games.
class GameCatalog {
  const GameCatalog._();

  /// Bluff metadata matching [BluffEngine] (`2+` players).
  static const CardGameInfo bluff = CardGameInfo(
    id: 'bluff',
    title: 'Bluff',
    shortDescription: 'Play face-down cards, declare a rank, and call bluffs.',
    fullDescription: 'Empty your hand first by playing cards face down and declaring their rank. Tell the truth or bluff—any player can challenge your claim on their turn.',
    playerSummary: '2+ players',
    previewCards: HomeCardFan.bluffCards,
    cascadePreview: true,
  );

  /// All currently implemented games.
  static const List<CardGameInfo> games = <CardGameInfo>[bluff];

  /// Looks up a game by [id], returning `null` if unknown.
  static CardGameInfo? byId(String? id) {
    for (final game in games) {
      if (game.id == id) return game;
    }
    return null;
  }
}
