import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:hilody/src/database/database.dart' show TrackStatus;
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/folder_exclusion_providers.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'menu_fakes.dart';
import 'menu_pump.dart';

Future<LibraryHarness> _pump(
  WidgetTester tester, {
  String initial = '/library/songs',
  double width = 390,
  FakePlaybackCommands? playback,
  bool canReveal = true,
  FakeFolderExclusions? exclusions,
  List<Override> extraOverrides = const [],
  List<RouteBase> extraRoutes = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: initial,
    width: width,
    height: width > 1000 ? 800 : 844,
    playback: playback,
    extraRoutes: extraRoutes,
    overrides: [
      fileManagerProvider.overrideWithValue(
        FakeFileManager(canReveal: canReveal),
      ),
      if (exclusions != null)
        folderExclusionsProvider.overrideWithValue(exclusions),
      ...extraOverrides,
    ],
  );
  await addAlbum(h, 'Blue', 'Zed', year: 2001);
  await addAlbum(h, 'Amber', 'Yan', year: 2010);
  await h.settle(tester);
  return h;
}

Finder _firstMore() => find.descendant(
  of: find.byType(SongTile).first,
  matching: find.byIcon(KIcons.moreVert),
);

/// Moves a mouse over [finder], so the ⋮ of a desktop row shows.
Future<void> _hover(WidgetTester tester, Finder finder) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(tester.getCenter(finder));
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _tapAdvanced(WidgetTester tester) async {
  expect(find.text('Advanced').hitTestable(), findsOneWidget);
  await tester.tap(find.text('Advanced'));
  await pumpMenu(tester);
}

Finder _sheet() => find.byType(BottomSheet);

Finder _dialog() => find.byType(Dialog);

class _Entry implements SongLyricsEntry {
  _Entry({this.fails = false});
  final bool fails;
  int labelCalls = 0;
  final opened = <int>[];

  @override
  Future<String?> label(db, container, id, l10n) async {
    labelCalls++;
    if (fails) throw StateError('no label');
    return 'Lyrics in tag · Synced';
  }

  @override
  VoidCallback watchLabel(db, container, id, l10n, onChanged) => () {};

  @override
  Future<bool> open(
    BuildContext context,
    id, {
    VoidCallback? beforeNavigate,
  }) async {
    opened.add(id.value);
    return false;
  }
}

class _SpyLyricsSongEntry implements SongLyricsEntry {
  _SpyLyricsSongEntry();
  static const SongLyricsEntry _inner = LyricsSongEntry();
  int watchCalls = 0;
  int cancelCalls = 0;

  @override
  Future<String?> label(db, container, id, l10n) =>
      _inner.label(db, container, id, l10n);

  @override
  VoidCallback watchLabel(db, container, id, l10n, onChanged) {
    watchCalls++;
    final cancel = _inner.watchLabel(db, container, id, l10n, onChanged);
    var cancelled = false;
    return () {
      if (cancelled) return;
      cancelled = true;
      cancelCalls++;
      cancel();
    };
  }

  @override
  Future<bool> open(BuildContext context, id, {VoidCallback? beforeNavigate}) =>
      _inner.open(context, id, beforeNavigate: beforeNavigate);
}

