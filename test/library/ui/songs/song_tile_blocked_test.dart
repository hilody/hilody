import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show cloudAccountStatesAppOverride;
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/songs/song_list.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../playback/support/fake_local_copies.dart';
import '../../../support/memory_settings_store.dart';

import '../../../support/test_cloud_connections.dart';

const _context = PlayContext(PlayContextKind.songs);

class _Host {
  _Host(this.container, this.playback);
  final ProviderContainer container;
  final FakePlaybackCommands playback;

  void sources(RemoteSources next) =>
      container.read(testSourcesProvider.notifier).set(next);
}

/// Rows of [songs] in one list; [tile] adjusts each row.
Future<_Host> _pump(
  WidgetTester tester,
  List<TrackInfo> songs, {
  RemoteSources? sources,
  SongTile Function(TrackInfo info, int index, List<TrackInfo> all)? tile,
  CloudAvailability availability = CloudAvailability.removed,
  void Function(String)? reAdd,
  Locale locale = const Locale('vi'),
  LocalCopies? copies,
  Widget? body,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final playback = FakePlaybackCommands();
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playbackCommandsProvider.overrideWithValue(playback),
        favoriteTrackIdsProvider.overrideWith((ref) => Stream.value(const {})),
        isCurrentTrackProvider.overrideWith((ref, id) => false),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ...blockedSourceOverrides(),
        if (copies != null) localCopiesProvider.overrideWithValue(copies),
        ...overrides,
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
          openCloudAccountReAddProvider.overrideWithValue(
            (_, uid) => reAdd(uid),
          ),
        ],
      ],
      child: Builder(
        builder: (context) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: locale,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body:
                  body ??
                  Column(
                    children: [
                      for (final (i, info) in songs.indexed)
                        tile?.call(info, i, songs) ??
                            SongTile(
                              key: ValueKey(info.id),
                              info: info,
                              index: i,
                              ids: [for (final s in songs) s.id],
                              playContext: _context,
                            ),
                    ],
                  ),
            ),
          );
        },
      ),
    ),
  );
  final host = _Host(container, playback);
  if (sources != null) host.sources(sources);
  await tester.pump();
  return host;
}

KMediaCard _cardOf(WidgetTester tester, String title) => tester
    .widgetList<KMediaCard>(find.byType(KMediaCard))
    .firstWhere((c) => c.title == title);

