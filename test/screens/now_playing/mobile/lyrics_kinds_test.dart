import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/state/lyrics_hidden_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show plainLyrics, syncedLyrics;
import '../../../lyrics/ui/online/online_ui_overrides.dart';
import '../../../lyrics/ui/translation/translation_ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../support/lyrics_block.dart';

class _SongLyrics extends Notifier<TrackLyrics> {
  @override
  TrackLyrics build() => LyricsShown(syncedLyrics(40));

  void set(TrackLyrics lyrics) => state = lyrics;
}

final _songLyrics = NotifierProvider<_SongLyrics, TrackLyrics>(_SongLyrics.new);

/// Now Playing with the lyrics where [place] says.
Future<ProviderContainer> _open(
  WidgetTester tester,
  LyricsNowPlayingPlace place, {
  Size size = const Size(412, 915),
  double textScale = 1,
  TrackLyrics? lyrics,
  List<Override> extra = const [],
}) async {
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    shellBody: const SizedBox(),
    overrides: [
      playingLyricsProvider.overrideWith(
        (ref) => PlayingLyrics(
          entryId: 1,
          trackId: const TrackId(1),
          lyrics: ref.watch(_songLyrics),
        ),
      ),
      trackLyricsProvider.overrideWith((ref, id) => ref.watch(_songLyrics)),
      ...extra,
    ],
  );
  final container = host.container;
  await container.read(lyricsNowPlayingPlaceProvider.notifier).set(place);
  if (lyrics != null) container.read(_songLyrics.notifier).set(lyrics);
  await openNowPlaying(tester);
  await tester.pump(const Duration(seconds: 1));
  return container;
}

/// Every row of the state table that has words: the sentence and the action.
final _states = <(String, TrackLyrics, String, String?)>[
  (
    'no times',
    LyricsShown(plainLyrics(3)),
    'Lyrics don’t follow the song',
    'Show all',
  ),
  ('searching', const LyricsSearching(1), 'Searching for lyrics…', null),
  (
    'not found',
    const LyricsNotFound(asked: 1, off: 0),
    'Searched, no lyrics found',
    'Search more',
  ),
  (
    'every source off',
    const LyricsNotFound(asked: 0, off: 1),
    'Lyrics sources are off',
    'Search more',
  ),
  (
    'automatic search off',
    const LyricsNone(reason: LyricsNoneReason.autoOff),
    'No lyrics on this device',
    'Search online',
  ),
  (
    'none',
    const LyricsNone(reason: LyricsNoneReason.notSearchable),
    'No lyrics',
    null,
  ),
  (
    'network',
    const LyricsLookupFailed(reason: LookupFailReason.network, asked: 1),
    'Network error while searching',
    'Try again',
  ),
  (
    'no answer',
    const LyricsLookupFailed(reason: LookupFailReason.noAnswer, asked: 1),
    'Lyrics sources didn’t answer',
    'Try again',
  ),
  (
    'needs setup',
    const LyricsLookupFailed(reason: LookupFailReason.needsConfig, asked: 1),
    'Lyrics sources need setup',
    'Open settings',
  ),
  (
    'paused',
    LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5)),
    'Lyrics sources are busy · retry at 21:05',
    null,
  ),
  (
    'no source',
    const LyricsNoSource(),
    'No online lyrics source yet',
    'Install',
  ),
  (
    'instrumental',
    LyricsInstrumental(onlineLyrics().online!),
    'Instrumental song',
    'Not instrumental?',
  ),
  ('off', const LyricsOff(null), 'Lyrics are off for this song', 'Turn on'),
];

Finder get _line => find.byType(NowPlayingLyricLine);

