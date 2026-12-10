import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/most_played/most_played_rows.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/library/domain/history/history_models.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/track_cover.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:flutter/widgets.dart';

import 'library_rows_rig.dart';
import 'library_rows_playing.dart' show rowsPlaying;

/// Rows in column style: the real row widgets (album rows, Most played rows)
/// under a [KRowNumberStyleScope] set by the test, so the rows are checked on
/// their own. The setting and the app root's scope are checked by the number
/// style self-check.
Future<void> columnStates(RowsRig r) async {
  final infos = await r.infos([...rowsAlbumTracks, rowsNoArtist]);
  final album = infos.take(4).toList();
  final ids = [for (final t in album) t.id];
  const playContext = PlayContext(PlayContextKind.album);

  Widget albumRows({TrackInfo? missing}) => KRowNumberStyleScope(
    style: KRowNumberStyle.column,
    child: SingleChildScrollView(
      child: Column(
        children: [
          for (final (i, t) in album.indexed)
            SongTile(
              key: ValueKey('col-${t.id.value}'),
              info: t,
              index: i,
              ids: ids,
              playContext: playContext,
              showNumber: true,
              showAlbum: false,
              numberMax: 101,
              unavailable: missing != null && missing.id == t.id,
            ),
        ],
      ),
    ),
  );

  void expectColumn(String state) {
    expect(
      r.ov(find.byKey(KMediaCard.numberColumnKey)),
      findsNWidgets(4),
      reason: '$state: a number column on every row, the unnumbered one empty',
    );
    expect(r.ov(find.byKey(KMediaCard.numberBadgeKey)), findsNothing);
    expect(
      r.ov(find.byType(TrackCover)),
      findsNothing,
      reason: '$state: no cover is built in column style',
    );
  }

  // Album rows, plain and at 200 % text (three-digit number).
  var remove = r.overlay(albumRows());
  try {
    await r.settle();
    expectColumn('album');
    for (final c in r.tester.widgetList<KMediaCard>(
      r.ov(find.byType(KMediaCard)),
    )) {
      expect(c.line3, isNull, reason: 'album rows have no third line');
    }
    expect(
      find.semantics.byLabel(RegExp(r'(^|\n)101\.($|\n)')),
      findsOneWidget,
      reason: 'the number is read as "101."',
    );
    final height = r.tester.getSize(r.ov(find.byType(KMediaCard)).first).height;
    for (var i = 1; i < 4; i++) {
      expect(
        r.tester.getSize(r.ov(find.byType(KMediaCard)).at(i)).height,
        height,
        reason: 'row $i has the height of the first (numbered or not)',
      );
    }
    await r.shot('column-album');
    // The playing row's number is the bars; paused, the play glyph.
    final player = r.container.read(playerControllerProvider);
    KEqualizerIcon mark() =>
        r.tester.widget<KEqualizerIcon>(r.ov(find.byType(KEqualizerIcon)));
    await r.waitForMark(r.ov(find.byType(KEqualizerIcon)), playing: true);
    expect(
      mark().mark,
      KPlayMark.playing,
      reason: 'bars in the column while playing',
    );
    await player.pause();
    await r.waitForPlaying(false);
    await r.waitForMark(r.ov(find.byType(KEqualizerIcon)), playing: false);
    await r.settle();
    expect(mark().mark, KPlayMark.paused, reason: 'play glyph while paused');
    await r.shot('column-paused');
    await player.play();
    await r.waitForPlaying(true);
    final firstRow = rowsAlbumTracks.first;
    final height100 = r.heightOf(firstRow);
    expect(r.scaleOf(firstRow), closeTo(1.0, 0.01), reason: 'pinned start');
    await r.textScale200();
    expectColumn('album 200 %');
    expect(r.scaleOf(firstRow), closeTo(2.0, 0.01), reason: 'the 2.0 cap');
    expect(r.heightOf(firstRow), greaterThan(height100));
    await r.shot('column-album-200');
    await r.resetTextScale();
    expect(r.scaleOf(firstRow), closeTo(1.0, 0.01), reason: 'scale is back');
    expect(r.heightOf(firstRow), height100, reason: 'row height is back');
  } finally {
    remove();
  }

  // Selecting, including the playing row: the mark replaces the number, no
  // bars; a missing and selected row.
  remove = r.overlay(albumRows(missing: album[3]));
  try {
    await r.settle();
    final current = r.ids[rowsPlaying]!;
    expect(r.container.read(isCurrentTrackProvider(current)), isTrue);
    r.selection.toggle(r.ids[rowsAlbumTracks[1]]!);
    await r.settle();
    expect(
      r.ov(find.byType(KEqualizerIcon)),
      findsNothing,
      reason: 'selecting',
    );
    r.selection.toggle(current);
    r.selection.toggle(album[3].id);
    await r.settle();
    expect(
      r.ov(find.byType(KEqualizerIcon)),
      findsNothing,
      reason: 'current picked',
    );
    final selected = r.tester
        .widgetList<KMediaCard>(r.ov(find.byType(KMediaCard)))
        .where((c) => c.selected);
    expect(selected.length, 3);
    expect(selected.where((c) => c.missing).length, 1);
    await r.shot('column-selecting');
  } finally {
    r.selection.clear();
    remove();
  }

  // Most played in column style: ranks in the column, a selected rank hides.
  final entries = [
    for (final (i, t) in infos.take(3).indexed)
      TopEntry(rank: i + 1, track: t, count: 30 - i, lastPlayedAt: 0),
  ];
  remove = r.overlay(
    KRowNumberStyleScope(style: KRowNumberStyle.column, child: _Page(entries)),
  );
  try {
    await r.settle();
    expect(r.ov(find.byKey(KMediaCard.numberColumnKey)), findsNWidgets(3));
    expect(
      r.tester
          .widgetList<KMediaCard>(r.ov(find.byType(KMediaCard)))
          .map((c) => c.position),
      [1, 2, 3],
    );
    await r.shot('column-most-played');
    r.selection.toggle(entries[1].track.id);
    await r.settle();
    expect(
      find.descendant(
        of: r.ov(find.byKey(KMediaCard.numberColumnKey)).at(1),
        matching: find.text('2'),
      ),
      findsNothing,
      reason: 'a selected rank is replaced by the mark',
    );
  } finally {
    r.selection.clear();
    remove();
  }
}

class _Page extends StatelessWidget {
  const _Page(this.entries);

  final List<TopEntry> entries;

  @override
  Widget build(BuildContext context) =>
      CustomScrollView(slivers: [mostPlayedRows(context, entries)]);
}
