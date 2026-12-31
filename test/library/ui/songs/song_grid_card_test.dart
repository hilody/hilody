import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/ui/songs/song_grid_card.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/fake_local_copies.dart';
import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../browse/support/library_fixture.dart';
import '../menus/menu_pump.dart';
import '../support/library_harness.dart';

final _en = AppLocalizationsEn();
const _context = PlayContext(PlayContextKind.home, ref: 'recent');

/// One [SongGridCard] over the library harness (a real database, so the menu
/// and the heart work), in a box as wide as a shelf card.
Future<(LibraryHarness, FakePlaybackCommands)> _pump(
  WidgetTester tester,
  TrackInfo Function(int localId) info, {
  CloudAvailability availability = CloudAvailability.removed,
  void Function(String)? reAdd,
  required bool selectable,
  LocalCopies? Function(int localId)? copies,
}) async {
  final playback = FakePlaybackCommands();
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    playback: playback,
    overrides: [
      ...blockedSourceOverrides(),
      // The library's one track is id 1.
      if (copies != null) localCopiesProvider.overrideWithValue(copies(1)),
      if (reAdd != null) ...[
        cloudAccountResolverProvider.overrideWithValue(
          (_, _) => (
            uid: 'old',
            kind: 'webdav',
            name: 'NAS',
            availability: availability,
            block: null,
            refreshesSongs: false,
          ),
        ),
        openCloudAccountReAddProvider.overrideWithValue((_, uid) => reAdd(uid)),
      ],
    ],
  );
  final id = await addLibraryTrack(
    h.db,
    source: h.sourceId,
    locator: 'Blue/1.flac',
    title: 'So What',
    artists: ['Miles'],
    album: 'Blue',
  );
  final song = info(id);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 150,
              height: 260,
              child: SongGridCard(
                info: song,
                index: 0,
                ids: [song.id],
                playContext: _context,
                selectable: selectable,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (h, playback);
}

KGridCard _card(WidgetTester tester) =>
    tester.widget<KGridCard>(find.byType(KGridCard));

TrackInfo _local(int id) => TrackInfo(
  id: TrackId(id),
  title: 'So What',
  artist: 'Miles',
  album: 'Blue',
  status: TrackAvailability.present,
  relPath: 'Blue/1.flac',
  durationMs: 180000,
);

