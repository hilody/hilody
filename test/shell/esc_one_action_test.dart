import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../database/support/test_db.dart';
import '../library/browse/support/library_fixture.dart';
import '../support/app_harness.dart';
import '../support/async_settle.dart';

/// One Esc does one thing, whichever of the global handlers and the focus tree
/// sees it: the panel that closes on it is the whole answer, the shell does
/// not also go back.
const _songs = '/library/songs';

GoRouter _router(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

String _location(WidgetTester tester) =>
    _router(tester).routerDelegate.currentConfiguration.uri.path;

Future<void> _go(WidgetTester tester, String path) async {
  _router(tester).go(path);
  await settleIo(tester, rounds: 4, step: const Duration(seconds: 2));
}

void main() {
  for (final focused in [false, true]) {
    testWidgets('Esc that collapses the selection panel does not also go back '
        '(${focused ? 'focus in the page' : 'nothing focused'})', (
      tester,
    ) async {
      final c = await pumpKanaruApp(tester, width: 1280, height: 800);
      final db = c.read(appDatabaseProvider);
      final source = await addSource(db, name: 'Music');
      final ids = <TrackId>[];
      for (var n = 1; n <= 2; n++) {
        ids.add(
          TrackId(
            await addLibraryTrack(
              db,
              source: source,
              locator: 'Blue/$n.flac',
              title: 'Blue $n',
              artists: ['Zed'],
              album: 'Blue',
              albumArtist: 'Zed',
              trackNo: n,
              durationMs: 60000,
            ),
          ),
        );
      }
      await settleIo(tester, rounds: 4, step: const Duration(seconds: 2));
      await _go(tester, '/library/albums');
      await _go(tester, _songs);
      final selection = c.read(librarySelectionProvider.notifier)
        ..addRange(ids)
        ..setExpanded(true);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      if (focused) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      } else {
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
      }
      expect(selection, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      expect(c.read(librarySelectionProvider).expanded, isFalse);
      expect(_location(tester), _songs);

      // The next Esc has nothing above the page: it goes back.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      expect(_location(tester), isNot(_songs));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 6));
    });
  }

  testWidgets('Esc with Now Playing over a page with an open selection panel '
      'closes Now Playing and leaves the panel', (tester) async {
    final c = await pumpKanaruApp(tester, width: 1280, height: 800);
    final db = c.read(appDatabaseProvider);
    final source = await addSource(db, name: 'Music');
    final id = TrackId(
      await addLibraryTrack(
        db,
        source: source,
        locator: 'Blue/1.flac',
        title: 'Blue 1',
        artists: ['Zed'],
        album: 'Blue',
        albumArtist: 'Zed',
        trackNo: 1,
        durationMs: 60000,
      ),
    );
    await settleIo(tester, rounds: 4, step: const Duration(seconds: 2));
    await _go(tester, _songs);
    c.read(librarySelectionProvider.notifier)
      ..addRange([id])
      ..setExpanded(true);
    c.read(nowPlayingPanelProvider.notifier).open();
    await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(c.read(nowPlayingPanelProvider).open, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(c.read(librarySelectionProvider).expanded, isTrue);
    expect(_location(tester), _songs);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
