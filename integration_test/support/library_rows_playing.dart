import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/library_tabs.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/songs/song_grid_card.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/queue/queue_row.dart';
import 'package:kanaru/src/screens/now_playing/ui/queue_host.dart';
import 'package:kanaru/src/screens/now_playing/ui/queue_panel.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:flutter/widgets.dart' show Align, Alignment, SizedBox;
import 'package:material_ui/material_ui.dart' show Colors;

import 'library_rows_rig.dart';

/// The first song of the queue under test: the playing one.
const rowsPlaying = 'IT Row Album 1';
const _other = 'IT Row Album 2';

/// Starts the queue [rowsPlaying], [_other], [rowsNoArtist] on the first
/// song and waits until it plays (repeat one is set by the test, so the 3 s
/// fixtures never end).
Future<void> startQueue(RowsRig r) async {
  await r.container.read(playerControllerProvider).playTracks([
    r.ids[rowsPlaying]!,
    r.ids[_other]!,
    r.ids[rowsNoArtist]!,
  ], context: const PlayContext(PlayContextKind.songs));
  await r.app.pumpUntil(
    () =>
        r.container.read(nowPlayingProvider).value?.trackId ==
        r.ids[rowsPlaying],
    what: 'the first queue song to load',
  );
  await r.waitForPlaying(true);
}

/// The queue rows: the playing row's white mark, playing and paused, and
/// the unknown artist line.
Future<void> queueStates(RowsRig r) async {
  final remove = r.overlay(
    const Align(
      alignment: Alignment.topCenter,
      child: SizedBox(width: 440, child: QueuePanel(host: QueueHost.panel)),
    ),
  );
  try {
    await r.app.pumpUntil(
      () => r.ov(find.byType(QueueRow)).evaluate().length >= 3,
      what: 'three queue rows',
    );
    final player = r.container.read(playerControllerProvider);
    final playingRow = find.byWidgetPredicate(
      (w) => w is QueueRow && w.item.trackId == r.ids[rowsPlaying],
    );
    KEqualizerIcon mark() => r.tester.widget<KEqualizerIcon>(
      find.descendant(
        of: playingRow,
        matching: r.ov(find.byType(KEqualizerIcon)),
      ),
    );

    await r.waitForPlaying(true);
    await r.waitForMark(r.ov(find.byType(KEqualizerIcon)), playing: true);
    await r.settle();
    expect(mark().mark, KPlayMark.playing, reason: 'bars while playing');
    expect(mark().color, Colors.white, reason: 'the mark is white');
    expect(r.ov(find.byType(KEqualizerIcon)), findsOneWidget);
    expect(
      r.tester
          .widgetList<KMediaCard>(r.ov(find.byType(KMediaCard)))
          .where((c) => c.line2 == r.l10n.libraryInfoUnknownArtist)
          .length,
      1,
      reason: 'the queue row without artist tag',
    );
    await r.shot('queue-playing');

    await player.pause();
    await r.waitForPlaying(false);
    await r.waitForMark(r.ov(find.byType(KEqualizerIcon)), playing: false);
    await r.settle();
    expect(mark().mark, KPlayMark.paused, reason: 'play glyph while paused');
    expect(mark().color, Colors.white);
    await r.shot('queue-paused');
    await player.play();
    await r.waitForPlaying(true);

    // Selecting: no bars on the current row, selected or not; its playing
    // background stays; they come back once the selection ends.
    r.selection.toggle(r.ids[_other]!);
    await r.settle();
    expect(
      r.ov(find.byType(KEqualizerIcon)),
      findsNothing,
      reason: 'other selected',
    );
    expect(_currentCards(r), 1, reason: 'playing background stays');
    await r.shot('queue-selecting');
    r.selection.toggle(r.ids[rowsPlaying]!);
    await r.settle();
    expect(
      r.ov(find.byType(KEqualizerIcon)),
      findsNothing,
      reason: 'current picked',
    );
    expect(_currentCards(r), 1);
    await r.shot('queue-selecting-current');
    r.selection.clear();
    await r.settle();
    await r.waitForMark(r.ov(find.byType(KEqualizerIcon)), playing: true);
  } finally {
    remove();
  }
}

int _currentCards(RowsRig r) => r.tester
    .widgetList<KMediaCard>(r.ov(find.byType(KMediaCard)))
    .where((c) => c.current)
    .length;

/// The Songs list and grid with the current song while selecting.
Future<void> songsViewStates(RowsRig r) async {
  final views = r.container.read(libraryListViewsProvider.notifier);
  for (final view in [CollectionView.list, CollectionView.grid]) {
    await views.setView(BrowseList.songs, view);
    await r.go(LibraryLocations.list(LibraryTab.songs));
    final grid = view == CollectionView.grid;
    await r.reveal(rowsPlaying);
    final current = find
        .ancestor(
          of: r.rowText(rowsPlaying),
          matching: find.byType(grid ? SongGridCard : SongTile),
        )
        .first;
    Finder bars() =>
        find.descendant(of: current, matching: find.byType(KEqualizerIcon));
    bool stillCurrent() => grid
        ? r.tester
              .widget<KGridCard>(
                find.descendant(of: current, matching: find.byType(KGridCard)),
              )
              .current
        : r.tester
              .widget<KMediaCard>(
                find.descendant(of: current, matching: find.byType(KMediaCard)),
              )
              .current;
    await r.waitForPlaying(true);
    await r.waitForMark(bars(), playing: true);
    expect(bars(), findsOneWidget, reason: '${view.name}: playing bars');
    expect(stillCurrent(), isTrue, reason: '${view.name}: current row');
    await r.shot('songs-${view.name}-playing');

    r.selection.toggle(r.ids[_other]!);
    await r.settle();
    expect(bars(), findsNothing, reason: '${view.name}: another selected');
    expect(stillCurrent(), isTrue, reason: '${view.name}: background stays');
    await r.shot('songs-${view.name}-selecting');
    r.selection.toggle(r.ids[rowsPlaying]!);
    await r.settle();
    expect(bars(), findsNothing, reason: '${view.name}: current selected');
    expect(stillCurrent(), isTrue, reason: '${view.name}: still current');
    await r.shot('songs-${view.name}-selecting-current');
    r.selection.clear();
    await r.settle();
    await r.waitForMark(bars(), playing: true);
    expect(bars(), findsOneWidget, reason: '${view.name}: bars return');
  }
  await views.setView(BrowseList.songs, CollectionView.list);
}