void main() {
  testWidgets('an offline cloud card with a local copy plays on tap', (
    t,
  ) async {
    final (_, playback) = await _pump(
      t,
      _local,
      availability: CloudAvailability.offline,
      reAdd: (_) {},
      selectable: false,
      copies: (id) => FakeLocalCopies()
        ..ready = {id: const LocalCopyFile(fileName: '1.flac', format: 'flac')},
    );
    expect(_card(t).dimmed, isFalse);
    await t.tap(find.byType(KGridCard));
    await t.pump();
    expect(playback.calls.single, isA<PlayTracksCall>());
  });

  testWidgets('a dimmed unreachable cloud account still plays on tap', (
    t,
  ) async {
    final (_, playback) = await _pump(
      t,
      (id) => localSong(id: id),
      selectable: true,
      availability: CloudAvailability.unreachable,
      reAdd: (_) {},
    );
    expect(_card(t).dimmed, isTrue);
    await t.tap(find.text('Blinding Lights').first);
    await t.pump();
    expect(playback.calls.single, isA<PlayTracksCall>());
  });

  testWidgets('deleted cloud account offers re-add instead of playing', (
    t,
  ) async {
    String? opened;
    await _pump(
      t,
      (id) => localSong(id: id),
      selectable: true,
      reAdd: (id) => opened = id,
    );
    await t.tap(find.text('Blinding Lights').first);
    await t.pumpAndSettle();
    expect(find.text('NAS was deleted'), findsOneWidget);
    await t.tap(find.text('Add again'));
    expect(opened, 'old');
  });

  group('not selectable (a Home shelf)', () {
    testWidgets('long press opens the song menu and selects nothing', (
      tester,
    ) async {
      final (h, _) = await _pump(tester, _local, selectable: false);
      await tester.longPress(find.text('So What'));
      await pumpMenu(tester);
      expect(byMenuAction('Play next'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      expect(h.container.read(librarySelectionProvider).isEmpty, isTrue);
    });

    testWidgets('an active selection shows on the card and hides the heart', (
      tester,
    ) async {
      final (h, _) = await _pump(tester, _local, selectable: false);
      h.container.read(librarySelectionProvider.notifier).toggle(TrackId(1));
      await tester.pump();
      expect(_card(tester).selecting, isTrue);
      expect(_card(tester).selected, isTrue);
      // The heart hides while selecting, so tapping the corner toggles too.
      expect(find.byType(SongFavoriteButton), findsNothing);
    });

    testWidgets('a tap toggles selection while a selection is active', (
      tester,
    ) async {
      final (h, playback) = await _pump(tester, _local, selectable: false);
      h.container.read(librarySelectionProvider.notifier).toggle(TrackId(99));
      await tester.pump();
      await tester.tap(find.text('So What'));
      await tester.pump();
      expect(playback.calls, isEmpty);
      expect(h.container.read(librarySelectionProvider).ids, [
        TrackId(99),
        TrackId(1),
      ]);
      expect(_card(tester).selected, isTrue);
    });
  });

  for (final (name, key) in [
    ('Ctrl', LogicalKeyboardKey.controlLeft),
    ('Shift', LogicalKeyboardKey.shiftLeft),
  ]) {
    testWidgets('$name + click on a card that is not selectable plays', (
      tester,
    ) async {
      final (h, playback) = await _pump(tester, _local, selectable: false);
      await tester.sendKeyDownEvent(key);
      await tester.tap(find.text('So What'));
      await tester.sendKeyUpEvent(key);
      await tester.pump();
      expect(playback.calls.single, isA<PlayTracksCall>());
      expect(h.container.read(librarySelectionProvider).isEmpty, isTrue);
    });
  }

  testWidgets(
    'a selectable card (the Songs grid) still selects on long press',
    (tester) async {
      final (h, _) = await _pump(tester, _local, selectable: true);
      await tester.longPress(find.text('So What'));
      await tester.pump();
      expect(h.container.read(librarySelectionProvider).isEmpty, isFalse);
    },
  );

  group('an online song whose source cannot play', () {
    final online = onlineSong();

    TrackInfo song(int _) => online;

    testWidgets('locked: dimmed, line 3 is the source, a tap says why', (
      tester,
    ) async {
      final (h, playback) = await _pump(tester, song, selectable: false);
      h.container.read(testSourcesProvider.notifier).set(lockedSources());
      await tester.pump();
      expect(_card(tester).dimmed, isTrue);
      expect(_card(tester).broken, isFalse);
      expect(_card(tester).detail, 'Audius');
      await tester.tap(find.text('Shape of You'));
      await tester.pump();
      expect(playback.calls, isEmpty);
      expect(
        find.text(_en.onlineSourcesFreeLine(freeStreamingLimit)),
        findsOneWidget,
      );
    });

    testWidgets('removed: error line with the plugin gone, nothing plays', (
      tester,
    ) async {
      final (h, playback) = await _pump(tester, song, selectable: false);
      h.container.read(testSourcesProvider.notifier).set(removedSources());
      await tester.pump();
      expect(_card(tester).broken, isTrue);
      expect(_card(tester).dimmed, isTrue);
      expect(_card(tester).detail, contains('Audius'));
      await tester.tap(find.text('Shape of You'));
      await tester.pump();
      expect(playback.calls, isEmpty);
      expect(find.text(_en.libraryRowPluginGoneTap('Audius')), findsOneWidget);
    });

    testWidgets('the heart and the menu still work', (tester) async {
      final (h, _) = await _pump(tester, song, selectable: false);
      h.container.read(testSourcesProvider.notifier).set(lockedSources());
      await tester.pump();
      expect(find.byType(SongFavoriteButton), findsOneWidget);
      await tester.longPress(find.text('Shape of You'));
      await pumpMenu(tester);
      // The fixed action bar remains visible. Playback slots are disabled in
      // place so the other actions do not move when the plugin is unavailable.
      expect(byMenuAction(_en.libraryMenuAddToPlaylist), findsOneWidget);
      expect(find.byType(KMenuActionBar), findsOneWidget);
    });

    for (final (state, source, reason) in [
      (
        'locked',
        lockedSources(),
        _en.onlineSourcesFreeLine(freeStreamingLimit),
      ),
      ('removed', removedSources(), _en.libraryRowPluginGoneTap('Audius')),
    ]) {
      testWidgets('$state source: the play slots are off and say why', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final (h, playback) = await _pump(tester, song, selectable: false);
        h.container.read(testSourcesProvider.notifier).set(source);
        await tester.pump();
        await tester.longPress(find.text('Shape of You'));
        await pumpMenu(tester);
        for (final (label, name) in [
          (_en.libraryMenuBarNext, _en.libraryMenuPlayNext),
          (_en.libraryMenuBarQueueEnd, _en.libraryMenuAddToQueueEnd),
        ]) {
          expect(byMenuAction('$name, $reason'), findsOneWidget);
          expect(
            tester.getSemantics(find.bySemanticsLabel('$name, $reason')),
            matchesSemantics(
              label: '$name, $reason',
              isButton: true,
              hasEnabledState: true,
            ),
          );
          await tester.tap(find.text(label), warnIfMissed: false);
          await tester.pumpAndSettle();
        }
        expect(playback.calls, isEmpty);
        expect(find.byType(KMenuActionBar), findsOneWidget);
        // The header heart still works when playback is unavailable.
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: byIconButton(_en.libraryFavoriteAdd),
          ),
        );
        await pumpMenu(tester);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: byIconButton(_en.libraryFavoriteAdd),
          ),
          findsNothing,
        );
        semantics.dispose();
      });
    }

    testWidgets('the card recovers when the plugin comes back', (tester) async {
      final (h, playback) = await _pump(tester, song, selectable: false);
      final sources = h.container.read(testSourcesProvider.notifier)
        ..set(removedSources());
      await tester.pump();
      expect(_card(tester).dimmed, isTrue);
      sources.set(availableSources());
      await tester.pump();
      expect(_card(tester).dimmed, isFalse);
      expect(_card(tester).broken, isFalse);
      expect(_card(tester).detail, 'Divide • 3:53');
      await tester.tap(find.text('Shape of You'));
      await tester.pump();
      expect(playback.calls.single, isA<PlayTracksCall>());
    });

    testWidgets('screen readers hear the source of an online card only', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, song, selectable: false);
      expect(_card(tester).semanticsNote, 'Source: Audius');
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      final handle2 = tester.ensureSemantics();
      await _pump(tester, _local, selectable: false);
      expect(_card(tester).semanticsNote, isNull);
      handle2.dispose();
    });
  });
}
