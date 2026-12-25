import '../cancel_token.dart';
import '../result.dart';
import 'browse/cloud_cards.dart';
import 'source_error.dart';

/// Implemented exactly by the providers of a source whose
/// `CloudSourceTraits.refreshesSongs` is true.
abstract interface class SongRefreshProvider {
  /// Everything the server says now about one song.
  ///
  /// The item has the asked [locator], non-null `serverTags`, and a non-null
  /// `revision` that changes whenever a tag changes, also when the server
  /// leaves optional fields out. Its `accountUid` may be empty.
  Future<Result<CloudSongItem, SourceError>> fetchSong(
    String locator, {
    required CancelToken cancel,
  });
}
