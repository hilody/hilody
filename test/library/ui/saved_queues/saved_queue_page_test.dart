import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/ui/saved_queues/saved_queue_hero.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import 'support/fake_saved_queue_store.dart';
import 'support/saved_queue_harness.dart';

/// The player saves the queue it replaces, and the store keeps the newest 20.
class _SavingPlayback extends FakePlaybackCommands {
  _SavingPlayback(this.store);

  final FakeSavedQueueStore store;

  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) {
    store.set([_q(uid: 'replaced'), ...store.queues].take(20).toList());
    return super.playTracks(
      tracks,
      startIndex: startIndex,
      shuffle: shuffle,
      context: context,
    );
  }
}

final _saved = DateTime(2026, 11, 21, 21, 17).millisecondsSinceEpoch;

PlaylistDetail _q({
  String uid = 'a',
  List<int> ids = const [1, 2, 3, 4, 5],
  Set<int> missing = const {},
  Set<int> remote = const {},
  String? kind = 'album',
  String? label = 'm-tp M-TP',
}) => savedQueue(
  uid,
  savedAt: _saved,
  ids: ids,
  missing: missing,
  remote: remote,
  kind: kind,
  label: label,
);

Future<SavedQueueHarness> _pump(
  WidgetTester t,
  PlaylistDetail queue, {
  FakePlaybackCommands? playback,
  FakeSavedQueueStore? store,
  double width = 400,
  double textScale = 1,
  bool animations = true,
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) => pumpSavedQueues(
  t,
  store: store ?? FakeSavedQueueStore([queue]),
  start: '/playlists/queues/${queue.summary.uid}',
  playback: playback,
  width: width,
  textScale: textScale,
  animations: animations,
  brightness: brightness,
  overrides: overrides,
);

FilledButton _play(WidgetTester t) => t.widget<FilledButton>(
  find.descendant(
    of: find.byType(SavedQueueHero),
    matching: find.byType(FilledButton),
  ),
);

IconButton _shuffle(WidgetTester t) => t.widget<IconButton>(
  find.descendant(
    of: find.byType(SavedQueueHero),
    matching: find.byType(IconButton),
  ),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('vi');
  });

  group('hero', () {
    testWidgets('name, songs and length, source', (t) async {
      await _pump(t, _q(ids: List.generate(24, (i) => i + 1)));
      final name = find.text('Hôm nay · 21:17');
      // The name is in the hero; the header shows it only once scrolled out.
      expect(name, findsOneWidget);
      expect(find.text('24 bài · 24 phút'), findsOneWidget);
      expect(find.text('Từ album m-tp M-TP'), findsOneWidget);
    });

    testWidgets('no source: no "From" line', (t) async {
      await _pump(t, _q(kind: null));
      expect(find.textContaining('Từ '), findsNothing);
    });

    testWidgets('a queue from a playlist says so; a plain queue says nothing', (
      t,
    ) async {
      await _pump(t, _q(kind: 'playlist', label: 'Chạy bộ'));
      expect(find.text('Từ playlist Chạy bộ'), findsOneWidget);
    });

    testWidgets('a long source at 200 % text does not overflow', (t) async {
      await _pump(
        t,
        textScale: 2,
        _q(
          kind: 'playlist',
          label: 'Những bài hát cho chuyến xe đêm từ Sài Gòn ra Vũng Tàu cuối tuần',
        ),
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('wide page: the hero is the left column', (t) async {
      await _pump(t, _q(), width: 1400);
      expect(t.takeException(), isNull);
      expect(find.byType(SavedQueueHero), findsOneWidget);
      expect(find.text('Từ album m-tp M-TP'), findsOneWidget);
    });
  });

  group('rows', () {
    testWidgets('the bar counts the songs and says the order', (t) async {
      await _pump(t, _q());
      expect(find.text(l10nOf(t).savedQueueBar(5)), findsOneWidget);
      expect(find.byType(SongTile), findsNWidgets(5));
    });

    testWidgets('at 200 % text the bar grows and keeps the whole line', (
      t,
    ) async {
      await _pump(t, _q(), width: 360, textScale: 2);
      final line = find.descendant(
        of: find.text(l10nOf(t).savedQueueBar(5)),
        matching: find.byType(RichText),
      );
      expect(t.renderObject<RenderParagraph>(line).didExceedMaxLines, isFalse);
      expect(t.getSize(line).height, greaterThan(40));
    });

    testWidgets('songs that are gone are dimmed, answer a tap and have no ✕', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      await _pump(t, _q(missing: {2, 3}), playback: playback);
      final l10n = l10nOf(t);
      expect(find.text(l10n.playlistNotInLibrary), findsNWidgets(2));
      expect(byIconButton(l10n.playlistMenuRemoveEntry), findsNothing);
      await t.tap(find.text('Song 2'));
      await settle(t);
      expect(find.text(l10n.historyMissingTap), findsOneWidget);
      expect(playback.calls, isEmpty);
    });

    testWidgets('a tap in the oldest of 20 queues keeps it and the page open', (
      t,
    ) async {
      final store = FakeSavedQueueStore([
        for (var i = 0; i < 19; i++) _q(uid: 'q$i'),
        _q(kind: 'genre', label: 'Indie'),
      ]);
      final playback = _SavingPlayback(store);
      final h = await _pump(t, _q(), store: store, playback: playback);
      await t.tap(find.text('Song 3'));
      await settle(t);
      expect(h.store.touched, ['a']);
      expect(store.queues.map((q) => q.summary.uid).take(2), ['replaced', 'a']);
      expect(find.byType(SavedQueueHero), findsOneWidget);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [1, 2, 3, 4, 5]);
      expect(call.startIndex, 2);
      expect(
        call.context,
        const PlayContext(PlayContextKind.genre, label: 'Indie'),
      );
      // A tap on a song says nothing; only ▶ and ⤮ do.
      expect(find.textContaining('Đang phát hàng đợi'), findsNothing);
    });

    testWidgets('a song listed twice: a tap starts at the tapped line', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      await _pump(
        t,
        _q(ids: [1, 2, 3, 2], missing: {1}),
        playback: playback,
      );
      await t.tap(find.text('Song 2').last);
      await settle(t);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [2, 3, 2]);
      expect(call.startIndex, 2);
    });

    testWidgets('Enter on a row goes the same way', (t) async {
      final playback = FakePlaybackCommands();
      final h = await _pump(t, _q(), playback: playback);
      final focus = Focus.of(t.element(find.text('Song 2')));
      focus.requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(h.store.touched, ['a']);
      expect((playback.calls.single as PlayTracksCall).startIndex, 1);
    });

    testWidgets('while selecting, a tap selects and plays nothing', (t) async {
      final playback = FakePlaybackCommands();
      final h = await _pump(t, _q(), playback: playback);
      await t.longPress(find.text('Song 1'), kind: PointerDeviceKind.touch);
      await settle(t);
      await t.tap(find.text('Song 3'));
      await settle(t);
      expect(h.container.read(librarySelectionProvider).ids, hasLength(2));
      expect(h.store.touched, isEmpty);
      expect(playback.calls, isEmpty);
    });

    testWidgets(
      'a song its source cannot play: a tap says why, moves nothing',
      (t) async {
        final playback = FakePlaybackCommands();
        final base = _q(ids: [1]);
        final queue = PlaylistDetail(
          summary: base.summary,
          entries: [PlaylistEntryView(id: 0, uid: 'a-e0', info: onlineSong())],
        );
        final h = await pumpSavedQueues(
          t,
          store: FakeSavedQueueStore([queue]),
          start: '/playlists/queues/a',
          playback: playback,
          overrides: [
            remoteSourcesProvider.overrideWithValue(removedSources()),
          ],
        );
        await t.tap(find.text('Shape of You'));
        await settle(t);
        expect(find.text('Plugin Audius đã gỡ.'), findsOneWidget);
        expect(h.store.touched, isEmpty);
        expect(playback.calls, isEmpty);
      },
    );

    testWidgets('a tap starts the playable songs from that one', (t) async {
      final playback = FakePlaybackCommands();
      await _pump(
        t,
        _q(kind: 'genre', label: 'Indie', ids: [1, 2, 3, 4, 5], missing: {3}),
        playback: playback,
      );
      await t.tap(find.text('Song 4'));
      await settle(t);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [1, 2, 4, 5]);
      expect(call.startIndex, 2);
      expect(call.shuffle, isFalse);
      expect(
        call.context,
        const PlayContext(PlayContextKind.genre, label: 'Indie'),
      );
    });

    testWidgets('Try again plays after the page is gone', (t) async {
      final playback = FakePlaybackCommands();
      final h = await _pump(
        t,
        _q(),
        playback: playback,
        overrides: [
          cloudAccountResolverProvider.overrideWithValue(
            (_, _) => (
              uid: 'box',
              kind: 'webdav',
              name: 'Box',
              availability: CloudAvailability.offline,
              block: null,
              refreshesSongs: false,
            ),
          ),
        ],
      );
      await t.tap(find.text('Song 3'));
      await settle(t);
      h.router.go('/');
      await settle(t);
      expect(find.byType(SongTile), findsNothing);

      await t.tap(find.text(l10nOf(t).playbackNoticeRetry));
      await settle(t);
      expect(t.takeException(), isNull);
      expect((playback.calls.single as PlayTracksCall).startIndex, 2);
    });

    testWidgets('online songs are not dimmed and a tap plays from them', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      await _pump(
        t,
        _q(ids: [1, 2, 3], remote: {2}, missing: {3}),
        playback: playback,
      );
      // Only the missing song is unavailable; the online one is a normal row.
      final tiles = t.widgetList<SongTile>(find.byType(SongTile)).toList();
      expect(tiles.map((w) => w.unavailable), [false, false, true]);
      await t.tap(find.text('Song 2'));
      await settle(t);
      expect(find.text(l10nOf(t).historyMissingTap), findsNothing);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [1, 2]);
      expect(call.startIndex, 1);
    });

    testWidgets('a queue of only online songs can play', (t) async {
      await _pump(t, _q(ids: [1, 2], remote: {1, 2}));
      expect(_play(t).onPressed, isNotNull);
      expect(_shuffle(t).onPressed, isNotNull);
    });

    testWidgets('every song gone: Play and shuffle are off', (t) async {
      await _pump(t, _q(ids: [1, 2], missing: {1, 2}));
      expect(_play(t).onPressed, isNull);
      expect(_shuffle(t).onPressed, isNull);
    });
  });

  group('play', () {
    testWidgets('Play replaces the queue, moves it up and says so', (t) async {
      final playback = FakePlaybackCommands();
      final h = await _pump(
        t,
        _q(kind: 'album', label: 'X', missing: {3}),
        playback: playback,
      );
      _play(t).onPressed!();
      await settle(t);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [1, 2, 4, 5]);
      expect(call.startIndex, isNull);
      expect(call.shuffle, isFalse);
      expect(
        call.context,
        const PlayContext(PlayContextKind.album, label: 'X'),
      );
      expect(h.store.touched, ['a']);
      expect(
        find.text(
          'Đang phát hàng đợi Hôm nay · 21:17 (4 bài). Hàng đợi cũ đã được lưu.',
        ),
        findsOneWidget,
      );
      // No Undo on the toast.
      expect(find.text(l10nOf(t).libraryMenuUndo), findsNothing);
    });

    testWidgets('shuffle plays shuffled', (t) async {
      final playback = FakePlaybackCommands();
      await _pump(t, _q(kind: null), playback: playback);
      _shuffle(t).onPressed!();
      await settle(t);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.shuffle, isTrue);
      expect(call.context, const PlayContext(PlayContextKind.queue));
    });

    testWidgets('a failing write: toast, nothing played, no crash', (t) async {
      final playback = FakePlaybackCommands();
      final store = FakeSavedQueueStore([_q()])..failWrites = true;
      await _pump(t, _q(), playback: playback, store: store);
      _play(t).onPressed!();
      await settle(t);
      expect(find.text(l10nOf(t).libraryPlayFailed), findsOneWidget);
      expect(playback.calls, isEmpty);
      expect(t.takeException(), isNull);
    });
  });

  group('not found', () {
    testWidgets('a queue deleted elsewhere while open', (t) async {
      final h = await _pump(t, _q());
      expect(find.byType(SavedQueueHero), findsOneWidget);
      h.store.set(const []);
      await settle(t);
      expect(find.text(l10nOf(t).savedQueueNotFoundTitle), findsWidgets);
      expect(find.text(l10nOf(t).savedQueueNotFoundMessage), findsOneWidget);
      expect(find.byType(SavedQueueHero), findsNothing);
    });

    testWidgets('an uid that is not a saved queue', (t) async {
      await pumpSavedQueues(t, start: '/playlists/queues/nope');
      expect(find.text(l10nOf(t).savedQueueNotFoundMessage), findsOneWidget);
    });

    testWidgets('a playlist (no saved-queue info) is not shown as one', (
      t,
    ) async {
      final playlist = PlaylistDetail(
        summary: PlaylistSummary(
          id: 0,
          uid: 'p',
          name: 'Mix',
          description: '',
          isFavorites: false,
          trackCount: 1,
          durationMs: 0,
          createdAt: 0,
          updatedAt: 0,
          autoCovers: const [],
        ),
        entries: const [],
      );
      await pumpSavedQueues(
        t,
        store: FakeSavedQueueStore([playlist]),
        start: '/playlists/queues/p',
      );
      expect(find.text(l10nOf(t).savedQueueNotFoundMessage), findsOneWidget);
    });

    testWidgets('a failed read shows the load error', (t) async {
      final store = FakeSavedQueueStore([_q()])..failReads = true;
      await _pump(t, _q(), store: store);
      expect(find.text(l10nOf(t).libraryLoadFailed), findsOneWidget);
    });

    testWidgets('Try again reads it again', (t) async {
      final store = FakeSavedQueueStore([_q()])..failReads = true;
      await _pump(t, _q(), store: store);
      store.failReads = false;
      await t.pump(const Duration(seconds: 1));
      expect(find.text(l10nOf(t).libraryLoadFailed), findsOneWidget);

      await t.tap(find.text(l10nOf(t).libraryRetry));
      await t.pumpAndSettle();
      expect(find.text(l10nOf(t).libraryLoadFailed), findsNothing);
      expect(find.byType(SavedQueueHero), findsOneWidget);
    });
  });

  group('themes', () {
    for (final dark in [false, true]) {
      for (final animations in [true, false]) {
        testWidgets('dark: $dark, animations: $animations: builds', (t) async {
          await _pump(
            t,
            _q(),
            animations: animations,
            brightness: dark ? Brightness.dark : Brightness.light,
          );
          expect(t.takeException(), isNull);
          expect(find.byType(SavedQueueHero), findsOneWidget);
        });
      }
    }
  });
}
