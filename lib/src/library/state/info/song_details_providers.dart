import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../database/tables.dart' show SourceKind;
import '../../../media/domain/track_id.dart';
import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../data/info/song_details_query.dart';
import '../../domain/info/song_details.dart';
import '../cloud/cloud_play_touch.dart';

/// The same details for the Now Playing card. Showing it asks no server for
/// anything: only the info page refreshes.
final songCardDetailsProvider = StreamProvider.autoDispose
    .family<SongDetails?, TrackId>(
      (ref, id) => watchSongDetails(ref.watch(appDatabaseProvider), id),
    );

/// Live details of one track for the info page; lives as long as the page.
/// Null while the track is gone, hidden or remote.
final songDetailsProvider = StreamProvider.autoDispose
    .family<SongDetails?, TrackId>((ref, id) {
      final refresh = ref.watch(cloudSubsonicSongRefreshProvider);
      return watchSongDetails(ref.watch(appDatabaseProvider), id).map((
        details,
      ) {
        if (refresh != null && details?.cloudKind == SourceKind.subsonic) {
          refresh(id);
        }
        return details;
      });
    });

/// Settings key `library.song_info_show_empty`: the eye button of the info
/// page, showing rows that have no value. Off by default.
final Setting<bool> songInfoShowEmptySetting = Setting(
  'library.song_info_show_empty',
  false,
  decode: (json) =>
      json is bool ? json : throw const FormatException('not a bool'),
  encode: (v) => v,
);

final songInfoShowEmptyProvider = settingNotifierProvider(
  songInfoShowEmptySetting,
);
