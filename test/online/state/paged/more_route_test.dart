import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/contract_limits.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/paged/more_route.dart';
import 'package:hilody/src/online/state/paged/paged_key.dart';

MoreRoute _route({
  String script = 'more',
  String input = 'tok',
  String title = 'Top Songs',
  bool grid = false,
  bool artists = false,
  String? ownArtist,
  ({OnlineCardKind kind, String name})? owner,
}) => MoreRoute(
  script: DeclaredScript(script),
  input: input,
  title: title,
  grid: grid,
  artists: artists,
  ownArtist: ownArtist,
  owner: owner,
);

/// What the router hands over: [toQuery] through a URI and back.
Map<String, String> _viaUri(MoreRoute r) =>
    Uri.parse('/p?${Uri(queryParameters: r.toQuery()).query}').queryParameters;

void main() {
  group('round trip', () {
    test('keeps every field', () {
      final r = _route(grid: true, ownArtist: 'UC1');
      expect(moreRouteOf(_viaUri(r)), r);
    });

    test('keeps a grid of artists', () {
      final r = _route(grid: true, artists: true);
      expect(moreRouteOf(_viaUri(r)), r);
    });

    test('an 8 KiB input with reserved characters survives', () {
      const chunk = '+ % & " { } # = ? ';
      final input = (chunk * 500).substring(0, 8192);
      final r = _route(input: input);
      expect(moreRouteOf(_viaUri(r))?.input, input);
    });

    test('a missing input is empty', () {
      final r = moreRouteOf({'sc': 'more', 't': 'Hot'});
      expect(r?.input, '');
    });
  });

  group('rejected', () {
    final ok = {'sc': 'more', 'in': 'x', 't': 'Hot'};

    for (final sc in [
      '../x',
      'a' * 65,
      '',
      'music.genre',
      'music.stream',
      'music.search',
      'music.artist',
    ]) {
      test('script "$sc"', () {
        expect(moreRouteOf({...ok, 'sc': sc}), isNull);
      });
    }

    test('no script', () => expect(moreRouteOf({'t': 'Hot'}), isNull));

    test('an input over 8 KiB', () {
      expect(moreRouteOf({...ok, 'in': 'x' * 8193}), isNull);
      expect(moreRouteOf({...ok, 'in': 'x' * 8192}), isNotNull);
    });

    test('an empty or missing title', () {
      expect(moreRouteOf({...ok, 't': '  '}), isNull);
      expect(moreRouteOf({'sc': 'more'}), isNull);
    });

    test('a title over 100 characters', () {
      expect(moreRouteOf({...ok, 't': 'é' * 101}), isNull);
      expect(moreRouteOf({...ok, 't': 'é' * 100}), isNotNull);
    });

    test('a grid hint other than 1', () {
      expect(moreRouteOf({...ok, 'g': '0'}), isNull);
      expect(moreRouteOf({...ok, 'g': 'true'}), isNull);
    });

    test('a bad artist id', () {
      expect(moreRouteOf({...ok, 'ar': ''}), isNull);
      expect(moreRouteOf({...ok, 'ar': 'https://x.test/a'}), isNull);
    });
  });

  test('the title is trimmed', () {
    expect(moreRouteOf({'sc': 'more', 't': '  Hot  '})?.title, 'Hot');
  });

  group('owner page', () {
    final ok = {'sc': 'more', 'in': 'x', 't': 'Hot'};

    test('round-trips names with reserved and Vietnamese characters', () {
      for (final name in [
        'Sơn Tùng M-TP',
        'Tom & Jerry',
        'C# 100%',
        'Beyoncé · Lemonade',
        'a=b?c+d /e',
      ]) {
        for (final kind in [
          OnlineCardKind.artist,
          OnlineCardKind.album,
          OnlineCardKind.playlist,
        ]) {
          final r = _route(ownArtist: 'UC1', owner: (kind: kind, name: name));
          final back = moreRouteOf(_viaUri(r));
          expect(back?.owner, (kind: kind, name: name));
          expect(back, r);
        }
      }
    });

    test('an old link has no owner and still opens', () {
      final r = moreRouteOf({...ok, 'ar': 'UC1'});
      expect(r, isNotNull);
      expect(r!.owner, isNull);
    });

    test('a bad or half owner is dropped, the page still opens', () {
      for (final q in [
        {'ok': 'album'},
        {'on': 'X'},
        {'ok': 'track', 'on': 'X'},
        {'ok': 'bogus', 'on': 'X'},
        {'ok': 'album', 'on': '   '},
        {'ok': 'album', 'on': 'é' * (maxTitleRunes + 1)},
        {'ok': 'album', 'on': 'a\nb'},
        {'ok': 'album', 'on': 'a\u0000b'},
      ]) {
        final r = moreRouteOf({...ok, ...q});
        expect(r, isNotNull, reason: '$q');
        expect(r!.owner, isNull, reason: '$q');
      }
    });

    test('a page title of the longest length survives the route', () {
      // Page titles may have maxTitleRunes characters, section titles fewer.
      final name = 'é' * maxTitleRunes;
      final r = _route(owner: (kind: OnlineCardKind.album, name: name));
      expect(moreRouteOf(_viaUri(r))?.owner, (
        kind: OnlineCardKind.album,
        name: name,
      ));
      final long = 'é' * 150;
      expect(
        moreRouteOf({...ok, 'ok': 'album', 'on': long})?.owner?.name,
        long,
      );
    });

    test('the owner name is trimmed', () {
      final r = moreRouteOf({...ok, 'ok': 'artist', 'on': '  The Weeknd '});
      expect(r?.owner, (kind: OnlineCardKind.artist, name: 'The Weeknd'));
    });

    test('the owner is no part of the page identity', () {
      final a = _route(owner: (kind: OnlineCardKind.artist, name: 'A'));
      final b = _route(owner: (kind: OnlineCardKind.album, name: 'B'));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });
}
