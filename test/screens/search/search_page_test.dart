import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/search/library_search.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/search_history/search_history_provider.dart';
import 'package:hilody/src/library/ui/browse/play_count_bar.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/ui/rows/query_row.dart';
import 'package:hilody/src/online/ui/states/online_icons.dart';
import 'package:hilody/src/screens/home/ui/home_shelf.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../support/bottom_bar_finders.dart';
import '../../support/fake_playback_commands.dart';
import 'search_test_support.dart';

void main() {
  testWidgets('one read after 150 ms; the old results stay meanwhile', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    for (final text in ['a', 'ab', 'abc']) {
      await tester.enterText(h.field, text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(h.search.calls, isEmpty);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(h.search.calls, ['abc']);
    expect(find.text('Song 2'), findsOneWidget);

    final slow = h.search.heldSongs['slow'] = Completer<List<TrackId>>();
    await h.type('slow');
    expect(find.text('Song 2'), findsOneWidget);
    // A newer query answers first; the late one does not replace it.
    await h.type('none');
    expect(find.text('Không tìm thấy “none”.'), findsOneWidget);
    slow.complete(h.search.ids);
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy “none”.'), findsOneWidget);
    expect(find.text('Song 2'), findsNothing);
    await h.end();
  });

  testWidgets('songs show before albums, without the old cards', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    await h.type('one');
    expect(find.text('Album one'), findsOneWidget);
    expect(find.text('Album 1'), findsWidgets);

    final albums = h.search.heldAlbums = Completer<LibraryKeyMatches>();
    await tester.enterText(h.field, 'two');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump();
    expect(find.text('Album one'), findsNothing);
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.widgetWithText(KChip, 'Album'), findsOneWidget);
    expect(
      tester.widget<KChip>(find.widgetWithText(KChip, 'Album')).enabled,
      isFalse,
    );
    albums.complete(LibraryKeyMatches.empty);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(KChip, 'Album 0'), findsOneWidget);
    await h.end();
  });

  testWidgets('a row plays every match; select all sees only shown songs', (
    tester,
  ) async {
    final h = await pumpSearch(tester, songs: 8);
    await h.type('song');
    expect(find.text('Song 5'), findsOneWidget);
    expect(find.text('Song 6'), findsNothing);
    expect(h.container.read(activeTrackListProvider), isNull);
    // Typing alone records nothing.
    expect(h.history, isEmpty);

    await tester.tap(find.text('Song 2'));
    await tester.pumpAndSettle();
    final call = h.playback.calls.single as PlayTracksCall;
    expect(call.tracks, h.search.ids);
    expect(call.startIndex, 1);
    expect(call.context.label, 'Tìm kiếm');
    expect(h.history, ['song']);

    await tester.tap(find.widgetWithText(KChip, 'Bài hát 8'));
    await tester.pumpAndSettle();
    expect(find.text('Song 6'), findsOneWidget);
    expect(h.container.read(activeTrackListProvider), h.search.ids);
    await h.end();
  });

  testWidgets('Enter and opening an album record the query', (tester) async {
    final h = await pumpSearch(tester);
    await h.type('first');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(h.history, ['first']);
    await h.type('second');
    await tester.tap(find.text('Album second'));
    await tester.pumpAndSettle();
    expect(h.history, ['second', 'first']);
    await h.end();
  });

  testWidgets('a failed song read shows at once; Thử lại reads again', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    h.search.failSongs = true;
    await h.type('x');
    expect(find.text('Không tìm được'), findsOneWidget);
    await tester.pump(const Duration(seconds: 40));
    expect(h.search.songReads('x'), 1);
    h.search.failSongs = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Song 1'), findsOneWidget);
    await h.end();
  });

  testWidgets('failed albums leave the songs', (tester) async {
    final h = await pumpSearch(tester);
    h.search.failAlbums = true;
    await h.type('x');
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Không tìm được album'), findsOneWidget);
    h.search.failAlbums = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Album x'), findsOneWidget);
    await h.end();
  });

  testWidgets('200 % text at 320 dp with a long query fits', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = await pumpSearch(tester, width: 320, location: '/search/find');
    await h.type('song ${'w' * 500}');
    expect(tester.takeException(), isNull);
    await h.type('none ${'w' * 500}');
    expect(tester.takeException(), isNull);
    expect(find.text('Không tìm thấy “none ${'w' * 75}…”.'), findsOneWidget);
    await h.end();
  });

  testWidgets('mobile root: five recent searches, then the search screen', (
    tester,
  ) async {
    final h = await pumpSearch(tester, width: 400, location: '/search/find');
    for (final q in ['q1', 'q2', 'q3', 'q4', 'q5', 'q6']) {
      await h.type(q);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }
    // Enter drops the focus on mobile.
    expect(h.fieldFocus.hasFocus, isFalse);
    await tester.tap(find.byIcon(KIcons.back));
    await tester.pumpAndSettle();
    expect(find.text('q2'), findsOneWidget);
    expect(find.text('q1'), findsNothing);
    expect(find.text('Xoá tất cả'), findsNothing);
    await tester.tap(find.text('q3'));
    await tester.pumpAndSettle();
    expect(h.field, findsOneWidget);
    expect(h.search.calls.last, 'q3');
    expect(h.fieldFocus.hasFocus, isFalse);
    expect(h.history.first, 'q3');
    await h.end();
  });

  testWidgets('desktop: shelves stop where the song rows do', (tester) async {
    final h = await pumpSearch(tester, width: 1400);
    h.search.albumCount = 30;
    h.search.artistCount = 30;
    await h.type('song');
    final row = tester.getRect(find.byType(SongTile).first);
    for (final shelf in [
      find.byType(HomeShelf<AlbumSummary>),
      find.byType(HomeShelf<ArtistSummary>),
    ]) {
      final cards = tester.getRect(
        find.descendant(of: shelf, matching: find.byType(Scrollable)).first,
      );
      expect((cards.left, cards.right), (row.left, row.right));
    }
    await h.end();
  });

  for (final (shell, width) in [('desktop', 1280.0), ('mobile', 400.0)]) {
    testWidgets('$shell: the first song brings the search back', (
      tester,
    ) async {
      final h = await pumpSearch(tester, width: width, songs: 0);
      await h.container.read(searchHistoryProvider.notifier).record('abc');
      await tester.pumpAndSettle();
      expect(find.text('abc'), findsNothing);
      final db = h.container.read(appDatabaseProvider);
      await addTrack(db, await addSource(db), locator: 'new', title: 'New');
      await tester.pumpAndSettle();
      expect(find.text('abc'), findsOneWidget);
      expect(find.text('Tìm bài hát, album, nghệ sĩ'), findsOneWidget);
      await h.end();
    });
  }

  testWidgets('mobile: the last recent search clears the dock', (tester) async {
    final h = await pumpSearch(tester, width: 400, location: '/search/find');
    final history = h.container.read(searchHistoryProvider.notifier);
    for (var i = 0; i < 20; i++) {
      await history.record('q$i');
    }
    await tester.pumpAndSettle();
    final position = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.widgetWithText(QueryRow, 'q0')).bottom,
      lessThanOrEqualTo(tester.getRect(bottomBar()).top),
    );
    await h.end();
  });

  testWidgets('a failed read of the whole grid says so', (tester) async {
    final h = await pumpSearch(tester);
    h.search.albumCount = 30;
    h.search.failFullCards = true;
    await h.type('song');
    await tester.tap(find.widgetWithText(KChip, 'Album 30'));
    await tester.pumpAndSettle();
    expect(find.text('Không tìm được album'), findsOneWidget);
    h.search.failFullCards = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Không tìm được album'), findsNothing);
    expect(find.text('Album song'), findsOneWidget);
    await h.end();
  });

  testWidgets('↖ drops the query still being read', (tester) async {
    final h = await pumpSearch(tester);
    await h.container.read(searchHistoryProvider.notifier).record('abc');
    final slow = h.search.heldSongs['slow'] = Completer<List<TrackId>>();
    await h.type('slow');
    await tester.tap(find.byIcon(onlineFillQueryIcon));
    await tester.pumpAndSettle();
    slow.complete(h.search.ids);
    await tester.pumpAndSettle();
    expect(find.text('Song 1'), findsNothing);
    expect(find.byIcon(onlineFillQueryIcon), findsOneWidget);
    await h.end();
  });

  testWidgets('play and shuffle of the songs view record the query', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    Future<void> press(String query, IconData icon) async {
      await h.type('');
      await h.type(query);
      await tester.tap(find.widgetWithText(KChip, 'Bài hát 3'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PlayCountBar),
          matching: find.byIcon(icon),
        ),
      );
      await tester.pumpAndSettle();
    }

    await press('one', KIcons.play);
    expect(h.history, ['one']);
    await press('two', KIcons.shuffle);
    expect(h.history, ['two', 'one']);
    expect(
      [for (final c in h.playback.calls) (c as PlayTracksCall).shuffle],
      [false, true],
    );
    await h.end();
  });

  testWidgets('over 200 cards: the grid says how many match', (tester) async {
    final h = await pumpSearch(tester);
    h.search.albumCount = 250;
    h.search.artistCount = 200;
    await h.type('song');
    Future<void> toEnd(String chip) async {
      await tester.tap(find.widgetWithText(KChip, chip));
      await tester.pumpAndSettle();
      final position = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .position;
      // Twice: a lazy grid only estimates its end at first.
      for (var i = 0; i < 2; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
    }

    await toEnd('Album 250');
    expect(
      find.text(
        'Đang hiện 200 album đầu trong 250 album. '
        'Thêm từ để thu hẹp kết quả.',
      ),
      findsOneWidget,
    );
    await toEnd('Nghệ sĩ 200');
    expect(find.textContaining('Đang hiện'), findsNothing);
    await h.end();
  });

  for (final (shell, width, location) in [
    ('desktop', 1280.0, '/search'),
    ('mobile', 400.0, '/search'),
  ]) {
    testWidgets('$shell: ↖ fills the field and does not search', (
      tester,
    ) async {
      final h = await pumpSearch(tester, width: width, location: location);
      await h.container.read(searchHistoryProvider.notifier).record('abc');
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(onlineFillQueryIcon));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(h.field);
      expect(field.controller!.text, 'abc');
      expect(
        field.controller!.selection,
        const TextSelection.collapsed(offset: 3),
      );
      expect(h.fieldFocus.hasFocus, isTrue);
      expect(find.text('Enter để tìm'), findsOneWidget);
      expect(h.search.calls, isEmpty);
      await h.end();
    });
  }

  testWidgets('a late album shelf does not move the list', (tester) async {
    tester.view.physicalSize = const Size(1280, 500);
    tester.view.devicePixelRatio = 1;
    final h = await pumpSearch(tester, songs: 8);
    tester.view.physicalSize = const Size(1280, 500);
    final albums = h.search.heldAlbums = Completer<LibraryKeyMatches>();
    await tester.enterText(h.field, 'song');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump();
    double offset() => tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!
        .offset;
    await tester.drag(find.text('Song 3'), const Offset(0, -150));
    await tester.pump(const Duration(seconds: 1));
    final before = offset();
    expect(before, greaterThan(0));
    albums.complete(LibraryKeyMatches(const [], 0));
    await tester.pumpAndSettle();
    expect(offset(), before);
    await h.end();
  });
}
