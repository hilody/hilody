import '../../media/domain/library_keys.dart';
import '../domain/library_tabs.dart';

/// Locations of the library pages. Other modules (Now Playing, queue menus)
/// navigate through these instead of building paths themselves; the library
/// registers routes that match them exactly.
abstract final class LibraryLocations {
  static const root = '/library';

  /// Playlists root and one playlist (a ULID, or `favorites`).
  static const playlists = '/playlists';

  static String playlist(String uid) => '$playlists/$uid';

  /// The saved queues and one of them (a ULID). Static children of
  /// `/playlists`, so `queues` is never taken for a playlist id.
  static const savedQueues = '$playlists/queues';

  static String savedQueue(String uid) => '$savedQueues/$uid';

  /// Root page of one list: `/library/songs` … `/library/folders`.
  static String list(LibraryTab tab) => '$root/${tab.name}';

  static String album(AlbumKey key) => '$root/albums/${key.encode()}';

  static String artist(ArtistKey key) => '$root/artists/${key.encode()}';

  static String composer(ArtistKey key) => '$root/composers/${key.encode()}';

  static String genre(String genreKey) => '$root/genres/${encodeKey(genreKey)}';

  /// A null [languageKey] is the "unknown" group.
  static String language(String? languageKey) => languageKey == null
      ? '$root/languages/_unknown'
      : '$root/languages/${encodeKey(languageKey)}';
}
