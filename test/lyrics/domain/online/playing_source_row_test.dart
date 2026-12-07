import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_source_row.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/lyrics/domain/online/source_prefs.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/domain/package/install_id.dart'
    show isInstallIdShape;

LyricsSource _plugin(String id, {bool on = true}) => LyricsSource(
  id: id,
  name: id,
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: on,
);

/// The list as the provider builds it.
List<LyricsSource> _list(List<SourcePref> saved, List<LyricsSource> plugins) =>
    applySourcePrefs(withPlayingRow(saved), [playingSourceRow, ...plugins]);

List<(String, bool)> _ids(List<LyricsSource> list) => [
  for (final s in list) (s.id, s.enabled),
];

void main() {
  test('the reserved id is not the shape of an install id', () {
    expect(isInstallIdShape(playingSourceId), isFalse);
    expect(isInstallIdShape(repoInstallId('https://r.example', 'x')), isTrue);
    expect(isInstallIdShape(fileInstallId('n', null)), isTrue);
  });

  group('the whole list', () {
    final a = _plugin('a');
    final b = _plugin('b', on: false);

    test('empty: just the row, first and on', () {
      expect(_ids(_list(const [], const [])), [(playingSourceId, true)]);
    });

    test('saved without the row: the row is first and on', () {
      final list = _list(
        const [SourcePref('b', on: true), SourcePref('a', on: false)],
        [a, b],
      );
      expect(_ids(list), [(playingSourceId, true), ('b', true), ('a', false)]);
    });

    test('the row in the middle stays there with its switch', () {
      final list = _list(
        const [
          SourcePref('b', on: true),
          SourcePref(playingSourceId, on: false),
          SourcePref('a', on: true),
        ],
        [a, b],
      );
      expect(_ids(list), [('b', true), (playingSourceId, false), ('a', true)]);
    });

    test('the row after ids of uninstalled plugins', () {
      final list = _list(
        const [
          SourcePref('gone', on: true),
          SourcePref(playingSourceId, on: true),
          SourcePref('a', on: false),
        ],
        [a],
      );
      expect(_ids(list), [(playingSourceId, true), ('a', false)]);
    });

    test('a plugin that was never saved goes last', () {
      final list = _list(
        const [
          SourcePref('b', on: true),
          SourcePref(playingSourceId, on: true),
        ],
        [a, b],
      );
      expect(_ids(list), [('b', true), (playingSourceId, true), ('a', true)]);
    });

    test('a repeated or malformed entry does not duplicate the row', () {
      final saved = decodeSourcePrefs([
        {'id': playingSourceId, 'on': false},
        {'id': playingSourceId, 'on': true},
        {'id': 5, 'on': true},
        {'id': 'a'},
        {'id': 'b', 'on': true},
      ]);
      final list = _list(saved, [a, b]);
      expect(_ids(list), [(playingSourceId, false), ('b', true), ('a', true)]);
    });

    test('prefsOf stores the row with the plugins', () {
      final list = _list(const [SourcePref('b', on: true)], [a, b]);
      expect(prefsOf(list), const [
        SourcePref(playingSourceId, on: true),
        SourcePref('b', on: true),
        SourcePref('a', on: true),
      ]);
    });
  });

  group('sourcesForTrack', () {
    final item = SourceItem(installId: 'plugin-x', account: null, itemId: '1');
    final own = _plugin('plugin-x').withItem(item);

    test('replaces the row with the track source and keeps the row switch', () {
      final list = _list(
        const [
          SourcePref('b', on: true),
          SourcePref(playingSourceId, on: false),
        ],
        [_plugin('a'), _plugin('b')],
      );
      final out = sourcesForTrack(list, own);
      expect([for (final s in out) s.id], ['b', 'plugin-x', 'a']);
      expect(out[1].enabled, isFalse);
      expect(out[1].item, item);
      expect(out.any((s) => s.id == playingSourceId), isFalse);
    });

    test('drops the row when the track has no source', () {
      final out = sourcesForTrack(_list(const [], [_plugin('a')]), null);
      expect([for (final s in out) s.id], ['a']);
    });
  });
}
