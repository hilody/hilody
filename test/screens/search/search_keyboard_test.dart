import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/online/ui/rows/query_row.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/search/state/search_focus.dart';
import 'package:material_ui/material_ui.dart';

import 'search_test_support.dart';

Future<void> _key(SearchHost h, LogicalKeyboardKey key) async {
  await h.tester.sendKeyEvent(key);
  await h.tester.pumpAndSettle();
}

Future<void> _enter(SearchHost h) async {
  await h.tester.testTextInput.receiveAction(TextInputAction.search);
  await h.tester.pumpAndSettle();
}

/// The song title of the focused row.
String? _focusedSong() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<SongTile>()
    ?.info
    .title;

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
}
