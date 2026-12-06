import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/contract_limits.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/see_all/see_all_ref.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';

/// The query the router hands over for [ref]'s location.
Map<String, String> _queryOf(SeeAllRef ref) =>
    Uri.parse(OnlineLocations.seeAll('id-demo', ref)).queryParameters;

void main() {
  group('round trip', () {
    const ids = [
      'plain',
      'a/b',
      '100%',
      '%2F',
      'what?',
      'a#b',
      'a+b',
      'a&b=c',
      'two words',
      'Đừng làm trái tim anh đau',
      '日本語',
    ];
    for (final id in ids) {
      for (final kind in [
        OnlineCardKind.album,
        OnlineCardKind.playlist,
        OnlineCardKind.artist,
      ]) {
        test('${kind.name} id "$id"', () {
          final ref = DetailSeeAll(kind, id, 3);
          expect(seeAllRefOf(_queryOf(ref)), ref);
        });
      }
    }

    for (final input in ['lofi', 'a/b', 'what?', 'a&b=c', '日本語', '{"id":1}']) {
      test('genre input "$input"', () {
        final ref = GenreSeeAll(input, 2);
        expect(seeAllRefOf(_queryOf(ref)), ref);
      });
    }

    test('a genre input of exactly 8 KiB is kept', () {
      final ref = GenreSeeAll('x' * 8192, 0);
      expect(seeAllRefOf(_queryOf(ref)), ref);
    });

    for (final q in ['the weeknd', 'a&b=c', '100%', 'a+b', '日本語', 'x?y#z']) {
      test('search query "$q"', () {
        final ref = SearchSeeAll(q, 2);
        expect(seeAllRefOf(_queryOf(ref)), ref);
      });
    }

    test('a search query of exactly the limit is kept', () {
      final ref = SearchSeeAll('x' * maxQueryRunes, 0);
      expect(seeAllRefOf(_queryOf(ref)), ref);
    });

    test('tab', () {
      const ref = TabSeeAll(19, 19);
      expect(seeAllRefOf(_queryOf(ref)), ref);
    });
  });

  group('refused', () {
    final bad = <String, Map<String, String>>{
      'no from': {'tab': '0', 's': '0'},
      'unknown from': {'from': 'track', 'id': 'x', 's': '0'},
      'detail without id': {'from': 'album', 's': '0'},
      'genre without input': {'from': 'genre', 's': '0'},
      'genre empty input': {'from': 'genre', 'in': '', 's': '0'},
      'genre input over 8 KiB': {'from': 'genre', 'in': 'x' * 8193, 's': '0'},
      'genre section 20': {'from': 'genre', 'in': 'x', 's': '20'},
      'search without q': {'from': 'search', 's': '0'},
      'search empty q': {'from': 'search', 'q': '', 's': '0'},
      'search blank q': {'from': 'search', 'q': '  ', 's': '0'},
      'search q over the limit': {
        'from': 'search',
        'q': 'x' * (maxQueryRunes + 1),
        's': '0',
      },
      'search section 20': {'from': 'search', 'q': 'x', 's': '20'},
      'tab 20': {'from': 'tab', 'tab': '20', 's': '0'},
      'section 20': {'from': 'tab', 'tab': '0', 's': '20'},
      'negative tab': {'from': 'tab', 'tab': '-1', 's': '0'},
      'negative section': {'from': 'tab', 'tab': '0', 's': '-1'},
      'missing tab': {'from': 'tab', 's': '0'},
      'missing section': {'from': 'tab', 'tab': '0'},
      'not a number': {'from': 'tab', 'tab': 'a', 's': '0'},
      'signed': {'from': 'tab', 'tab': '+1', 's': '0'},
      'artist without id': {'from': 'artist', 's': '0'},
      'artist empty id': {'from': 'artist', 'id': '', 's': '0'},
      'artist id with a control char': {
        'from': 'artist',
        'id': 'a\nb',
        's': '0',
      },
      'artist id too long': {'from': 'artist', 'id': 'a' * 201, 's': '0'},
    };
    bad.forEach((name, query) {
      test(name, () => expect(seeAllRefOf(query), isNull));
    });
  });

  test('equal refs are equal and hash alike', () {
    expect(const TabSeeAll(1, 2), const TabSeeAll(1, 2));
    expect(const TabSeeAll(1, 2).hashCode, const TabSeeAll(1, 2).hashCode);
    expect(
      const DetailSeeAll(OnlineCardKind.artist, 'a', 2),
      const DetailSeeAll(OnlineCardKind.artist, 'a', 2),
    );
    expect(
      const DetailSeeAll(OnlineCardKind.artist, 'a', 2).hashCode,
      const DetailSeeAll(OnlineCardKind.artist, 'a', 2).hashCode,
    );
    expect(const GenreSeeAll('a', 2), const GenreSeeAll('a', 2));
    expect(
      const GenreSeeAll('a', 2).hashCode,
      const GenreSeeAll('a', 2).hashCode,
    );
    expect(const GenreSeeAll('a', 2), isNot(const GenreSeeAll('b', 2)));
    expect(
      const GenreSeeAll('a', 2),
      isNot(const DetailSeeAll(OnlineCardKind.artist, 'a', 2)),
    );
    expect(const SearchSeeAll('a', 2), const SearchSeeAll('a', 2));
    expect(
      const SearchSeeAll('a', 2).hashCode,
      const SearchSeeAll('a', 2).hashCode,
    );
    expect(const SearchSeeAll('a', 2), isNot(const SearchSeeAll('b', 2)));
    expect(const SearchSeeAll('a', 2), isNot(const GenreSeeAll('a', 2)));
    expect(const TabSeeAll(1, 2), isNot(const TabSeeAll(2, 1)));
    expect(
      const TabSeeAll(0, 0),
      isNot(const DetailSeeAll(OnlineCardKind.artist, '0', 0)),
    );
  });

  test('the location is one path part and a query', () {
    expect(
      OnlineLocations.seeAll('id-demo', const TabSeeAll(1, 2)),
      '/online/source/id-demo/more?from=tab&tab=1&s=2',
    );
  });

  test('the genre location names the input and the section', () {
    expect(
      OnlineLocations.seeAll('id-demo', const GenreSeeAll('lofi', 1)),
      '/online/source/id-demo/more?from=genre&in=lofi&s=1',
    );
  });
}
