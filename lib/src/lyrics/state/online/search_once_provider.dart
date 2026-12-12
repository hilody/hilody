import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';

/// The songs the user asked to look up online while the automatic search is
/// off ("Tìm trực tuyến"). Kept for this run of the app only; the setting
/// stays as it is and no other song is searched.
class LyricsSearchOnce extends Notifier<Set<TrackId>> {
  @override
  Set<TrackId> build() => const {};

  void add(TrackId id) {
    if (!state.contains(id)) state = {...state, id};
  }
}

final lyricsSearchOnceProvider =
    NotifierProvider<LyricsSearchOnce, Set<TrackId>>(LyricsSearchOnce.new);
