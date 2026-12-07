import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_target.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

SourceItem _item(String id, {String install = 'plugin-a', String? account}) =>
    SourceItem(installId: install, account: account, itemId: id);

LookupTarget _target(SourceItem? item) => LookupTarget(
  trackId: const TrackId(1),
  query: const LyricsQuery(title: 'Song', artist: 'Artist'),
  artists: const ['Artist'],
  item: item,
);

LyricsSource _source(SourceItem? item) => LyricsSource(
  id: 'plugin-a',
  name: 'A',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
  item: item,
);

void main() {
  test('cache keys differ by install, account and item, and are stable', () {
    final keys = {
      _item('1').cacheKey,
      _item('2').cacheKey,
      _item('1', install: 'plugin-b').cacheKey,
      _item('1', account: 'me').cacheKey,
      _item('1', account: '').cacheKey,
    };
    expect(keys, hasLength(5));
    expect(_item('1').cacheKey, _item('1').cacheKey);
    // A separator inside a field cannot make two items one.
    expect(
      SourceItem(installId: 'a|b', account: null, itemId: 'c').cacheKey,
      isNot(SourceItem(installId: 'a', account: null, itemId: 'b|c').cacheKey),
    );
  });

  test('same tags, two ids: one tag key, two job keys', () {
    final one = _target(_item('1'));
    final two = _target(_item('2'));
    expect(one.cacheKey, two.cacheKey);
    expect(one.jobKey, isNot(two.jobKey));
    expect(_target(null).jobKey, startsWith(_target(null).cacheKey));
    expect(one.jobKey, contains(_item('1').cacheKey));
  });

  test('targets that differ only in the item are not equal', () {
    expect(_target(_item('1')), _target(_item('1')));
    expect(_target(_item('1')).hashCode, _target(_item('1')).hashCode);
    expect(_target(_item('1')), isNot(_target(_item('2'))));
    expect(_target(_item('1')), isNot(_target(null)));
  });

  test('sources that differ only in the item are not equal', () {
    expect(_source(_item('1')), _source(_item('1')));
    expect(_source(_item('1')).hashCode, _source(_item('1')).hashCode);
    expect(_source(_item('1')), isNot(_source(_item('2'))));
    expect(_source(_item('1')), isNot(_source(null)));
  });

  test('a switch change keeps the item', () {
    expect(_source(_item('1')).withEnabled(false).item, _item('1'));
  });
}