void main() {
  testWidgets('an extension dims a row or reddens its third line', (t) async {
    final songs = [
      localSong(title: 'Plain'),
      localSong(id: 3, title: 'Failed'),
      localSong(id: 4, title: 'Faded'),
    ];
    final host = await _pump(
      t,
      songs,
      tile: (info, i, all) => SongTile(
        info: info,
        index: i,
        ids: [for (final s in all) s.id],
        playContext: _context,
        detailLine: i == 1 ? 'No space left' : null,
        detailError: i == 1,
        dimmed: i == 2,
      ),
    );
    final (plain, failed, faded) = (
      _cardOf(t, 'Plain'),
      _cardOf(t, 'Failed'),
      _cardOf(t, 'Faded'),
    );
    expect((plain.dimmed, plain.line3Error), (false, false));
    expect((failed.dimmed, failed.line3Error), (false, true));
    expect((faded.dimmed, faded.line3Error), (true, false));
    await t.tap(find.text('Failed'));
    await t.tap(find.text('Faded'));
    await t.pump();
    expect(host.playback.calls.whereType<PlayTracksCall>(), hasLength(2));
  });

  testWidgets('a row that says why it cannot play keeps its own look', (
    t,
  ) async {
    final song = localSong();
    await _pump(
      t,
      [song],
      availability: CloudAvailability.offline,
      reAdd: (_) {},
      tile: (info, i, all) => SongTile(
        info: info,
        index: i,
        ids: [info.id],
        playContext: _context,
        detailLine: 'No space left',
        detailError: true,
      ),
    );
    final card = _cardOf(t, song.title);
    expect((card.line3, card.line3Error), ('Cần mạng · NAS', false));
    expect(card.dimmed, isTrue);
  });

  testWidgets('a dimmed unreachable account still tries playback', (t) async {
    final song = localSong();
    final host = await _pump(
      t,
      [song],
      availability: CloudAvailability.unreachable,
      reAdd: (_) {},
    );
    expect(_cardOf(t, song.title).dimmed, isTrue);
    await t.tap(find.text(song.title).first);
    await t.pump();
    expect(host.playback.calls.single, isA<PlayTracksCall>());
  });

  testWidgets(
    'left swipe on a dimmed unreachable account still queues play next',
    (t) async {
      final song = localSong();
      final host = await _pump(
        t,
        [song],
        availability: CloudAvailability.unreachable,
        reAdd: (_) {},
      );
      expect(_cardOf(t, song.title).dimmed, isTrue);
      await t.fling(find.text(song.title).first, const Offset(-400, 0), 1200);
      await t.pumpAndSettle();
      expect(host.playback.calls.whereType<PlayNextCall>(), hasLength(1));
    },
  );

  testWidgets('an offline cloud row stays dimmed and blocks tap and swipe', (
    t,
  ) async {
    final song = localSong();
    final host = await _pump(
      t,
      [song],
      availability: CloudAvailability.offline,
      reAdd: (_) {},
    );
    expect(_cardOf(t, song.title).dimmed, isTrue);
    final message = find.descendant(
      of: find.byType(SnackBar),
      matching: find.text('Không có mạng: chưa phát được bài trực tuyến'),
    );
    // A swipe only queues, so it has nothing to try again.
    await t.fling(find.text(song.title).first, const Offset(-400, 0), 1200);
    await t.pumpAndSettle();
    expect(message, findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
    expect(host.playback.calls, isEmpty);

    await t.tap(find.text(song.title).first);
    await t.pumpAndSettle();
    expect(message, findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Thử lại'), findsOneWidget);
    expect(host.playback.calls, isEmpty);
  });

  testWidgets('Try again plays after a search row left the page', (t) async {
    final song = localSong();
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    var used = 0;
    final host = await _pump(
      t,
      const [],
      availability: CloudAvailability.offline,
      reAdd: (_) {},
      overrides: [
        trackRowLoaderProvider.overrideWithValue((ids) async => [song]),
      ],
      body: ValueListenableBuilder(
        valueListenable: shown,
        builder: (_, on, _) => on
            ? CustomScrollView(
                slivers: [
                  SongSlivers.ids(
                    ids: [song.id],
                    playContext: _context,
                    onPlayed: () => used++,
                  ),
                ],
              )
            : const SizedBox(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text(song.title).first);
    await t.pumpAndSettle();
    shown.value = false;
    await t.pumpAndSettle();

    await t.tap(find.widgetWithText(SnackBarAction, 'Thử lại'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(host.playback.calls.single, isA<PlayTracksCall>());
    expect(used, 0);
  });

  testWidgets('an offline cloud row with a local copy plays on tap', (t) async {
    final song = localSong();
    final host = await _pump(
      t,
      [song],
      availability: CloudAvailability.offline,
      reAdd: (_) {},
      copies: FakeLocalCopies()
        ..ready = {
          song.id.value: const LocalCopyFile(
            fileName: '1.flac',
            format: 'flac',
          ),
        },
    );
    expect(_cardOf(t, song.title).dimmed, isFalse);
    await t.tap(find.text(song.title).first);
    await t.pump();
    expect(host.playback.calls.single, isA<PlayTracksCall>());
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
    'a DB cloud_gone Subsonic row dims through trackInfoRows and tapping shows toast while starting one throttled background refresh that clears gone on recovery',
    (t) async {
      final db = openTestDb();
      addTearDown(db.close);
      final sourceId = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'src:sub-gone-ui',
        name: 'Navidrome',
        root: 'https://nav.example',
      );
      await addMount(db, sourceId, root: 'https://nav.example');
      final trackId = TrackId(
        await addTrack(
          db,
          sourceId,
          locator: 'song-gone-1',
          title: 'Moon',
          status: TrackStatus.remote,
        ),
      );
      await (db.update(
        db.tracks,
      )..where((r) => r.id.equals(trackId.value))).write(
        const TracksCompanion(
          album: Value('Album'),
          inLibrary: Value(1),
          scanError: Value('cloud_gone'),
        ),
      );

      var now = DateTime.utc(2026, 12, 19, 12, 0, 0);
      var refreshCalls = 0;
      var recoverOnNext = false;
      final touch = CloudPlayTouch(
        traitsOf: testTraitsOf,
        db: db,
        now: () => now,
        touchAccount: (_) async {},
        refreshTrack: (id) async {
          refreshCalls++;
          if (recoverOnNext) {
            await (db.update(db.tracks)..where((r) => r.id.equals(id))).write(
              const TracksCompanion(scanError: Value(null)),
            );
          }
        },
        isAccountReady: (_) => true,
      );
      addTearDown(touch.dispose);

      final playback = FakePlaybackCommands();
      final trackProvider = StreamProvider<TrackInfo>(
        (ref) => db.select(db.tracks).watch().asyncMap((_) async {
          final rows = await loadTrackInfos(db, [trackId]);
          return rows.single;
        }),
      );

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            playbackCommandsProvider.overrideWithValue(playback),
            favoriteTrackIdsProvider.overrideWith(
              (ref) => Stream.value(const {}),
            ),
            isCurrentTrackProvider.overrideWith((ref, id) => false),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            cloudStatusProvider.overrideWith(
              (ref, uid) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
            ),
            cloudAccountStatesAppOverride,
            extensionRegistryProvider.overrideWithValue(
              ExtensionRegistry()..install(const [OnlineExtension()]),
            ),
            cloudGoneRetryProvider.overrideWithValue(
              (id, uid) => touch.refreshSong(id, uid: uid),
            ),
            ...blockedSourceOverrides(),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('vi'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final info = ref.watch(trackProvider).value;
                  if (info == null) return const SizedBox.shrink();
                  return SongTile(
                    key: ValueKey(info.id),
                    info: info,
                    index: 0,
                    ids: [info.id],
                    playContext: _context,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      // 1. Real DB scan_error='cloud_gone' -> trackInfoRows -> dimmed error row.
      var card = _cardOf(t, 'Moon');
      expect(card.dimmed, isTrue);
      expect(card.broken, isTrue);
      expect(card.line3, 'Không còn trên Navidrome');

      // 2. First tap shows toast without playing and runs one background refresh.
      await t.tap(find.text('Moon').first);
      await t.pump();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Không còn trên Navidrome'),
        ),
        findsOneWidget,
      );
      expect(playback.calls, isEmpty);
      expect(refreshCalls, 1);

      // 3. Second tap within 30 s is throttled (no second getSong).
      now = now.add(const Duration(seconds: 10));
      await t.tap(find.text('Moon').first);
      await t.pump();
      expect(playback.calls, isEmpty);
      expect(refreshCalls, 1);

      // 4. After 30 s throttle, tapping checks again; server now has the song
      //    so scan_error clears and the row un-dims automatically.
      now = now.add(const Duration(seconds: 31));
      recoverOnNext = true;
      await t.tap(find.text('Moon').first);
      await t.pumpAndSettle();
      expect(refreshCalls, 2);
      expect(playback.calls, isEmpty);

      card = _cardOf(t, 'Moon');
      expect(card.dimmed, isFalse);
      expect(card.broken, isFalse);
      expect(card.line3, 'Album');

      // Unmount widget tree before test teardown so Drift's zero-delay stream
      // cleanup timers drain inside FakeAsync.
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets('a song of a source this build lacks is dimmed and says why', (
    t,
  ) async {
    final db = openTestDb();
    addTearDown(db.close);
    final sourceId = await addSource(
      db,
      kind: 'telegram',
      name: 'Kho nhạc Telegram',
      root: '',
    );
    await addMount(db, sourceId, root: '');
    final trackId = TrackId(
      await addTrack(db, sourceId, locator: 'a.mp3', title: 'Moon'),
    );
    final playback = FakePlaybackCommands();
    final trackProvider = StreamProvider<TrackInfo>(
      (ref) => db
          .select(db.tracks)
          .watch()
          .asyncMap((_) async => (await loadTrackInfos(db, [trackId])).single),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          playbackCommandsProvider.overrideWithValue(playback),
          favoriteTrackIdsProvider.overrideWith(
            (ref) => Stream.value(const {}),
          ),
          isCurrentTrackProvider.overrideWith((ref, id) => false),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudAccountStatesAppOverride,
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          ...blockedSourceOverrides(),
        ],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final info = ref.watch(trackProvider).value;
                if (info == null) return const SizedBox.shrink();
                return SongTile(
                  key: ValueKey(info.id),
                  info: info,
                  index: 0,
                  ids: [info.id],
                  playContext: _context,
                );
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    Future<void> tapAndExpect(String line, String message) async {
      final card = _cardOf(t, 'Moon');
      expect((card.line3, card.dimmed, card.broken), (line, true, false));
      await t.tap(find.text('Moon').first);
      await t.pump();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(message),
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBarAction), findsNothing);
      expect(playback.calls, isEmpty);
    }

    await tapAndExpect(
      'Bản này không hỗ trợ · Kho nhạc Telegram',
      'Bản Hilody này không hỗ trợ tài khoản “Kho nhạc Telegram”.',
    );
    // The first bar leaves before the next tap.
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);

    await (db.update(db.sources)..where((s) => s.id.equals(sourceId))).write(
      const SourcesCompanion(deletedAt: Value(1)),
    );
    await t.pumpAndSettle();
    await tapAndExpect(
      'Đã xoá tài khoản · Kho nhạc Telegram',
      'Bản Hilody này không hỗ trợ loại tài khoản này.',
    );

    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 1));
  });

  testWidgets('deleted cloud account offers re-add instead of playing', (
    t,
  ) async {
    String? opened;
    await _pump(t, [localSong()], reAdd: (id) => opened = id);
    await t.tap(find.text('Blinding Lights').first);
    await t.pumpAndSettle();
    expect(find.text('NAS đã bị xoá'), findsOneWidget);
    await t.tap(find.text('Thêm lại'));
    expect(opened, 'old');
  });

  final online = onlineSong();
  final local = localSong();

  group('state of the source', () {
    testWidgets('a local row and an online row that plays look as before', (
      tester,
    ) async {
      await _pump(tester, [online, local]);
      for (final song in [online, local]) {
        final card = _cardOf(tester, song.title);
        expect(card.line3, song.album);
        expect(card.dimmed, isFalse);
        expect(card.broken, isFalse);
      }
    });

    testWidgets('screen readers hear the source on an online row only', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [online, local]);
      expect(_cardOf(tester, online.title).semanticsNote, 'Nguồn: Audius');
      expect(_cardOf(tester, local.title).semanticsNote, isNull);
      handle.dispose();
    });

    testWidgets(
      'a removed plugin: dimmed, state in line 3, line 2 the artist',
      (tester) async {
        await _pump(tester, [online], sources: removedSources());
        final card = _cardOf(tester, online.title);
        expect(card.line3, 'Plugin đã gỡ · Audius');
        expect(card.line2, 'Ed Sheeran');
        expect(card.broken, isTrue);
        expect(card.dimmed, isTrue);
      },
    );

    testWidgets('a locked source: dimmed, quiet colour, source in line 3', (
      tester,
    ) async {
      await _pump(tester, [online], sources: lockedSources());
      final card = _cardOf(tester, online.title);
      expect(card.line3, 'Audius');
      expect(card.broken, isFalse);
      expect(card.dimmed, isTrue);
    });

    testWidgets('no plugin row of that id: still says the state, no dangling '
        'separator', (tester) async {
      await _pump(tester, [
        onlineSong(install: 'never-installed'),
      ], sources: removedSources());
      expect(_cardOf(tester, online.title).line3, 'Plugin đã gỡ');
    });

    testWidgets('the state follows the plugin while the page is open', (
      tester,
    ) async {
      final h = await _pump(tester, [online], sources: removedSources());
      expect(_cardOf(tester, online.title).broken, isTrue);
      h.sources(availableSources());
      await tester.pump();
      expect(_cardOf(tester, online.title).broken, isFalse);
      expect(_cardOf(tester, online.title).dimmed, isFalse);
      expect(_cardOf(tester, online.title).line3, 'Divide');
      h.sources(lockedSources());
      await tester.pump();
      expect(_cardOf(tester, online.title).line3, 'Audius');
    });

    testWidgets('a missing file wins over the source state', (tester) async {
      await _pump(
        tester,
        [online],
        sources: removedSources(),
        tile: (info, i, all) => SongTile(
          info: info,
          index: i,
          ids: [info.id],
          playContext: _context,
          unavailable: true,
        ),
      );
      final card = _cardOf(tester, online.title);
      expect(card.missing, isTrue);
      expect(card.broken, isFalse);
      expect(card.line3, isNot(contains('Plugin đã gỡ')));
      expect(card.semanticsNote, 'Nguồn: Audius');
    });

    testWidgets('the time or count stays in front of the state', (
      tester,
    ) async {
      await _pump(
        tester,
        [online, local],
        sources: removedSources(),
        tile: (info, i, all) => SongTile(
          key: ValueKey(info.id),
          info: info,
          index: i,
          ids: [for (final s in all) s.id],
          playContext: _context,
          detailLine: '21:42 · lần thứ 6',
          detailPrefix: '21:42',
        ),
      );
      expect(
        _cardOf(tester, online.title).line3,
        '21:42 · Plugin đã gỡ · Audius',
      );
      expect(_cardOf(tester, local.title).line3, '21:42 · lần thứ 6');
    });

    testWidgets('English words it too', (tester) async {
      await _pump(
        tester,
        [online],
        sources: removedSources(),
        locale: const Locale('en'),
      );
      expect(_cardOf(tester, online.title).line3, 'Plugin removed · Audius');
    });
  });

  group('tap', () {
    testWidgets('a removed row says so and plays nothing', (tester) async {
      final h = await _pump(tester, [online, local], sources: removedSources());
      await tester.tap(find.text(online.title));
      await tester.pump();
      expect(find.text('Plugin Audius đã gỡ.'), findsOneWidget);
      expect(h.playback.calls, isEmpty);
    });

    testWidgets('a locked row says the Free sentence and plays nothing', (
      tester,
    ) async {
      final h = await _pump(tester, [online], sources: lockedSources());
      await tester.tap(find.text(online.title));
      await tester.pump();
      expect(
        find.text('Bản Free dùng 2 nguồn nhạc. Pro không giới hạn.'),
        findsOneWidget,
      );
      expect(h.playback.calls, isEmpty);
    });

    testWidgets('a neighbour still plays the whole list', (tester) async {
      final h = await _pump(tester, [online, local], sources: removedSources());
      await tester.tap(find.text(local.title));
      await tester.pump();
      final call = h.playback.calls.single as PlayTracksCall;
      expect(call.tracks, [online.id, local.id]);
      expect(call.startIndex, 1);
    });

    testWidgets('a row that plays still plays', (tester) async {
      final h = await _pump(tester, [online]);
      await tester.tap(find.text(online.title));
      await tester.pump();
      expect(h.playback.calls, hasLength(1));
    });

    testWidgets('while selecting, a tap selects the row', (tester) async {
      final h = await _pump(tester, [online, local], sources: removedSources());
      h.container.read(librarySelectionProvider.notifier).toggle(local.id);
      await tester.pump();
      await tester.tap(find.text(online.title));
      await tester.pump();
      expect(h.container.read(librarySelectionProvider).set, {
        local.id,
        online.id,
      });
      expect(find.text('Plugin Audius đã gỡ.'), findsNothing);
      expect(h.playback.calls, isEmpty);
    });

    testWidgets('Ctrl+click selects as on any row', (tester) async {
      final h = await _pump(tester, [online], sources: removedSources());
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text(online.title));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(h.container.read(librarySelectionProvider).set, {online.id});
      expect(find.text('Plugin Audius đã gỡ.'), findsNothing);
    });

    testWidgets('long press selects a blocked row', (tester) async {
      final h = await _pump(tester, [online], sources: removedSources());
      await tester.longPress(find.text(online.title));
      await tester.pump();
      expect(h.container.read(librarySelectionProvider).set, {online.id});
    });

    testWidgets('Enter on the focused row is a tap', (tester) async {
      final h = await _pump(tester, [online], sources: removedSources());
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.text('Plugin Audius đã gỡ.'), findsOneWidget);
      expect(h.playback.calls, isEmpty);
    });
  });

  group('swipe', () {
    testWidgets('left queues a normal row next', (tester) async {
      final h = await _pump(tester, [online]);
      await tester.fling(find.text(online.title), const Offset(-400, 0), 1200);
      await tester.pumpAndSettle();
      expect(h.playback.calls.whereType<PlayNextCall>(), hasLength(1));
    });

    testWidgets('left on a blocked row shows the message instead', (
      tester,
    ) async {
      final h = await _pump(tester, [online], sources: removedSources());
      await tester.fling(find.text(online.title), const Offset(-400, 0), 1200);
      await tester.pumpAndSettle();
      expect(find.text('Plugin Audius đã gỡ.'), findsOneWidget);
      expect(h.playback.calls, isEmpty);
    });
  });

  group('song info on a blocked row', () {
    final title = AppLocalizationsVi().libraryMenuSongInfo;

    testWidgets('swipe right opens it, as on any row', (tester) async {
      await _pump(tester, [online], sources: removedSources());
      expect(find.text(title), findsNothing);
      await tester.fling(find.text(online.title), const Offset(400, 0), 1200);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    });

    testWidgets('Alt+Enter opens it', (tester) async {
      await _pump(tester, [online], sources: removedSources());
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    });
  });

  group('rebuilds', () {
    testWidgets('a plugin change rebuilds no local row and no row of another '
        'plugin', (tester) async {
      final other = onlineSong(id: 3, install: 'inst-2', title: 'Levitating');
      await _pump(tester, [online, local, other]);
      final built = <int>[];
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, _) {
        final widget = element.widget;
        if (widget is SongTile) built.add(widget.info.id.value);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      final h = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)),
      );
      h.read(testSourcesProvider.notifier).set(removedSources());
      await tester.pump();
      expect(built, [online.id.value], reason: 'only the row of inst-1');
      expect(
        tester
            .widget<KMediaCard>(find.widgetWithText(KMediaCard, online.title))
            .broken,
        isTrue,
      );
    });
  });
}
