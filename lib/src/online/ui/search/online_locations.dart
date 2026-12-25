import '../../domain/contract/item_ref.dart';
import '../../state/see_all/see_all_ref.dart';

/// Paths of the online pages. Used only inside `online/`.
abstract final class OnlineLocations {
  static const root = '/online';

  /// Input page of one install; [q] pre-fills the field (a recent search
  /// sent back to the box).
  static String input(String installId, {String? q}) {
    final base = '$root/search/${Uri.encodeComponent(installId)}';
    return q == null || q.isEmpty
        ? base
        : '$base?q=${Uri.encodeQueryComponent(q)}';
  }

  /// Results of [q] for one install. [open]: [q] is a link and the page goes
  /// on to what it stands for.
  static String results(String installId, String q, {bool open = false}) =>
      '${input(installId)}/results?q=${Uri.encodeQueryComponent(q)}'
      '${open ? '&open=1' : ''}';

  /// Route patterns under `/online` of the album, playlist and artist pages;
  /// `:id` is the plugin's id, encoded once by the location.
  static const albumPattern = 'source/:installId/album/:id';
  static const playlistPattern = 'source/:installId/playlist/:id';
  static const artistPattern = 'source/:installId/artist/:id';
  static const seeAllPattern = 'source/:installId/more';

  /// The Thể loại page and one genre's page; the genre's input is the `in`
  /// query.
  static const genresPattern = 'source/:installId/genres';
  static const genrePattern = 'source/:installId/genre';

  /// The album page of [id] on one install. The id is one path part, so `/`,
  /// `%`, `?` and `#` in it stay inside it; the router decodes it once.
  static String album(String installId, String id) =>
      '$root/source/${Uri.encodeComponent(installId)}/album/${encodeItemId(id)}';

  /// The playlist page of [id] on one install.
  static String playlist(String installId, String id) =>
      '$root/source/${Uri.encodeComponent(installId)}/playlist/${encodeItemId(id)}';

  /// The artist page of [id] on one install.
  static String artist(String installId, String id) =>
      '$root/source/${Uri.encodeComponent(installId)}/artist/${encodeItemId(id)}';

  /// The Xem tất cả page of [ref] on one install; the query names the owner.
  static String seeAll(String installId, SeeAllRef ref) =>
      '$root/source/${Uri.encodeComponent(installId)}/more?'
      '${Uri(queryParameters: ref.toQuery()).query}';

  /// The Thể loại page of one install.
  static String genres(String installId) =>
      '$root/source/${Uri.encodeComponent(installId)}/genres';

  /// The page of the genre with [input] on one install.
  static String genre(String installId, String input) =>
      '$root/source/${Uri.encodeComponent(installId)}/genre?'
      '${Uri(queryParameters: {'in': input}).query}';
}