void main() {
  testWidgets('the ⋮ of a song opens its menu on the mobile shell', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    expect(_sheet(), findsOneWidget);
    expect(
      find.descendant(of: _sheet(), matching: find.text('Amber 1')),
      findsOneWidget,
    );
    expect(find.text('Go to'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.bySemanticsLabel('Add to favorites'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Queue'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('the menu is a centred dialog on desktop; Esc closes it', (
    tester,
  ) async {
    await _pump(tester, width: 1280);
    await _hover(tester, find.byType(SongTile).first);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    expect(_dialog(), findsOneWidget);
    expect(_sheet(), findsNothing);
    final box = tester.getRect(
      find
          .descendant(of: _dialog(), matching: find.byType(ConstrainedBox))
          .first,
    );
    expect(box.center.dx, closeTo(640, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpMenu(tester);
    expect(_dialog(), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('right click opens the menu on desktop', (tester) async {
    await _pump(tester, width: 1280);
    final tile = find.byType(SongTile).first;
    final gesture = await tester.startGesture(
      tester.getCenter(tile),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await pumpMenu(tester);
    expect(_dialog(), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('Shift+F10 opens the menu of the focused row', (tester) async {
    await _pump(tester, width: 1280);
    Focus.of(tester.element(_firstMore())).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await pumpMenu(tester);
    expect(_dialog(), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets(
    'long press on an album card opens its menu, on a song it does not',
    (tester) async {
      final h = await _pump(tester, initial: '/library/albums');
      await tester.longPress(find.byType(AlbumCard).first);
      await pumpMenu(tester);
      expect(_sheet(), findsOneWidget);
      expect(
        find.descendant(of: _sheet(), matching: find.text('Amber')),
        findsWidgets,
      );
      await tester.tapAt(const Offset(195, 20));
      await pumpMenu(tester);
      expect(_sheet(), findsNothing);

      h.router.go('/library/songs');
      await tester.pump();
      await h.settle(tester);
      await tester.longPress(find.byType(SongTile).first);
      await pumpMenu(tester);
      expect(_sheet(), findsNothing);
      await unmountApp(tester);
    },
  );

  testWidgets('a sub-page keeps the parent visible and Back or Esc returns', (
    tester,
  ) async {
    await _pump(
      tester,
      width: 1280,
      extraOverrides: [songLyricsEntryProvider.overrideWithValue(_Entry())],
    );
    await _hover(tester, find.byType(SongTile).first);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    await _tapAdvanced(tester);
    expect(find.text('Remove from library'), findsOneWidget);
    expect(find.text('Go to'), findsOneWidget);
    await tester.tap(find.byType(KSheetBackHeader));
    await pumpMenu(tester);
    // Back lands where the page was left: Advanced is still in view.
    expect(find.text('Advanced'), findsOneWidget);
    await _tapAdvanced(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpMenu(tester);
    expect(_dialog(), findsOneWidget);
    expect(find.text('Advanced'), findsOneWidget);
    expect(find.text('Remove from library'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('the footer queues the ids captured when the menu opened', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await _pump(
      tester,
      initial: '/library/albums',
      playback: playback,
    );
    // Grid cards have no ⋮: long press opens the card's menu.
    await tester.longPress(find.byType(AlbumCard).first);
    await pumpMenu(tester);
    // A song arrives after the menu opened: the buttons keep their ids.
    await addAlbum(h, 'Amber', 'Yan', year: 2010, tracks: 5);
    // Same album, now with 5 songs: the buttons still carry the 3 captured.
    final count = await h.db
        .customSelect("SELECT COUNT(*) AS n FROM tracks WHERE album = 'Amber'")
        .getSingle();
    expect(count.read<int>('n'), 5);
    await tester.tap(find.text('Next'));
    await pumpMenu(tester);
    final call = playback.calls.single as PlayNextCall;
    expect(call.tracks.length, 3);
    expect(find.text('Playing next'), findsOneWidget);
    expect(_sheet(), findsNothing);
    // The harness puts its Scaffold above the navigator, so the toast would
    // sit over the next sheet.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Grid cards have no ⋮: long press opens the card's menu.
    await tester.longPress(find.byType(AlbumCard).first);
    await pumpMenu(tester);
    await tester.tap(find.text('Queue'));
    await pumpMenu(tester);
    expect(playback.calls.last, isA<EnqueueCall>());
    expect(find.text('Added to queue'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('placeholders are absent from both menu layers', (tester) async {
    final playback = FakePlaybackCommands();
    await _pump(
      tester,
      playback: playback,
      extraOverrides: [songLyricsEntryProvider.overrideWithValue(_Entry())],
    );
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    // Root menu has no "Coming soon" rows.
    expect(find.text('Coming soon'), findsNothing);
    await tester.tap(find.text('Advanced'));
    await pumpMenu(tester);
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('Move files to Trash'), findsNothing);
    expect(find.text('Delete files from device'), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Remove from library'), findsOneWidget);
    expect(_sheet(), findsNWidgets(2));
    expect(playback.calls, isEmpty);
    await unmountApp(tester);
  });

  testWidgets('Go to artist pushes the page; Back returns to the list', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    await tester.tap(find.text('Go to'));
    await pumpMenu(tester);
    await tester.tap(find.text('Yan').last);
    await pumpMenu(tester);
    await h.settle(tester);
    final artist = ArtistKey(groupKey('Yan'));
    expect(h.location, contains(artist.encode()));
    h.router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.location, '/library/songs');
    await unmountApp(tester);
  });

  testWidgets('the menu of a song on its album page has no link back', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.router.push('/library/albums/${albumId('Blue', 'Zed')}');
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    await tester.tap(find.text('Go to'));
    await pumpMenu(tester);
    expect(find.text('Album'), findsNothing);
    expect(find.text('Artist'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('the header heart sets the favorite of the captured track', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    await tester.tap(
      find.descendant(
        of: _sheet(),
        matching: find.bySemanticsLabel('Add to favorites'),
      ),
    );
    await pumpMenu(tester);
    // The heart toggles in place. Close the sheet before reopening it.
    expect(_sheet(), findsOneWidget);
    expect(
      find.descendant(
        of: _sheet(),
        matching: find.bySemanticsLabel('Remove from favorites'),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpMenu(tester);
    expect(_sheet(), findsNothing);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    expect(
      find.descendant(
        of: _sheet(),
        matching: find.bySemanticsLabel('Remove from favorites'),
      ),
      findsOneWidget,
    );
    await unmountApp(tester);
  });

  testWidgets('a track that is gone says so instead of opening', (
    tester,
  ) async {
    final h = await _pump(tester);
    final info = tester.widget<SongTile>(find.byType(SongTile).first).info;
    await h.db.customUpdate(
      'UPDATE tracks SET status = ?, missing_since = ? WHERE id = ?',
      variables: [
        Variable.withString(TrackStatus.missing),
        Variable.withInt(1),
        Variable.withInt(info.id.value),
      ],
      updates: {h.db.tracks},
    );
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    expect(_sheet(), findsNothing);
    expect(find.text('This is no longer in your library.'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets(
    'a menu read that never ends is given up, and the next tap tries',
    (tester) async {
      final h = await pumpLibrary(
        tester,
        overrides: [
          favoriteTrackIdsProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      await addAlbum(h, 'Blue', 'Zed');
      await h.settle(tester);
      await tester.tap(_firstMore());
      await tester.pump(const Duration(seconds: 11));
      expect(find.text('Could not open the menu'), findsOneWidget);
      expect(_sheet(), findsNothing);
      // The flag is free again: a second tap starts a new load, which fails
      // the same way.
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(_firstMore());
      await tester.pump(const Duration(seconds: 11));
      expect(find.text('Could not open the menu'), findsOneWidget);
      await unmountApp(tester);
    },
  );

  testWidgets('the song menu shows the lyrics source row and opens it', (
    tester,
  ) async {
    final entry = _Entry();
    await _pump(
      tester,
      extraOverrides: [songLyricsEntryProvider.overrideWithValue(entry)],
    );
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    expect(find.text('Lyrics source'), findsOneWidget);
    expect(find.text('Lyrics in tag · Synced'), findsOneWidget);
    expect(entry.labelCalls, 1);
    await tester.tap(find.text('Lyrics source'));
    await pumpMenu(tester);
    expect(entry.opened, hasLength(1));
    // Lyrics source runs over the menu: returning false leaves the menu open.
    expect(_sheet(), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a failing label leaves the row without a subtitle', (
    tester,
  ) async {
    await _pump(
      tester,
      extraOverrides: [
        songLyricsEntryProvider.overrideWithValue(_Entry(fails: true)),
      ],
    );
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    expect(_sheet(), findsOneWidget);
    expect(find.text('Lyrics source'), findsOneWidget);
    expect(find.text('Lyrics in tag · Synced'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets(
    'C11: choosing No lyrics in stacked modal refreshes open menu subtitle',
    (tester) async {
      final h = await _pump(
        tester,
        extraOverrides: [
          songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
        ],
      );
      final firstId = await tester.runAsync(() async {
        final rows = await h.db.select(h.db.tracks).get();
        final amber = rows.firstWhere((r) => r.title == 'Amber 1');
        final id = TrackId(amber.id);
        await PinStore(h.db).put(
          id,
          providerId: 'lrclib',
          providerName: 'LRCLIB',
          remoteId: 'r1',
          syncedText: '[00:01.00]Hello',
          now: 1,
        );
        return id;
      });
      expect(firstId!.value, greaterThan(0));

      await tester.tap(_firstMore());
      await pumpMenu(tester);
      expect(find.text('Lyrics source'), findsOneWidget);
      expect(find.text('LRCLIB · Synced'), findsOneWidget);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(find.text('Don’t show lyrics'), findsOneWidget);

      await tester.tap(find.text('Don’t show lyrics'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      // The revealed menu stays open and updates its subtitle to "Lyrics off".
      expect(_sheet(), findsOneWidget);
      expect(find.text('LRCLIB · Synced'), findsNothing);
      expect(find.text('Lyrics off'), findsOneWidget);
      await unmountApp(tester);
    },
  );

  testWidgets(
    'C11: widening past 1200 dp during Back reverse animation keeps live lyrics label valid',
    (tester) async {
      final spy = _SpyLyricsSongEntry();
      final h = await _pump(
        tester,
        extraOverrides: [songLyricsEntryProvider.overrideWithValue(spy)],
      );
      await tester.runAsync(() async {
        final rows = await h.db.select(h.db.tracks).get();
        final amber = rows.firstWhere((r) => r.title == 'Amber 1');
        await PinStore(h.db).put(
          TrackId(amber.id),
          providerId: 'lrclib',
          providerName: 'LRCLIB',
          remoteId: 'r1',
          syncedText: '[00:01.00]Hello',
          now: 1,
        );
      });

      await tester.tap(_firstMore());
      await pumpMenu(tester);
      expect(find.text('Lyrics source'), findsOneWidget);
      expect(find.text('LRCLIB · Synced'), findsOneWidget);
      final liveLabel =
          tester
                  .widgetList<ValueListenableBuilder<String>>(
                    find.byType(ValueListenableBuilder<String>),
                  )
                  .firstWhere(
                    (w) => w.valueListenable.value == 'LRCLIB · Synced',
                  )
                  .valueListenable
              as ValueNotifier<String>;
      expect(spy.watchCalls, 1);
      expect(spy.cancelCalls, 0);

      // Dismiss the menu with Back and flush microtasks so openSongMenu's
      // logical completion runs while the reverse animation is still active.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      expect(spy.cancelCalls, 1);
      expect(_sheet(), findsOneWidget);

      // Widen past 1200 dp mid-reverse: KMenuPanel adds a Scrollbar and
      // rebuilds its list subtree, re-subscribing to the live lyrics label.
      tester.view.physicalSize = const Size(1280, 800);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(tester.takeException(), isNull);
      }

      expect(_sheet(), findsNothing);
      expect(_dialog(), findsNothing);
      // Verify the live label notifier is actually disposed (no leak).
      expect(() => liveLabel.addListener(() {}), throwsFlutterError);
      await unmountApp(tester);
    },
  );

  testWidgets(
    'C11: widening past 1200 dp during coordinated exit after plugin action keeps live lyrics label valid',
    (tester) async {
      final spy = _SpyLyricsSongEntry();
      final h = await _pump(
        tester,
        extraOverrides: [songLyricsEntryProvider.overrideWithValue(spy)],
        extraRoutes: [
          GoRoute(
            path: '/settings/plugins',
            builder: (_, _) => const Text('plugin store page'),
          ),
        ],
      );
      await tester.runAsync(() async {
        final rows = await h.db.select(h.db.tracks).get();
        final amber = rows.firstWhere((r) => r.title == 'Amber 1');
        await PinStore(h.db).put(
          TrackId(amber.id),
          providerId: 'lrclib',
          providerName: 'LRCLIB',
          remoteId: 'r1',
          syncedText: '[00:01.00]Hello',
          now: 1,
        );
      });

      await tester.tap(_firstMore());
      await pumpMenu(tester);
      expect(find.text('LRCLIB · Synced'), findsOneWidget);
      final liveLabel =
          tester
                  .widgetList<ValueListenableBuilder<String>>(
                    find.byType(ValueListenableBuilder<String>),
                  )
                  .firstWhere(
                    (w) => w.valueListenable.value == 'LRCLIB · Synced',
                  )
                  .valueListenable
              as ValueNotifier<String>;

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(find.text('Add an online lyrics source'), findsOneWidget);

      // Trigger the plugin action so both sheets exit together; flush
      // microtasks, then widen past 1200 dp during the reverse animation.
      await tester.tap(find.text('Add an online lyrics source'));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      expect(spy.cancelCalls, 1);

      tester.view.physicalSize = const Size(1280, 800);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(tester.takeException(), isNull);
      }

      expect(_sheet(), findsNothing);
      expect(_dialog(), findsNothing);
      // Verify the live label notifier is actually disposed (no leak).
      expect(() => liveLabel.addListener(() {}), throwsFlutterError);
      await unmountApp(tester);
    },
  );
}
