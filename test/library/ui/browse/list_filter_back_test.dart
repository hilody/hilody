import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/domain/history/history_days.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/state/history/local_day_provider.dart';
import 'package:kanaru/src/library/ui/detail/detail_songs.dart';
import 'package:kanaru/src/library/ui/history/history_content.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../library/browse/support/library_fixture.dart';
import '../../../support/app_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import '../support/detail_fixture.dart' show albumId;

/// One Esc / Back at a time through the real shells: a filter that is open on
/// a list or detail page closes first; the next key leaves the page. The
/// selection panel and root modals still go before any page layer.

const _songs = '/library/songs';
const _history = '/playlists/history';

GoRouter _router(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

String _location(WidgetTester tester) =>
    _router(tester).routerDelegate.currentConfiguration.uri.path;

Finder get _field => find.byType(KFilterField);

Future<void> _go(WidgetTester tester, String path) async {
  _router(tester).go(path);
  await settleIo(tester, rounds: 4, step: const Duration(seconds: 2));
}

Future<void> _push(WidgetTester tester, String path) async {
  _router(tester).push(path);
  await settleIo(tester, rounds: 4, step: const Duration(seconds: 2));
}

Future<void> _openFilter(WidgetTester tester) async {
  await tester.tap(byIconButton('Filter'));
  await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
  expect(_field, findsOneWidget);
}

/// Back, the way the platform sends it.
Future<bool> _back(WidgetTester tester) async {
  final handled = await tester.binding.handlePopRoute();
  await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
  return handled;
}

/// Esc with focus on the page, not in the field: what a keyboard user has
/// after clicking a row.
Future<void> _escOutsideField(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
}

/// Records `SystemNavigator.pop` calls (the app exits).
List<int> _trackExit(WidgetTester tester) {
  final exits = <int>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') exits.add(exits.length);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return exits;
}

/// Today without the midnight timer (a timer the test would have to outlive).
class _FixedDay extends LocalDayNotifier {
  @override
  DateTime build() => localDay(DateTime.now());
}

class _App {
  _App(this.container, this.trackIds);

  final ProviderContainer container;
  final List<TrackId> trackIds;

  LibrarySelection get selection =>
      container.read(librarySelectionProvider.notifier);

  SelectionState get selected => container.read(librarySelectionProvider);
}

/// The whole app with one album "Blue" of three songs, a played song (for
/// History) and one playlist (for the Playlists list).
Future<_App> _pump(WidgetTester tester, {required double width}) async {
  final c = await pumpKanaruApp(
    tester,
    width: width,
    height: width > 1000 ? 800 : 844,
    overrides: [localDayProvider.overrideWith(_FixedDay.new)],
  );
  final db = c.read(appDatabaseProvider);
  final source = await addSource(db, name: 'Music');
  final ids = <TrackId>[];
  for (var n = 1; n <= 3; n++) {
    final id = await addLibraryTrack(
      db,
      source: source,
      locator: 'Blue/$n.flac',
      title: 'Blue $n',
      artists: ['Zed'],
      album: 'Blue',
      albumArtist: 'Zed',
      trackNo: n,
      durationMs: 60000,
    );
    ids.add(TrackId(id));
  }
  await addPlay(
    db,
    ids.first.value,
    playedAt: DateTime.now().millisecondsSinceEpoch,
  );
  await addPlaylist(db, name: 'Road trip');
  await settleIo(tester, rounds: 4, step: const Duration(seconds: 2));
  return _App(c, ids);
}

/// "Kay" sings one song and is the album artist of a song by another artist:
/// once the first goes, the artist page has no songs part.
Future<AppDatabase> _seedKay(_App app) async {
  final db = app.container.read(appDatabaseProvider);
  final source = await addSource(db, name: 'Kay');
  await addLibraryTrack(
    db,
    source: source,
    locator: 'Kay/1.flac',
    title: 'Kay 1',
    artists: ['Kay'],
    album: 'Kay Album',
    albumArtist: 'Kay',
  );
  await addLibraryTrack(
    db,
    source: source,
    locator: 'Kay/2.flac',
    title: 'Kay 2',
    artists: ['Other'],
    album: 'Kay Album',
    albumArtist: 'Kay',
  );
  return db;
}

Future<void> _dropKaySong(WidgetTester tester, AppDatabase db) async {
  await db.customUpdate(
    "UPDATE tracks SET status = 'missing', missing_since = 1 "
    "WHERE title = 'Kay 1'",
    updates: {db.tracks},
  );
  await settleIo(tester, rounds: 6, step: const Duration(seconds: 2));
}

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// A test that ends by unmounting the app, so the streams of the database
/// close before the framework checks for pending timers.
void _scenario(
  String description,
  Future<void> Function(WidgetTester tester) body,
) => testWidgets(description, (tester) async {
  await body(tester);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
});

void main() {
  group('mobile shell', () {
    _scenario('Songs: Back closes the filter, then leaves the tab', (
      tester,
    ) async {
      final exits = _trackExit(tester);
      await _pump(tester, width: 400);
      await _go(tester, _songs);
      await _openFilter(tester);

      expect(await _back(tester), isTrue);
      expect(_field, findsNothing);
      expect(_location(tester), _songs);

      expect(await _back(tester), isTrue);
      expect(_location(tester), '/');
      expect(exits, isEmpty);
    });

    _scenario('album page: Back closes the filter, then pops the page', (
      tester,
    ) async {
      await _pump(tester, width: 400);
      await _go(tester, _songs);
      final album = LibraryLocations.album(
        AlbumKey.decode(albumId('Blue', 'Zed'))!,
      );
      await _push(tester, album);
      expect(find.byType(DetailSongsHost), findsOneWidget);
      await _openFilter(tester);

      expect(await _back(tester), isTrue);
      expect(_field, findsNothing);
      expect(find.byType(DetailSongsHost), findsOneWidget);

      expect(await _back(tester), isTrue);
      expect(find.byType(DetailSongsHost), findsNothing);
      expect(_location(tester), _songs);
    });

    _scenario('History: Back closes the filter, then leaves the page', (
      tester,
    ) async {
      await _pump(tester, width: 400);
      await _go(tester, '/playlists');
      await _push(tester, _history);
      expect(find.byType(HistoryContent), findsOneWidget);
      await _openFilter(tester);

      expect(await _back(tester), isTrue);
      expect(_field, findsNothing);
      expect(find.byType(HistoryContent), findsOneWidget);

      expect(await _back(tester), isTrue);
      expect(find.byType(HistoryContent), findsNothing);
    });

    _scenario(
      'artist page whose songs go away with the filter open: the filter '
      'closes and Back pops the page',
      (tester) async {
        final app = await _pump(tester, width: 400);
        final db = await _seedKay(app);
        await _go(tester, _songs);
        await _push(tester, LibraryLocations.artist(ArtistKey('kay')));
        expect(find.byType(DetailSongsHost), findsOneWidget);
        await _openFilter(tester);

        await _dropKaySong(tester, db);
        expect(_field, findsNothing);
        expect(find.byType(DetailSongsHost), findsOneWidget);

        expect(await _back(tester), isTrue);
        expect(find.byType(DetailSongsHost), findsNothing);
        expect(_location(tester), _songs);
      },
    );

    _scenario('Songs: a page covered by a pushed page keeps its filter and '
        'ignores Back and Esc', (tester) async {
      await _pump(tester, width: 400);
      await _go(tester, _songs);
      await _openFilter(tester);
      final album = LibraryLocations.album(
        AlbumKey.decode(albumId('Blue', 'Zed'))!,
      );
      await _push(tester, album);
      expect(find.byType(DetailSongsHost), findsOneWidget);
      expect(_field, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      expect(find.byType(DetailSongsHost), findsOneWidget);

      // Back pops the pushed page only.
      expect(await _back(tester), isTrue);
      expect(find.byType(DetailSongsHost), findsNothing);
      expect(_field, findsOneWidget);
    });

    _scenario('Playlists list: a page covered by a pushed page keeps its '
        'filter on Back', (tester) async {
      await _pump(tester, width: 400);
      await _go(tester, '/playlists');
      await _openFilter(tester);
      await _push(tester, _history);
      expect(find.byType(HistoryContent), findsOneWidget);

      expect(await _back(tester), isTrue);
      expect(find.byType(HistoryContent), findsNothing);
      expect(_field, findsOneWidget);
    });

    _scenario('Songs: a tab behind another tab keeps its filter and ignores '
        'Back and Esc', (tester) async {
      await _pump(tester, width: 400);
      await _go(tester, _songs);
      await _openFilter(tester);
      await _go(tester, '/playlists');
      expect(_field, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      // Back at the Playlists tab root goes Home; it never closes the hidden
      // filter.
      expect(await _back(tester), isTrue);
      expect(_location(tester), '/');

      await _go(tester, _songs);
      expect(_field, findsOneWidget);
    });

    _scenario('Songs: with the panel expanded the first Back collapses it '
        'only, the second closes the filter', (tester) async {
      final app = await _pump(tester, width: 400);
      await _go(tester, _songs);
      await _openFilter(tester);
      app.selection.addRange(app.trackIds.take(2));
      app.selection.setExpanded(true);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));

      expect(await _back(tester), isTrue);
      expect(app.selected.expanded, isFalse);
      expect(_field, findsOneWidget);

      expect(await _back(tester), isTrue);
      expect(_field, findsNothing);
      expect(app.selected.ids, hasLength(2));
      expect(_location(tester), _songs);
    });

    _scenario('Playlists list: with the panel expanded the first Back '
        'collapses it only, the second closes the filter', (tester) async {
      final app = await _pump(tester, width: 400);
      await _go(tester, '/playlists');
      await _openFilter(tester);
      app.selection.addRange(app.trackIds.take(2));
      app.selection.setExpanded(true);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));

      expect(await _back(tester), isTrue);
      expect(app.selected.expanded, isFalse);
      expect(_field, findsOneWidget);

      expect(await _back(tester), isTrue);
      expect(_field, findsNothing);
      expect(_location(tester), '/playlists');
    });
  });

  group('desktop shell', () {
    _scenario('Songs: Esc with focus on the page closes the filter, the '
        'next Esc goes back', (tester) async {
      await _pump(tester, width: 1280);
      await _go(tester, '/library/albums');
      await _go(tester, _songs);
      await _openFilter(tester);

      await _escOutsideField(tester);
      expect(_field, findsNothing);
      expect(_location(tester), _songs);

      await _escOutsideField(tester);
      expect(_location(tester), '/library/albums');
    });

    _scenario('album page: Esc closes the filter, the next Esc goes back', (
      tester,
    ) async {
      await _pump(tester, width: 1280);
      await _go(tester, _songs);
      final album = LibraryLocations.album(
        AlbumKey.decode(albumId('Blue', 'Zed'))!,
      );
      await _go(tester, album);
      await _openFilter(tester);

      await _escOutsideField(tester);
      expect(_field, findsNothing);
      expect(_location(tester), album);

      await _escOutsideField(tester);
      expect(_location(tester), _songs);
    });

    _scenario('History: Esc closes the filter, the next Esc goes back', (
      tester,
    ) async {
      await _pump(tester, width: 1280);
      await _go(tester, '/playlists');
      await _go(tester, _history);
      await _openFilter(tester);

      await _escOutsideField(tester);
      expect(_field, findsNothing);
      expect(_location(tester), _history);

      await _escOutsideField(tester);
      expect(_location(tester), '/playlists');
    });

    _scenario('Esc in the filter field closes the filter and stays', (
      tester,
    ) async {
      await _pump(tester, width: 1280);
      await _go(tester, _songs);
      await _openFilter(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      expect(_field, findsNothing);
      expect(_location(tester), _songs);
    });

    _scenario('Esc that collapses the selection panel closes nothing else', (
      tester,
    ) async {
      final app = await _pump(tester, width: 1280);
      await _go(tester, '/library/albums');
      await _go(tester, _songs);
      await _openFilter(tester);
      app.selection.addRange(app.trackIds.take(2));
      app.selection.setExpanded(true);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));

      await _escOutsideField(tester);
      expect(app.selected.expanded, isFalse);
      expect(_field, findsOneWidget);
      expect(_location(tester), _songs);

      await _escOutsideField(tester);
      expect(_field, findsNothing);
      expect(_location(tester), _songs);
    });

    _scenario('Esc with a dialog open closes the dialog, not the filter', (
      tester,
    ) async {
      await _pump(tester, width: 1280);
      await _go(tester, _songs);
      await _openFilter(tester);
      showKDialog<void>(
        tester.element(find.byType(Scaffold).first),
        builder: (_) => const AlertDialog(content: Text('a dialog')),
      );
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      expect(find.text('a dialog'), findsNothing);
      expect(_field, findsOneWidget);
    });

    _scenario('artist page whose songs go away: Esc goes back, it is not '
        'swallowed by the gone filter', (tester) async {
      final app = await _pump(tester, width: 1280);
      final db = await _seedKay(app);
      await _go(tester, _songs);
      await _go(tester, LibraryLocations.artist(ArtistKey('kay')));
      await _openFilter(tester);

      await _dropKaySong(tester, db);
      expect(_field, findsNothing);

      await _escOutsideField(tester);
      expect(_location(tester), _songs);
    });

    _scenario('the page takes no focus while its filter is closed', (
      tester,
    ) async {
      await _pump(tester, width: 1280);
      await _go(tester, _songs);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump();
      expect(_focusLabel(), isNot('LibraryListFrame'));

      // Open and close the filter: the page lets go again.
      await _openFilter(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleIo(tester, rounds: 2, step: const Duration(seconds: 2));
      expect(_field, findsNothing);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump();
      expect(_focusLabel(), isNot('LibraryListFrame'));

      // Tab never lands on the page's own node.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(_focusLabel(), isNot('LibraryListFrame'));
      }
    });
  });
}