void main() {
  // The lyrics on the cover have their own file.
  for (final place in LyricsNowPlayingPlace.values.where(
    (p) => p != LyricsNowPlayingPlace.cover,
  )) {
    for (final scale in [1.0, if (place != LyricsNowPlayingPlace.card) 2.0]) {
      testWidgets('${place.name}, text ×$scale: every state shows its words, '
          'action and Hide', (tester) async {
        final container = await _open(tester, place, textScale: scale);
        final card = place == LyricsNowPlayingPlace.card;
        expect(lyricsDeck(), card ? findsOneWidget : findsNothing);
        expect(_line, card ? findsNothing : findsOneWidget);
        for (final (name, lyrics, text, action) in _states) {
          container.read(_songLyrics.notifier).set(lyrics);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          if (card) {
            expect(find.text(text), findsOneWidget, reason: name);
            if (action != null) {
              // The tall card stands the action under the sentence; lyrics
              // without times show their lines instead, named by the sentence.
              expect(
                find.text(action),
                lyrics is LyricsShown ? findsNothing : findsOneWidget,
                reason: name,
              );
            }
            expect(find.text('Hide'), findsNothing, reason: name);
          } else {
            expect(find.text(text), findsOneWidget, reason: name);
            if (action != null) {
              expect(find.text(action), findsOneWidget, reason: name);
            }
            expect(find.text('Hide'), findsOneWidget, reason: name);
            // Both stay inside the block.
            final block = tester.getRect(_line);
            for (final word in [text, ?action, 'Hide']) {
              final rect = tester.getRect(find.text(word));
              expect(rect.top, greaterThanOrEqualTo(block.top), reason: name);
              expect(
                rect.bottom,
                lessThanOrEqualTo(block.bottom),
                reason: name,
              );
            }
          }
          expect(tester.takeException(), isNull, reason: name);
        }
      });
    }
  }

  testWidgets('under the title: between the artist and the seek bar, start '
      'aligned beside a bar, 56 high and 8 under the title', (tester) async {
    await _open(tester, LyricsNowPlayingPlace.title);
    final title = tester.getRect(find.byType(NowPlayingTitleRow));
    final block = tester.getRect(_line);
    expect(block.top, title.bottom + 8);
    expect(block.height, 56);
    expect(
      tester.getRect(find.byType(NowPlayingSeekSlot)).top,
      block.bottom + 8,
    );
    // The words start 12 after the bar.
    final line = tester.getRect(
      find.descendant(of: _line, matching: find.byType(Padding)).first,
    );
    expect(
      tester
          .getRect(
            find.descendant(of: _line, matching: find.byType(Text)).first,
          )
          .left,
      line.left + 15,
    );
    // A tall mark of the first row reaches into the gap above.
    final clip = tester.widget<ClipRect>(
      find.descendant(of: _line, matching: find.byType(ClipRect)).first,
    );
    expect(clip.clipper!.getClip(const Size(100, 56)).top, -8);
    final border =
        (tester
                        .widget<DecoratedBox>(
                          find
                              .descendant(
                                of: _line,
                                matching: find.byType(DecoratedBox),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration)
                .border!
            as BorderDirectional;
    expect(border.start.width, 3);
    expect(
      border.start.color,
      Theme.of(tester.element(_line)).colorScheme.primary,
    );
  });

  for (final replace in [false, true]) {
    testWidgets('under the title: one line per part, fading, replace '
        '$replace', (tester) async {
      final long = ('And every time the radio is playing ' * 4).trim();
      final container = await _open(
        tester,
        LyricsNowPlayingPlace.title,
        lyrics: LyricsShown(syncedLyrics(10, text: (_) => long)),
        extra: [
          playingLyricsLineProvider.overrideWithValue(3),
          ...translationOverrides(),
        ],
      );
      final translated = ('Mỗi khi chiếc đài cũ vang lên ' * 4).trim();
      container.read(viewBox.notifier).set(readyView({long: translated}));
      await tester.runAsync(
        () => turnTranslationOn(container, replace: replace),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      for (final part in [long, translated]) {
        final text = tester.widget<Text>(find.text(part));
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.fade);
        expect(text.textAlign, TextAlign.start);
      }
      // The strong line is the translation when it replaces the original.
      expect(tester.getSize(find.text(long)).height, replace ? 16 : 24);
      expect(tester.getSize(find.text(translated)).height, replace ? 24 : 16);
      expect(tester.getSize(_line).height, 56);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, font) in [
    (TranslationSize.small, 11.0),
    (TranslationSize.medium, 13.0),
    (TranslationSize.large, 13.0),
  ]) {
    testWidgets('under the title: translation size ${size.name} is $font on '
        'its row of 16', (tester) async {
      final container = await _open(
        tester,
        LyricsNowPlayingPlace.title,
        extra: [
          playingLyricsLineProvider.overrideWithValue(3),
          ...translationOverrides(),
        ],
      );
      await container.read(translationSizeProvider.notifier).set(size);
      container.read(viewBox.notifier).set(readyView({'Line 3': 'Dòng 3'}));
      await tester.runAsync(() => turnTranslationOn(container));
      await tester.pump(const Duration(seconds: 1));
      final style = tester.widget<Text>(find.text('Dòng 3')).style!;
      expect(style.fontSize, font);
      expect(style.fontSize! * style.height!, closeTo(16, 1e-6));
    });
  }

  testWidgets('under the title: the awaited translation bar is start aligned', (
    tester,
  ) async {
    final container = await _open(
      tester,
      LyricsNowPlayingPlace.title,
      extra: [
        playingLyricsLineProvider.overrideWithValue(3),
        ...translationOverrides(),
      ],
    );
    container.read(viewBox.notifier).set(pendingView);
    await tester.runAsync(() => turnTranslationOn(container));
    await tester.pump(const Duration(seconds: 1));
    final bar = tester.widget<TranslationPlaceholder>(
      find.byType(TranslationPlaceholder),
    );
    expect(bar.centered, isFalse);
    expect(
      tester.getTopLeft(find.byType(TranslationPlaceholder)).dx,
      tester.getTopLeft(find.text('Line 3')).dx,
    );
  });

  testWidgets('under the title: a right to left translation reads so', (
    tester,
  ) async {
    final container = await _open(
      tester,
      LyricsNowPlayingPlace.title,
      extra: [
        playingLyricsLineProvider.overrideWithValue(3),
        ...translationOverrides(target: 'ar'),
      ],
    );
    container.read(viewBox.notifier).set(readyView({'Line 3': 'T3'}));
    await tester.runAsync(() => turnTranslationOn(container));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester
          .widget<Text>(find.descendant(of: _line, matching: find.text('T3')))
          .textDirection,
      TextDirection.rtl,
    );
  });

  testWidgets('under the title: no bar beside nothing, and Hide stands on the '
      'ground of the page', (tester) async {
    Color bar() =>
        ((tester
                            .widget<DecoratedBox>(
                              find
                                  .descendant(
                                    of: _line,
                                    matching: find.byType(DecoratedBox),
                                  )
                                  .first,
                            )
                            .decoration
                        as BoxDecoration)
                    .border!
                as BorderDirectional)
            .start
            .color;
    final container = await _open(
      tester,
      LyricsNowPlayingPlace.title,
      lyrics: const LyricsLoading(),
      extra: [playingLyricsLineProvider.overrideWithValue(-1)],
    );
    expect(bar(), Colors.transparent);
    container.read(_songLyrics.notifier).set(LyricsShown(syncedLyrics(10)));
    await tester.pump();
    expect(bar(), Colors.transparent);
    container.read(_songLyrics.notifier).set(const LyricsOff(null));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final scheme = Theme.of(tester.element(_line)).colorScheme;
    expect(bar(), scheme.primary);
    final hide = tester.widget<DecoratedBox>(
      find
          .ancestor(of: find.text('Hide'), matching: find.byType(DecoratedBox))
          .first,
    );
    expect(
      (hide.decoration as BoxDecoration).color,
      scheme.surfaceContainerHigh,
    );
  });

  for (final (place, other) in [
    (LyricsNowPlayingPlace.under, 96.0),
    (LyricsNowPlayingPlace.title, 64.0),
  ]) {
    testWidgets('${place.name}: Hide takes the block and its gap away', (
      tester,
    ) async {
      final container = await _open(
        tester,
        place,
        lyrics: const LyricsOff(null),
      );
      final seek = tester.getTopLeft(find.byType(NowPlayingSeekSlot)).dy;
      await tester.tap(find.text('Hide'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(container.read(lyricsHiddenProvider), isNotNull);
      expect(_line, findsNothing);
      // The blocks below move up; under the cover the title moves too.
      expect(
        seek - tester.getTopLeft(find.byType(NowPlayingSeekSlot)).dy,
        other,
      );
    });
  }

  testWidgets('card: hidden lyrics take the page from the deck', (
    tester,
  ) async {
    final container = await _open(
      tester,
      LyricsNowPlayingPlace.card,
      lyrics: const LyricsOff(null),
    );
    expect(lyricsDeck(), findsOneWidget);
    container
        .read(lyricsHiddenProvider.notifier)
        .hide(container.read(playingLyricsProvider), untilNextEntry: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(lyricsDeck(), findsNothing);
    expect(tester.widget<KBottomDeck>(find.byType(KBottomDeck)).page, 'next');
    expect(find.byType(NowPlayingDeck), findsOneWidget);
  });

  // Lookups and translation starts, song by song.
  for (final (name, place, arrange)
      in <
        (
          String,
          LyricsNowPlayingPlace,
          Future<void> Function(WidgetTester, ProviderContainer),
        )
      >[
        for (final place in [
          LyricsNowPlayingPlace.under,
          LyricsNowPlayingPlace.title,
        ])
          (
            '${place.name}, the queue open',
            place,
            (tester, container) async {
              container.read(nowPlayingPanelProvider.notifier).openQueue();
              await tester.pump();
              await settlePanel(tester);
              expect(_line, findsNothing);
            },
          ),
        (
          'card, on another page',
          LyricsNowPlayingPlace.card,
          (tester, container) async => showNextPage(tester),
        ),
        (
          'card, the queue open',
          LyricsNowPlayingPlace.card,
          (tester, container) async {
            container.read(nowPlayingPanelProvider.notifier).openQueue();
            await tester.pump();
            await settlePanel(tester);
          },
        ),
      ]) {
    testWidgets('$name: the next song is still looked up and no translation '
        'is asked for', (tester) async {
      final looked = <TrackId>{};
      final host = await pumpPlayerPanel(
        tester,
        size: const Size(412, 915),
        shellBody: const SizedBox(),
        overrides: [
          trackLyricsProvider.overrideWith((ref, id) {
            looked.add(id);
            return LyricsShown(syncedLyrics(10));
          }),
          playingLyricsLineProvider.overrideWithValue(3),
          ...translationOverrides(),
        ],
      );
      final container = host.container;
      await container.read(lyricsNowPlayingPlaceProvider.notifier).set(place);
      await openNowPlaying(tester);
      await arrange(tester, container);
      await tester.runAsync(() => turnTranslationOn(container));
      await tester.pump(const Duration(seconds: 1));
      final before = looked.length;
      await host.run(tester, host.h.c.next);
      await tester.pump(const Duration(seconds: 1));
      expect(looked.length, before + 1);
      expect(translationAsks, 0);
    });
  }

  testWidgets('a visible line asks for one translation', (tester) async {
    final container = await _open(
      tester,
      LyricsNowPlayingPlace.under,
      extra: [
        playingLyricsLineProvider.overrideWithValue(3),
        ...translationOverrides(),
      ],
    );
    await tester.runAsync(() => turnTranslationOn(container));
    await tester.pump(const Duration(seconds: 1));
    expect(translationAsks, 1);
  });

  testWidgets('hidden lyrics ask for no translation', (tester) async {
    final container = await _open(
      tester,
      LyricsNowPlayingPlace.under,
      extra: [
        playingLyricsLineProvider.overrideWithValue(3),
        ...translationOverrides(),
      ],
    );
    container
        .read(lyricsHiddenProvider.notifier)
        .hide(container.read(playingLyricsProvider), untilNextEntry: true);
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => turnTranslationOn(container));
    await tester.pump(const Duration(seconds: 1));
    expect(translationAsks, 0);
  });

  // 360 x 560: the cover would be 71 beside the block under the title.
  testWidgets('a window too low for the title block shows the card', (
    tester,
  ) async {
    await _open(
      tester,
      LyricsNowPlayingPlace.title,
      size: const Size(360, 560),
    );
    expect(_line, findsNothing);
    expect(lyricsDeck(), findsOneWidget);
  });
}
