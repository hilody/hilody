import '../browse/browse_key.dart';
import '../detail/detail_key.dart';
import 'online_search_controller.dart' show SearchKey;

/// Which list a play started from, for the "playing" mark: a search results
/// page, one tab of a source page or an album / artist page. Value equality.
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
