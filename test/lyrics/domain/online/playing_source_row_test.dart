import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_row.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/package/install_id.dart'
    show isInstallIdShape;

LyricsSource _plugin(String id) => LyricsSource(
  id: id,
  name: id,
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
);

/// The list as the provider builds it.
List<LyricsSource> _list(List<LyricsSource> plugins) => [
  playingSourceRow,
  ...plugins,
];

void main() {
  test('the reserved id is not the shape of an install id', () {
    expect(isInstallIdShape(playingSourceId), isFalse);
    expect(isInstallIdShape(repoInstallId('https://r.example', 'x')), isTrue);
    expect(isInstallIdShape(fileInstallId('n', null)), isTrue);
  });

  group('sourcesForTrack', () {
    final item = SourceItem(installId: 'plugin-x', account: null, itemId: '1');
    final own = _plugin('plugin-x').withItem(item);

    test('the track source takes the place of the row, first', () {
      final out = sourcesForTrack(_list([_plugin('a'), _plugin('b')]), own);
      expect([for (final s in out) s.id], ['plugin-x', 'a', 'b']);
      expect(out.first.item, item);
    });

    test('drops the row when the track has no source', () {
      final out = sourcesForTrack(_list([_plugin('a')]), null);
      expect([for (final s in out) s.id], ['a']);
    });

    test('a removed source stands in the row', () {
      final removed = _plugin('gone').withItem(item);
      final out = sourcesForTrack(
        _list([_plugin('a')]),
        null,
        removed: removed,
      );
      expect([for (final s in out) s.id], ['gone', 'a']);
    });
  });
}
