import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/paged/paged_key.dart';
import 'package:kanaru/src/online/state/search/online_list_key.dart';
import 'package:kanaru/src/online/state/see_all/see_all_ref.dart';
import 'package:kanaru/src/online/ui/rows/online_row_actions.dart';

import '../source/source_page_support.dart' show pageKey;

void main() {
  test('the song menu on an artist\'s Xem tất cả names that artist', () {
    expect(
      ownArtistOf(
        SeeAllListKey(
          const DetailSeeAll(OnlineCardKind.artist, 'ar1', 0),
          pageKey,
        ),
      ),
      'ar1',
    );
  });

  test('an album\'s Xem tất cả names no artist', () {
    expect(
      ownArtistOf(
        SeeAllListKey(
          const DetailSeeAll(OnlineCardKind.album, 'al1', 0),
          pageKey,
        ),
      ),
      isNull,
    );
  });

  test('a tab\'s Xem tất cả and a tab list name no artist', () {
    expect(ownArtistOf(SeeAllListKey(const TabSeeAll(0, 0), pageKey)), isNull);
    expect(ownArtistOf(BrowseListKey(pageKey, 0)), isNull);
  });

  test('a paged page opened from an artist names that artist', () {
    final page = (
      browse: pageKey,
      script: const DeclaredScript('tab.js'),
      input: 'x',
    );
    expect(ownArtistOf(PagedListKey(page, ownArtist: 'ar1')), 'ar1');
    expect(ownArtistOf(PagedListKey(page)), isNull);
    expect(PagedListKey(page, ownArtist: 'a') == PagedListKey(page), isFalse);
  });
}
