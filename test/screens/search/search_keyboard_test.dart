import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/library_search_provider.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/online/ui/rows/query_row.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/search/search_routes.dart';
import 'package:hilody/src/screens/search/state/search_focus.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../shell/support/desktop_now_playing_host.dart';
import '../../support/fake_playback_commands.dart';
import 'search_test_support.dart';

Future<void> _key(SearchHost h, LogicalKeyboardKey key) async {
  await h.tester.sendKeyEvent(key);
  await h.tester.pumpAndSettle();
}

Future<void> _enter(SearchHost h) async {
  await h.tester.testTextInput.receiveAction(TextInputAction.search);
  await h.tester.pumpAndSettle();
}

/// The song title of the focused row (the row itself, not one of its buttons).
String? _focusedSong() {
  final node = FocusManager.instance.primaryFocus;
  return node?.debugLabel == 'KMediaCard'
      ? node?.context?.findAncestorWidgetOfExactType<SongTile>()?.info.title
      : null;
}

String _text(SearchHost h) =>
    h.tester.widget<TextField>(h.field).controller!.text;

void main() {
  testWidgets('Enter keeps the field; Space, ↓, ↑ and Esc after it', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    expect(h.fieldFocus.hasFocus, isTrue);
    await h.type('song');
    await _enter(h);
    expect(h.fieldFocus.hasFocus, isTrue);
    await _key(h, LogicalKeyboardKey.space);
    expect(h.playback.calls, isEmpty);
    await _key(h, LogicalKeyboardKey.arrowDown);
    expect(_focusedSong(), 'Song 1');
    await _key(h, LogicalKeyboardKey.arrowDown);
    expect(_focusedSong(), 'Song 2');
    await _key(h, LogicalKeyboardKey.arrowUp);
    await _key(h, LogicalKeyboardKey.arrowUp);
    expect(h.fieldFocus.hasFocus, isTrue);
    await _key(h, LogicalKeyboardKey.escape);
    expect(_text(h), '');
    expect(h.location, '/search');
    await h.end();
  });

  testWidgets('Esc in the empty field goes back one step', (tester) async {
    final h = await pumpSearch(tester, location: '/settings');
    h.container.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    h.container.read(routerProvider).go('/search');
    await tester.pumpAndSettle();
    await h.type('song');
    await _key(h, LogicalKeyboardKey.escape);
    expect(h.location, '/search');
    await _key(h, LogicalKeyboardKey.escape);
    expect(h.location, '/');
    await h.end();
  });

  testWidgets('opening Search again focuses the field and selects the text', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    await h.type('song');
    h.fieldFocus.unfocus();
    await tester.pump();
    h.container.read(searchFocusProvider.notifier).bump();
    await tester.pumpAndSettle();
    expect(h.fieldFocus.hasFocus, isTrue);
    expect(
      tester.widget<TextField>(h.field).controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    expect(find.text('Song 1'), findsOneWidget);
    await h.end();
  });

  testWidgets('history rows: ↓, ↑, Delete, Enter', (tester) async {
    final h = await pumpSearch(tester);
    for (final q in ['one', 'two']) {
      await h.type(q);
      await _enter(h);
    }
    await h.type('');
    String? row() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<QueryRow>()
        ?.query;
    await _key(h, LogicalKeyboardKey.arrowDown);
    expect(row(), 'two');
    await _key(h, LogicalKeyboardKey.arrowUp);
    expect(h.fieldFocus.hasFocus, isTrue);
    await _key(h, LogicalKeyboardKey.arrowDown);
    await _key(h, LogicalKeyboardKey.delete);
    expect(h.history, ['one']);
    expect(row(), 'one');
    await _key(h, LogicalKeyboardKey.enter);
    expect(_text(h), 'one');
    expect(find.text('Song 1'), findsOneWidget);
    await h.type('');
    await _key(h, LogicalKeyboardKey.arrowDown);
    await _key(h, LogicalKeyboardKey.delete);
    expect(h.history, isEmpty);
    expect(h.fieldFocus.hasFocus, isTrue);
    await h.end();
  });

  testWidgets('↓ goes to the row itself, from any scroll place', (
    tester,
  ) async {
    final h = await pumpSearch(tester, songs: 30);
    await h.type('song');
    await tester.tap(find.widgetWithText(KChip, 'Bài hát 30'));
    await tester.pumpAndSettle();
    Future<void> fromField() async {
      h.fieldFocus.requestFocus();
      await tester.pump();
      await _key(h, LogicalKeyboardKey.arrowDown);
    }

    String? node() => FocusManager.instance.primaryFocus?.debugLabel;
    await fromField();
    expect((node(), _focusedSong()), ('KMediaCard', 'Song 1'));
    await _key(h, LogicalKeyboardKey.enter);
    expect((h.playback.calls.single as PlayTracksCall).startIndex, 0);

    await tester.drag(find.text('Song 4'), const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.text('Song 1'), findsNothing);
    await fromField();
    expect((node(), _focusedSong()), ('KMediaCard', 'Song 1'));
    expect(find.text('Song 1').hitTestable(), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await _key(h, LogicalKeyboardKey.arrowDown);
    }
    expect(_focusedSong(), 'Song 13');
    expect(find.text('Song 13').hitTestable(), findsOneWidget);
    await _key(h, LogicalKeyboardKey.arrowUp);
    expect((node(), _focusedSong()), ('KMediaCard', 'Song 12'));
    expect(h.fieldFocus.hasFocus, isFalse);
    for (var i = 12; i < 25; i++) {
      await _key(h, LogicalKeyboardKey.arrowDown);
    }
    for (var i = 24; i >= 1; i--) {
      await _key(h, LogicalKeyboardKey.arrowUp);
      expect((node(), _focusedSong()), ('KMediaCard', 'Song $i'));
    }
    await _key(h, LogicalKeyboardKey.arrowUp);
    expect(h.fieldFocus.hasFocus, isTrue);
    await h.end();
  });

  testWidgets('↓ goes to the first history row after an undo', (tester) async {
    final h = await pumpSearch(tester);
    for (final q in ['one', 'two']) {
      await h.type(q);
      await _enter(h);
    }
    await h.type('');
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(QueryRow, 'two'),
        matching: find.byIcon(KIcons.close),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(h.history, ['two', 'one']);
    h.fieldFocus.requestFocus();
    await tester.pump();
    await _key(h, LogicalKeyboardKey.arrowDown);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<QueryRow>()
          ?.query,
      'two',
    );
    await h.end();
  });

  testWidgets('↓ reaches a card of a scrolled grid, ↑ returns to the field', (
    tester,
  ) async {
    final h = await pumpSearch(tester);
    h.search.albumCount = 60;
    await h.type('song');
    await tester.tap(find.widgetWithText(KChip, 'Album 60'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(AlbumCard).first, const Offset(0, -1500));
    await tester.pumpAndSettle();
    h.fieldFocus.requestFocus();
    await tester.pump();
    String? card() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<AlbumCard>()
        ?.album
        .title;
    await _key(h, LogicalKeyboardKey.arrowDown);
    expect(card(), 'Album song');
    await _key(h, LogicalKeyboardKey.arrowUp);
    expect(h.fieldFocus.hasFocus, isTrue);
    await h.end();
  });

  testWidgets('a held Esc clears the field and stays', (tester) async {
    final h = await pumpSearch(tester, location: '/settings');
    h.container.read(routerProvider).go('/search');
    await tester.pumpAndSettle();
    await h.type('song');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_text(h), '');
    expect(h.location, '/search');
    await h.end();
  });

  testWidgets('Space in the field leaves the playing song alone', (
    tester,
  ) async {
    final host = await pumpDesktopShell(
      tester,
      routes: [searchRoute()],
      overrides: [librarySearchProvider.overrideWithValue(FakeSearch())],
    );
    host.routerRef.go('/search');
    await tester.pumpAndSettle();
    Future<void> space() async {
      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await host.h.settle();
      });
      await tester.pump(const Duration(milliseconds: 300));
    }

    final field = tester.widget<TextField>(find.byType(TextField)).focusNode!;
    expect(field.hasFocus, isTrue);
    await space();
    expect(host.h.c.intent, PlayIntent.paused);
    // The same key outside the field does play.
    field.unfocus();
    await tester.pump();
    await space();
    expect(host.h.c.intent, PlayIntent.playing);
  });

  testWidgets('Ctrl+F and Ctrl+K open Search with the field ready', (
    tester,
  ) async {
    final h = await pumpSearch(tester, location: '/');
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await ctrl(LogicalKeyboardKey.keyF);
    expect(h.location, '/search');
    expect(h.fieldFocus.hasFocus, isTrue);
    await h.type('song');
    h.fieldFocus.unfocus();
    await tester.pump();
    await ctrl(LogicalKeyboardKey.keyK);
    expect(h.fieldFocus.hasFocus, isTrue);
    expect(
      tester.widget<TextField>(h.field).controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    await h.end();
  });
}
