import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/info/song_details_query.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_hidden_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart' show ChatGapContent;
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/lyrics/state/translation/track_translation_notifier.dart';
import 'package:hilody/src/lyrics/state/translation/translation_providers.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/support/fake_plugin_runner.dart';
import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../lyrics/ui/translation/translation_ui_host.dart';
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/test_cloud_connections.dart';

const _first =
    'Ỗ ẵ Đường về nhà em xa lắm, đi qua những cánh đồng lúa chín vàng ươm';
const _lines = [
  _first,
  '夜明けまで数えた街の灯りがひとつずつ消えていくのを君と見ていた',
  'ที่นี่ฉันจะรอเธอจนกว่าฟ้าจะสว่างและดอกไม้จะบานอีกครั้ง',
];

Future<(UiHost, ProviderContainer)> _open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  double textScale = 1,
  double bottom = 0,
  List<Override> extra = const [],
  TrackLyrics? state,
  ExtensionRegistry? registry,

  /// Replaces the line being sung, which is else the fourth for good.
  Override? ownLine,

  /// Replaces the song playing.
  Override? ownPlaying,
}) async {
  final lyrics =
      state ?? LyricsShown(syncedLyrics(9, text: (i) => _lines[i % 3]));
  tester.view.padding = const FakeViewPadding(top: 24);
  tester.view.viewPadding = FakeViewPadding(top: 24, bottom: bottom);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    shellBody: const SizedBox(),
    registry: registry,
    overrides: [
      if (ownPlaying == null)
        playingLyricsProvider.overrideWith(
          (ref) => PlayingLyrics(
            entryId: 1,
            trackId: const TrackId(1),
            lyrics: lyrics,
          ),
        ),
      ?ownPlaying,
      trackLyricsProvider.overrideWith((ref, id) => lyrics),
      if (ownLine == null) playingLyricsLineProvider.overrideWithValue(3),
      ?ownLine,
      ...extra,
    ],
  );
  await host.container
      .read(lyricsNowPlayingPlaceProvider.notifier)
      .set(LyricsNowPlayingPlace.card);
  await openNowPlaying(tester);
  await _rest(tester);
  return (host, host.container);
}

/// [line] has the romanized [reading], whatever the song.
Override _romanized(String line, String reading) =>
    lyricsReadingProvider.overrideWith(
      (ref, key) => AsyncData(
        LyricsReading(
          source: const InlineReadingSource(),
          language: 'ja',
          byText: {line: LineReading(text: reading)},
        ),
      ),
    );

Future<void> _rest(WidgetTester tester) async {
  await settleIo(tester);
  await tester.pump(const Duration(seconds: 1));
}

KBottomDeck _deck(WidgetTester tester) =>
    tester.widget<KBottomDeck>(find.byType(KBottomDeck));

/// The front card's row on screen.
Rect _row(WidgetTester tester) {
  final deck = tester.getRect(find.byType(KBottomDeck));
  return Rect.fromLTWH(
    deck.left,
    deck.top + KBottomDeck.headHeight,
    deck.width,
    _deck(tester).row!,
  );
}

/// Swipes the deck one page towards the first.
Future<void> _back(WidgetTester tester) async {
  await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
  await _rest(tester);
}

Finder _inDeck(String text) =>
    find.descendant(of: find.byType(KBottomDeck), matching: find.text(text));

/// Ends a test with the queries of the card let go.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await _rest(tester);
}

class _Song extends Notifier<int> {
  @override
  int build() => 1;

  void set(int song) => state = song;
}

final _songProvider = NotifierProvider<_Song, int>(_Song.new);

/// The real translation, counting how often it is asked for.
class _Counted extends TrackTranslation {
  _Counted(super.trackId, this.asked);

  final void Function() asked;

  @override
  TranslationView build() {
    asked();
    return super.build();
  }
}

class _Line extends Notifier<int> {
  @override
  int build() => 3;

  void set(int line) => state = line;
}

