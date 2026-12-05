import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/state/favorites_providers.dart';
import '../../data/tracks/online_track_writer.dart';
import '../../domain/contract/online_card.dart';
import '../online_data_providers.dart';

/// Adds an online track to Favorites or takes it out. The row of the track is
/// written first (idempotent), so a favourite never points at nothing.
class OnlineFavoriteAction {
  OnlineFavoriteAction(this._writer, this._favorites);

  final OnlineTrackWriter _writer;
  final FavoritesController _favorites;

  /// Throws [OnlineWriteRefused] when the plugin is gone; any other failure
  /// is the database's. Nothing is kept when it throws before the favourite
  /// write.
  Future<void> set(
    String installId,
    OnlineCard card, {
    required bool favorite,
  }) async {
    final ids = await _writer.upsertCards(installId, [card]);
    await _favorites.setFavorite(ids, favorite);
  }
}

final onlineFavoriteActionProvider = Provider<OnlineFavoriteAction>(
  (ref) => OnlineFavoriteAction(
    ref.watch(onlineTrackWriterProvider),
    ref.watch(favoritesControllerProvider),
  ),
);
