import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/history/history_locations.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/track_cover.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'library_rows_lines.dart' show openRowsAlbum;
import 'library_rows_playing.dart' show rowsPlaying;
import 'library_rows_rig.dart';

Finder _column(RowsRig r, String title) =>
    r.inCard(title, find.byKey(KMediaCard.numberColumnKey));

/// The number column of [title]: there, no badge, no cover.
void _expectColumnRow(RowsRig r, String title, String where) {
  expect(_column(r, title), findsOneWidget, reason: '$where: $title column');
  expect(r.hasBadge(title), isFalse, reason: '$where: $title has no badge');
  expect(
    r.inCard(title, find.byType(TrackCover)),
    findsNothing,
    reason: '$where: $title has no cover',
  );
}

/// The library album page in column style: numbers 1, 2, 101 and an empty
/// column for the song without a number, no covers; the playing row shows
/// bars in the column, the paused one the play glyph; at 200 % text the
/// column is wider, the same on every row, and the rows are taller.
Future<void> columnAlbumStates(RowsRig r) async {
  await openRowsAlbum(r);
  const numbers = [1, 2, 101, 0];
  for (final (i, title) in rowsAlbumTracks.indexed) {
    final card = await r.read(title);
    expect(card.position, numbers[i], reason: '$title number');
    expect(card.positionMax, 101, reason: '$title column width input');
    await r.ensure(title);
    _expectColumnRow(r, title, 'album');
  }
  await r.scrollTop();
  await r.shot('column-album');

  // Playing: bars in the column of the playing song; paused: the glyph.
  final player = r.container.read(playerControllerProvider);
  final marks = r.inCard(
    rowsPlaying,
    find.descendant(
      of: find.byKey(KMediaCard.numberColumnKey),
      matching: find.byType(KEqualizerIcon),
    ),
  );
  await r.ensure(rowsPlaying);
  await r.waitForPlaying(true);
  await r.waitForMark(marks, playing: true);
  await r.shot('column-album-playing');
  await player.pause();
  await r.waitForPlaying(false);
  await r.waitForMark(marks, playing: false);
  await r.shot('column-album-paused');
  await player.play();
  await r.waitForPlaying(true);

  // 200 %: wider column, equal on every row, taller rows.
  final first = rowsAlbumTracks.first;
  await r.ensure(first);
  final width100 = r.tester.getSize(_column(r, first)).width;
  final height100 = r.heightOf(first);
  await r.textScale200();
  try {
    await r.ensure(first);
    expect(r.scaleOf(first), closeTo(2.0, 0.01), reason: 'the 2.0 cap');
    expect(r.heightOf(first), greaterThan(height100), reason: 'taller rows');
    final width200 = r.tester.getSize(_column(r, first)).width;
    expect(width200, greaterThan(width100), reason: 'wider number column');
    for (final title in rowsAlbumTracks) {
      await r.ensure(title);
      expect(
        r.tester.getSize(_column(r, title)).width,
        width200,
        reason: '$title column is as wide as the first',
      );
    }
    await r.scrollTop();
    await r.shot('column-album-200');
  } finally {
    await r.resetTextScale();
  }
  await r.ensure(first);
  expect(r.tester.getSize(_column(r, first)).width, width100);
  expect(r.heightOf(first), height100);
}

/// Most played in column style: the seeded songs show their rank in a
/// column and have no cover.
Future<void> columnMostPlayedStates(RowsRig r) async {
  await r.go(HistoryLocations.mostPlayed);
  await r.app.pumpUntil(
    () => find
        .byWidgetPredicate((w) => w is KMediaCard && w.ranked)
        .evaluate()
        .isNotEmpty,
    what: 'a ranked row in Most played',
  );
  await r.scrollTop();
  await r.shot('column-most-played');
  for (final title in [
    rowsAlbumTracks.first,
    rowsAlbumTracks[1],
    rowsNoArtist,
  ]) {
    final card = await r.read(title);
    expect(card.ranked, isTrue, reason: '$title is ranked');
    await r.ensure(title);
    _expectColumnRow(r, title, 'Most played');
  }
}

/// A scrolled album page on a short desktop window: the style changes through
/// the setting, the rows redraw at once (covers go and come back) and the
/// scroll offset and row height stay. The window is put back at the end.
Future<void> switchWhileScrolledStates(RowsRig r, Size window) async {
  final view = r.tester.view;
  final notifier = r.container.read(numberStyleProvider.notifier);
  await notifier.set(KRowNumberStyle.onCover);
  view.physicalSize = Size(window.width, 420);
  try {
    await openRowsAlbum(r);
    final list = r.listScrollable();
    final position = r.tester.state<ScrollableState>(list).position;
    expect(
      position.maxScrollExtent,
      greaterThan(40),
      reason: 'the album page must scroll in a short window',
    );
    position.jumpTo(position.maxScrollExtent);
    await r.settle();
    // A row that is built at the bottom: looking at it must not scroll.
    final first = rowsAlbumTracks.last;
    await r.ensure(first);
    final offset = position.pixels;
    expect(offset, greaterThan(40), reason: 'scrolled away from the top');
    final height = r.heightOf(first);
    expect(
      r.inCard(first, find.byType(TrackCover)),
      findsOneWidget,
      reason: 'covers before the switch',
    );
    await r.shot('switch-scrolled-before');

    await notifier.set(KRowNumberStyle.column);
    await r.settle();
    expect(
      r.tester.state<ScrollableState>(r.listScrollable()).position,
      same(position),
      reason: 'the same list, not a new one',
    );
    expect(position.pixels, offset, reason: 'the offset stays');
    _expectColumnRow(r, first, 'after the switch');
    expect(r.heightOf(first), height, reason: 'row height unchanged');
    await r.shot('switch-scrolled-after');

    await notifier.set(KRowNumberStyle.onCover);
    await r.settle();
    expect(position.pixels, offset, reason: 'the offset stays on the way back');
    expect(r.heightOf(first), height);
    expect(r.inCard(first, find.byType(TrackCover)), findsOneWidget);
  } finally {
    view.physicalSize = window;
    await notifier.set(KRowNumberStyle.column);
    await r.settle();
  }
}

/// The library album page in column style in a phone-sized window.
Future<void> columnAlbumMobileStates(RowsRig r) async {
  await openRowsAlbum(r);
  for (final title in rowsAlbumTracks) {
    await r.ensure(title);
    _expectColumnRow(r, title, 'album (phone window)');
  }
  await r.scrollTop();
  await r.shot('mobile-column-album');
}