void main() {
  setUpAll(() async {
    // The test font is as wide as it is tall: load the real face.
    final loader = FontLoader('Nunito');
    for (final face in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final file = File('assets/fonts/Nunito-$face.ttf');
      if (!file.existsSync()) continue;
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  });

  for (final size in [const Size(360, 800), const Size(393, 873)]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('long lines at ${size.width.toInt()} x '
          '${size.height.toInt()}, text ×$scale: nothing overflows and the '
          'lyrics stay inside the row', (tester) async {
        final (_, container) = await _open(
          tester,
          size: size,
          textScale: scale,
          extra: translationOverrides(),
        );
        container
            .read(viewBox.notifier)
            .set(readyView({for (final line in _lines) line: line}));
        await tester.runAsync(() => turnTranslationOn(container));
        await _rest(tester);
        expect(tester.takeException(), isNull);
        final row = _row(tester);
        expect(tester.getRect(find.byType(KBottomDeck)).bottom, size.height);
        expect(
          tester.getRect(find.byType(NowPlayingSoundBar)).bottom,
          lessThanOrEqualTo(row.top - KBottomDeck.headHeight + 0.001),
        );
        if (find.byType(DeckLyrics).evaluate().isNotEmpty) {
          // The next line that does not fit runs on under the fade.
          final fade = find.descendant(
            of: find.byType(DeckLyrics),
            matching: find.byType(KGroundFade),
          );
          final whole = fade.evaluate().isEmpty
              ? row.bottom
              : tester.getTopLeft(fade).dy;
          for (final text
              in find
                  .descendant(
                    of: find.byType(DeckLyrics),
                    matching: find.byType(Text),
                  )
                  .evaluate()) {
            final box = text.renderObject! as RenderBox;
            final top = box.localToGlobal(Offset.zero).dy;
            final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
            // A text that rolls is cut to its window, not to its own end.
            final rolls = find.ancestor(
              of: find.byElementPredicate((e) => e == text),
              matching: find.byType(KRollRows),
            );
            if (rolls.evaluate().isNotEmpty) {
              expect(
                tester.getRect(rolls).bottom,
                lessThanOrEqualTo(row.bottom + 0.001),
              );
            } else if (top < whole) {
              expect(bottom, lessThanOrEqualTo(row.bottom + 0.001));
            }
          }
        }
        await _finish(tester);
      });
    }
  }

  testWidgets('the tall lyrics page: two lines, translation, the next line', (
    tester,
  ) async {
    final (_, container) = await _open(tester, extra: translationOverrides());
    container
        .read(viewBox.notifier)
        .set(readyView({_lines[0]: 'Home is far away'}));
    await tester.runAsync(() => turnTranslationOn(container));
    await _rest(tester);
    expect(translationAsks, 1);
    expect(_inDeck('Home is far away'), findsOneWidget);
    // Two rows of the words, the gap and one of the translation.
    expect(tester.getSize(find.byType(KRollRows)).height, 2 * 30 + 2 + 21);
    expect(_inDeck(_lines[1]), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('the next page lists what really plays next, follows the song '
      'and the queue, and ends with the queue', (tester) async {
    final (host, _) = await _open(tester);
    final semantics = tester.ensureSemantics();
    await _back(tester);
    expect(_row(tester).height, 164);
    expect(
      find.bySemanticsLabel(RegExp(r'^Next up · 5 left, T1')),
      findsOneWidget,
    );
    for (final title in ['T1', 'T2', 'T3', 'T4']) {
      expect(_inDeck(title), findsOneWidget, reason: title);
    }
    expect(_inDeck('T5'), findsNothing);

    final third = host.h.c.queueState.items[2].entryId;
    await host.run(tester, () => host.h.c.remove({third}));
    await _rest(tester);
    expect(_inDeck('T2'), findsNothing);
    expect(_inDeck('T5'), findsOneWidget);

    await host.run(tester, host.h.c.next);
    await _rest(tester);
    expect(
      find.bySemanticsLabel(RegExp(r'^Next up · 3 left, T3')),
      findsOneWidget,
    );
    await host.run(tester, host.h.c.next);
    await host.run(tester, host.h.c.next);
    await _rest(tester);
    // One song left: no empty rows under it.
    expect(_inDeck('T5'), findsOneWidget);
    // One cover for each song that is left.
    expect(
      find.descendant(
        of: find.byType(KBottomDeck),
        matching: find.byType(TrackCover),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await _finish(tester);
  });

  testWidgets('the info page shows what the app knows, and a song change '
      'keeps the page', (tester) async {
    final (host, _) = await _open(tester);
    await _back(tester);
    await _back(tester);
    expect(_deck(tester).page, 'info');
    // No album, no year, never played: the date it was added alone.
    expect(_inDeck('Added'), findsOneWidget);
    expect(_inDeck('Album'), findsNothing);
    expect(_inDeck('Last played'), findsNothing);
    expect(_inDeck('Plays'), findsNothing);
    await host.run(tester, host.h.c.next);
    await _rest(tester);
    expect(_deck(tester).page, 'info');
    expect(_inDeck('Added'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('a Subsonic song: the card asks the server for nothing, song '
      'info still does', (tester) async {
    final asked = <TrackId>[];
    final (host, container) = await _open(
      tester,
      extra: [cloudSongRefreshProvider.overrideWithValue(asked.add)],
      registry: ExtensionRegistry()..install(const [OnlineExtension()]),
    );
    await host.run(
      tester,
      () => host.h.db
          .update(host.h.db.sources)
          .write(const SourcesCompanion(kind: Value(SourceKind.subsonic))),
    );
    await _rest(tester);
    await _back(tester);
    await _back(tester);
    expect(_inDeck('Added'), findsOneWidget);
    expect(asked, isEmpty);

    final page = container.listen(
      songDetailsProvider(host.h.tracks.first),
      (_, _) {},
    );
    await _rest(tester);
    expect(asked, [host.h.tracks.first]);
    page.close();
    await _finish(tester);
  });

  for (final (size, bottom) in [
    (const Size(360, 800), 24.0),
    (const Size(393, 873), 0.0),
  ]) {
    testWidgets('hiding the lyrics at ${size.width.toInt()} x '
        '${size.height.toInt()} takes the page and moves nothing', (
      tester,
    ) async {
      final (_, container) = await _open(tester, size: size, bottom: bottom);
      final cover = find.byType(NowPlayingCoverBox);
      final before = (tester.getRect(cover), _row(tester));
      container
          .read(lyricsHiddenProvider.notifier)
          .hide(container.read(playingLyricsProvider), untilNextEntry: true);
      await _rest(tester);
      expect(find.byType(DeckLyrics), findsNothing);
      expect(_deck(tester).page, 'next');
      expect((tester.getRect(cover), _row(tester)), before);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  }

  for (final scale in [1.0, 1.3]) {
    testWidgets('a state at text ×$scale: the action stands under the '
        'sentence, inside the row', (tester) async {
      await _open(
        tester,
        textScale: scale,
        state: const LyricsNotFound(asked: 1, off: 0),
      );
      final sentence = tester.getRect(_inDeck('Searched, no lyrics found'));
      final action = tester.getRect(_inDeck('Search more'));
      expect(action.top, greaterThan(sentence.bottom));
      expect(action.bottom, lessThanOrEqualTo(_row(tester).bottom));
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  }

  for (final (size, bottom, scale) in [
    (const Size(393, 873), 24.0, 1.5),
    (const Size(360, 900), 0.0, 2.0),
  ]) {
    for (final (language, action) in [('vi', 'Cài'), ('en', 'Install')]) {
      testWidgets('a state at ${size.width.toInt()} x ${size.height.toInt()}, '
          'text ×$scale, $language: the action stays whole in the row', (
        tester,
      ) async {
        tester.platformDispatcher.localesTestValue = [Locale(language)];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        await _open(
          tester,
          size: size,
          bottom: bottom,
          textScale: scale,
          state: const LyricsNoSource(),
        );
        expect(tester.takeException(), isNull);
        final word = find.descendant(
          of: find.byType(DeckLyrics),
          matching: find.text(action),
        );
        expect(
          tester.getRect(word).bottom,
          lessThanOrEqualTo(_row(tester).bottom),
        );
        await _finish(tester);
      });
    }
  }

  testWidgets('at 360 x 800 a short sung line leaves room for the next one, '
      'and the list shows three further songs', (tester) async {
    final (_, container) = await _open(
      tester,
      size: const Size(360, 800),
      bottom: 24,
      extra: [...translationOverrides(), _romanized('Line 3', 'lain san')],
      state: LyricsShown(syncedLyrics(9, text: (i) => 'Line $i')),
    );
    container.read(viewBox.notifier).set(readyView({'Line 3': 'Dòng ba'}));
    await tester.runAsync(() => turnTranslationOn(container));
    await _rest(tester);
    expect(_row(tester).height, 141);
    expect(_inDeck('Dòng ba'), findsOneWidget);
    expect(_inDeck('Line 4'), findsOneWidget);
    await _back(tester);
    for (final title in ['T1', 'T2', 'T3', 'T4']) {
      expect(_inDeck(title), findsOneWidget, reason: title);
    }
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('a break on a hidden lyrics page draws no frames', (
    tester,
  ) async {
    await _open(
      tester,
      state: LyricsShown(syncedLyrics(9, text: (i) => i == 3 ? '' : 'L$i')),
    );
    expect(find.byType(ChatGapContent), findsOneWidget);
    await _back(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await _finish(tester);
  });

  testWidgets('a hidden lyrics page does not follow the song until it is '
      'back', (tester) async {
    final line = NotifierProvider<_Line, int>(_Line.new);
    final (_, container) = await _open(
      tester,
      ownLine: playingLyricsLineProvider.overrideWith((ref) => ref.watch(line)),
    );
    // The first text of the page is the line being sung.
    String sung() => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(DeckLyrics),
            matching: find.byType(Text),
          ),
        )
        .first
        .data!;
    expect(sung(), _lines[0]);
    await _back(tester);
    container.read(line.notifier).set(4);
    await _rest(tester);
    expect(sung(), _lines[0]);
    await tester.drag(find.byType(KBottomDeck), const Offset(-120, 0));
    await _rest(tester);
    expect(sung(), _lines[1]);
    await _finish(tester);
  });

  testWidgets('the dates of the info page have no time, stand day first, '
      'and a recent listen is named', (tester) async {
    final (host, _) = await _open(tester, size: const Size(412, 1100));
    final now = DateTime.now();
    Future<void> listened(DateTime at) => host.run(
      tester,
      () => host.h.db
          .into(host.h.db.playStats)
          .insertOnConflictUpdate(
            PlayStatsCompanion.insert(
              trackId: Value(host.h.tracks.first.value),
              playCount: 1,
              lastPlayedAt: Value(at.millisecondsSinceEpoch),
            ),
          ),
    );
    await host.run(
      tester,
      () => host.h.db
          .update(host.h.db.tracks)
          .write(
            TracksCompanion(
              album: const Value(null),
              addedAt: Value(DateTime(2021, 3, 5, 12).millisecondsSinceEpoch),
            ),
          ),
    );
    await listened(now);
    await _back(tester);
    await _back(tester);
    expect(_inDeck('Today'), findsOneWidget);
    await listened(DateTime(now.year, now.month, now.day - 1, 12));
    await _rest(tester);
    expect(_inDeck('Yesterday'), findsOneWidget);
    await listened(DateTime(2020, 4, 6, 12));
    await _rest(tester);
    expect(_inDeck('06/04/2020'), findsOneWidget);
    expect(_inDeck('05/03/2021'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('a hidden lyrics page draws no lyrics and asks for no '
      'translation, and is back with the one it had', (tester) async {
    var asks = 0;
    final (host, container) = await _open(
      tester,
      ownPlaying: playingLyricsProvider.overrideWith((ref) {
        final id = ref.watch(_songProvider);
        return PlayingLyrics(
          entryId: id,
          trackId: TrackId(id),
          lyrics: ref.watch(trackLyricsProvider(TrackId(id))),
        );
      }),
      extra: [
        resolvedLyricsStyleProvider.overrideWithValue(
          const ResolvedLyricsStyle(LyricsStyle.chat),
        ),
        trackTranslationProvider.overrideWith2(
          (id) => _Counted(id, () => asks++),
        ),
        pluginRunnerProvider.overrideWithValue(FakePluginRunner()),
        effectiveTranslationServiceProvider.overrideWithValue(
          const AsyncData('saved'),
        ),
      ],
    );
    // Saved already: shown with no plugin to ask.
    final lyrics = container.read(trackLyricsProvider(const TrackId(1)));
    await host.run(
      tester,
      () => TranslationCacheStore(host.h.db).replace(
        TranslationCacheRow(
          key: (
            contentHash: lyricsContentHash(
              (lyrics as LyricsShown).lyrics.lines,
            ),
            installId: 'saved',
            targetLang: container.read(
              effectiveTranslationTargetProvider(const TrackId(1)),
            ),
          ),
          sourceLang: null,
          lines: const {'$_first': 'Home is far away'},
          settingsJson: '{}',
          complete: true,
          createdAt: 0,
        ),
      ),
    );
    await tester.runAsync(() => turnTranslationOn(container));
    await _rest(tester);
    final translated = find.descendant(
      of: find.byType(KBottomDeck),
      matching: find.textContaining('Home is far away', findRichText: true),
    );
    expect(translated, findsWidgets);
    expect(asks, 1);

    await _back(tester);
    expect(_deck(tester).page, 'next');
    expect(find.byType(SyncedLyricsView), findsNothing);
    // Half a swipe back, one frame: nothing was read again for it.
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(KBottomDeck)),
    );
    await drag.moveBy(const Offset(-40, 0));
    await drag.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(translated, findsWidgets);
    await drag.up();
    await _rest(tester);
    expect(_deck(tester).page, 'lyrics');
    expect(asks, 1);

    await _back(tester);
    container.read(_songProvider.notifier).set(2);
    await _rest(tester);
    expect(find.byType(SyncedLyricsView), findsNothing);
    expect(asks, 1);
    await tester.drag(find.byType(KBottomDeck), const Offset(-120, 0));
    await _rest(tester);
    expect(asks, 2);
    await _finish(tester);
  });

  testWidgets('the details are read only while the info page shows or is '
      'swiped to', (tester) async {
    var open = 0;
    await _open(
      tester,
      extra: [
        songCardDetailsProvider.overrideWith((ref, id) {
          open++;
          ref.onDispose(() => open--);
          return watchSongDetails(
            ref.watch(appDatabaseProvider),
            id,
            traitsOf: testTraitsOf,
          );
        }),
      ],
    );
    bool read() => open > 0;
    await _back(tester);
    expect(_deck(tester).page, 'next');
    expect(read(), isFalse);

    // Half a swipe: the page is on screen and already has its rows.
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(KBottomDeck)),
    );
    await drag.moveBy(const Offset(40, 0));
    await drag.moveBy(const Offset(100, 0));
    await _rest(tester);
    expect(read(), isTrue);
    expect(_inDeck('Added'), findsOneWidget);
    await drag.up();
    await _rest(tester);
    expect(_deck(tester).page, 'info');
    expect(_inDeck('Added'), findsOneWidget);

    await tester.drag(find.byType(KBottomDeck), const Offset(-120, 0));
    await _rest(tester);
    expect(read(), isFalse);
    await _finish(tester);
  });

  testWidgets('a further song of the tall list shows its length', (
    tester,
  ) async {
    final (host, _) = await _open(tester);
    await host.run(
      tester,
      () => host.h.db
          .update(host.h.db.tracks)
          .write(const TracksCompanion(durationMs: Value(185000))),
    );
    await _back(tester);
    expect(_inDeck('3:05'), findsNWidgets(4));
    await _finish(tester);
  });

  testWidgets('the info page of a library song: one tile for each fact it '
      'has', (tester) async {
    final (host, _) = await _open(tester);
    // One write a run: a watching query must finish before the next write.
    await host.run(
      tester,
      () => host.h.db
          .update(host.h.db.tracks)
          .write(const TracksCompanion(year: Value(2017), genre: Value('Pop'))),
    );
    await host.run(
      tester,
      () => host.h.db
          .into(host.h.db.playStats)
          .insertOnConflictUpdate(
            PlayStatsCompanion.insert(
              trackId: Value(host.h.tracks.first.value),
              playCount: 42,
              lastPlayedAt: Value(DateTime.now().millisecondsSinceEpoch),
            ),
          ),
    );
    await _back(tester);
    await _back(tester);
    for (final text in ['Plays', '42', 'Year', '2017']) {
      expect(_inDeck(text), findsOneWidget, reason: text);
    }
    await _finish(tester);
  });

  testWidgets('the info page of a plugin song: its source and when it was '
      'published', (tester) async {
    final (host, _) = await _open(
      tester,
      extra: [
        remoteSourcesProvider.overrideWithValue(
          RemoteSources(const {
            'audius': RemoteSourceEntry(
              name: 'Audius',
              live: true,
              account: null,
              locked: false,
            ),
          }),
        ),
      ],
    );
    await host.run(
      tester,
      () => host.h.db
          .update(host.h.db.sources)
          .write(
            const SourcesCompanion(
              kind: Value(SourceKind.plugin),
              root: Value('audius'),
            ),
          ),
    );
    await host.run(
      tester,
      () => host.h.db
          .update(host.h.db.tracks)
          .write(
            const TracksCompanion(
              status: Value(TrackStatus.remote),
              year: Value(2019),
            ),
          ),
    );
    await _back(tester);
    await _back(tester);
    for (final text in ['Source', 'Audius', 'Release date', '2019']) {
      expect(_inDeck(text), findsOneWidget, reason: text);
    }
    expect(_inDeck('Album'), findsNothing);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('a song change keeps the lyrics page', (tester) async {
    final (host, _) = await _open(tester);
    await host.run(tester, host.h.c.next);
    await _rest(tester);
    expect(_deck(tester).page, 'lyrics');
    expect(find.byType(DeckLyrics), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('turning the phone and back', (tester) async {
    await _open(tester);
    tester.view.physicalSize = const Size(915, 412);
    await _rest(tester);
    expect(_deck(tester).row, 46);
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(412, 915);
    await _rest(tester);
    expect(_row(tester).height, 164);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
