import '../browse/browse_key.dart';
import '../detail/detail_key.dart';
import '../paged/paged_key.dart';
import '../see_all/see_all_ref.dart';
import 'online_search_controller.dart' show SearchKey;

/// Which list a play started from, for the "playing" mark: a search results
/// page, one tab of a source page, an album / artist page or a Xem tất cả
/// page. Value equality.
sealed class OnlineListKey {
  const OnlineListKey();

  /// The install whose page the list is on.
  String get installId;
}

final class SearchListKey extends OnlineListKey {
  const SearchListKey(this.search);

  final SearchKey search;

  @override
  String get installId => search.installId;

  @override
  bool operator ==(Object other) =>
      other is SearchListKey && other.search == search;

  @override
  int get hashCode => Object.hash(SearchListKey, search);
}

final class BrowseListKey extends OnlineListKey {
  const BrowseListKey(this.page, this.tab);

  final BrowseKey page;
  final int tab;

  @override
  String get installId => page.installId;

  @override
  bool operator ==(Object other) =>
      other is BrowseListKey && other.page == page && other.tab == tab;

  @override
  int get hashCode => Object.hash(BrowseListKey, page, tab);
}

/// An album or artist page: its rows and its play-all queue share one mark.
final class DetailListKey extends OnlineListKey {
  const DetailListKey(this.detail);

  final DetailKey detail;

  @override
  String get installId => detail.browse.installId;

  @override
  bool operator ==(Object other) =>
      other is DetailListKey && other.detail == detail;

  @override
  int get hashCode => Object.hash(DetailListKey, detail);
}

/// A Xem tất cả page: its rows and its play-all queue share one mark.
final class SeeAllListKey extends OnlineListKey {
  const SeeAllListKey(this.ref, this.page);

  final SeeAllRef ref;
  final BrowseKey page;

  @override
  String get installId => page.installId;

  @override
  bool operator ==(Object other) =>
      other is SeeAllListKey && other.ref == ref && other.page == page;

  @override
  int get hashCode => Object.hash(SeeAllListKey, ref, page);
}

/// A paged page (a genre, a section's more page): its rows and its play-all
/// queue share one mark. [ownArtist] is the artist whose page opened it, so
/// the song menu there never links back to that artist.
final class PagedListKey extends OnlineListKey {
  const PagedListKey(this.page, {this.ownArtist});

  final PagedKey page;
  final String? ownArtist;

  @override
  String get installId => page.browse.installId;

  @override
  bool operator ==(Object other) =>
      other is PagedListKey &&
      other.page == page &&
      other.ownArtist == ownArtist;

  @override
  int get hashCode => Object.hash(PagedListKey, page, ownArtist);
}
