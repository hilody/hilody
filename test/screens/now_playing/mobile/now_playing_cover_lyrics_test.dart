import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/plain_lyrics_view.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show plainLyrics, syncedLyrics;
import '../../../lyrics/ui/translation/translation_ui_host.dart';
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../support/lyrics_block.dart';

class _SongLyrics extends Notifier<TrackLyrics> {
  @override
  TrackLyrics build() => LyricsShown(syncedLyrics(40));

  void set(TrackLyrics lyrics) => state = lyrics;
}

final _songLyrics = NotifierProvider<_SongLyrics, TrackLyrics>(_SongLyrics.new);

class _Line extends Notifier<int> {
  @override
  int build() => 3;

  void set(int line) => state = line;
}

final _line = NotifierProvider<_Line, int>(_Line.new);

final _sides = find.byType(NowPlayingCoverSides);
final _synced = find.byType(SyncedLyricsView);
final _plain = find.byType(PlainLyricsView);

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Now Playing with the lyrics on the cover, its lyrics side up when [turned].
Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  double textScale = 1,
  TrackLyrics? lyrics,
  bool turned = true,
  bool reduceMotion = false,
  List<Override> extra = const [],
}) async {
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    reduceMotion: reduceMotion,
    shellBody: const SizedBox(),
    overrides: [
      playingLyricsProvider.overrideWith(
        (ref) => PlayingLyrics(
          entryId: ref.watch(nowPlayingProvider).value?.entryId,
          trackId: const TrackId(1),
          lyrics: ref.watch(_songLyrics),
        ),
      ),
      trackLyricsProvider.overrideWith((ref, id) => ref.watch(_songLyrics)),
      playingLyricsLineProvider.overrideWith((ref) => ref.watch(_line)),
      ...extra,
    ],
  );
  final container = host.container;
  await container
      .read(lyricsNowPlayingPlaceProvider.notifier)
      .set(LyricsNowPlayingPlace.cover);
  if (lyrics != null) container.read(_songLyrics.notifier).set(lyrics);
  await openNowPlaying(tester);
  await _frames(tester);
  if (turned) {
    await tester.tap(_sides);
    await _frames(tester);
  }
  return host;
}

bool _turned(UiHost host) => host.container.read(lyricsCoverSideProvider);

/// A point of the cover beside the lines, in the side padding.
Offset _beside(WidgetTester tester) =>
    tester.getRect(_sides).centerLeft + const Offset(4, 0);

double _panel(WidgetTester tester) => panelState(tester).value;

void main() {
  testWidgets('a tap turns the cover, no block and no lyrics page', (
    tester,
  ) async {
    final host = await _open(tester, turned: false);
    expect(lyricsBlock(), findsNothing);
    expect(tester.widget<KBottomDeck>(find.byType(KBottomDeck)).page, 'next');
    expect(tester.getSize(_sides), const Size.square(348));
    expect(_synced, findsNothing);
    await tester.tap(_sides);
    await _frames(tester);
    expect(_turned(host), isTrue);
    expect(_synced, findsOneWidget);
    await tester.tapAt(_beside(tester));
    await _frames(tester);
    expect(_turned(host), isFalse);
    expect(_synced, findsNothing);
  });

  testWidgets('a tap on the cover does nothing in the other kinds', (
    tester,
  ) async {
    final host = await _open(tester, turned: false);
    await host.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(LyricsNowPlayingPlace.under);
    await _frames(tester);
    expect(_sides, findsNothing);
    await tester.tapAt(const Offset(206, 200));
    await _frames(tester);
    expect(_turned(host), isFalse);
  });

  testWidgets('a cover too small for lyrics draws the card', (tester) async {
    await _open(tester, size: const Size(360, 560), turned: false);
    expect(_sides, findsNothing);
    expect(lyricsDeck(), findsOneWidget);
  });

  testWidgets('reduced motion turns at once', (tester) async {
    await _open(tester, turned: false, reduceMotion: true);
    await tester.tap(_sides);
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<AnimatedSwitcher>(
            find
                .descendant(of: _sides, matching: find.byType(AnimatedSwitcher))
                .first,
          )
          .duration,
      Duration.zero,
    );
  });

  testWidgets('a screen reader turns it beside minimise and opens the lyrics '
      'screen', (tester) async {
    final semantics = tester.ensureSemantics();
    final host = await _open(tester, turned: false);
    Map<String?, VoidCallback> actions() => {
      for (final MapEntry(:key, :value)
          in tester
              .widgetList<Semantics>(find.byType(Semantics))
              .firstWhere((s) => s.properties.label == 'Minimise')
              .properties
              .customSemanticsActions!
              .entries)
        key.label: value,
    };
    expect(actions().keys, ['Show lyrics', 'Open lyrics screen']);
    actions()['Show lyrics']!();
    await _frames(tester);
    expect(_turned(host), isTrue);
    expect(actions().keys, ['Hide lyrics', 'Open lyrics screen']);
    actions()['Open lyrics screen']!();
    await _frames(tester);
    expect(find.byType(LyricsScreen), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a screen reader reads the plain note apart from minimise', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, lyrics: LyricsShown(plainLyrics(60)));
    expect(find.bySemanticsLabel('Minimise'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a tap on a line right after a line change seeks to it', (
    tester,
  ) async {
    final host = await _open(tester);
    await host.run(
      tester,
      () async => host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
      ),
    );
    await settleIo(tester);
    host.container.read(_line.notifier).set(4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await host.run(tester, () => tester.tap(find.text('Line 5')));
    await _frames(tester);
    expect(host.h.engine.commands.where((c) => c.startsWith('seek:')), [
      'seek:20000',
    ]);
    expect(_turned(host), isTrue);
  });

  testWidgets('a tap beside the lines while they glide does not turn', (
    tester,
  ) async {
    final host = await _open(tester);
    host.container.read(_line.notifier).set(4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(_beside(tester));
    await _frames(tester);
    expect(_turned(host), isTrue);
    await tester.tapAt(_beside(tester));
    await _frames(tester);
    expect(_turned(host), isFalse);
  });

  for (final (name, lyrics, view) in [
    ('synced', LyricsShown(syncedLyrics(40)), _synced),
    ('plain', LyricsShown(plainLyrics(60)), _plain),
  ]) {
    testWidgets('$name: a tap that stops a fling does not turn', (
      tester,
    ) async {
      final host = await _open(tester, lyrics: lyrics);
      await tester.fling(view, const Offset(0, -200), 3000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(_beside(tester));
      await _frames(tester);
      expect(_turned(host), isTrue);
    });
  }

  testWidgets('the second tap of a double tap does nothing', (tester) async {
    final host = await _open(tester, turned: false);
    await host.run(
      tester,
      () async => host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
      ),
    );
    await settleIo(tester);
    await tester.tap(_sides);
    await tester.pump(const Duration(milliseconds: 90));
    // A tap that reached a line would seek, which writes the queue.
    await host.run(
      tester,
      () => tester.tapAt(_beside(tester) + const Offset(100, 0)),
    );
    await _frames(tester);
    expect(_turned(host), isTrue);
    expect(host.h.engine.commands.where((c) => c.startsWith('seek:')), isEmpty);
    await tester.tapAt(_beside(tester));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.tapAt(_beside(tester));
    await _frames(tester);
    expect(_turned(host), isFalse);
    await tester.pump(kDoubleTapTimeout);
  });

  for (final (name, lyrics, line) in [
    ('synced', LyricsShown(syncedLyrics(40)), 'Line 3'),
    ('plain', LyricsShown(plainLyrics(60)), 'Plain 2'),
  ]) {
    testWidgets('$name: no dictionary notice on the cover', (tester) async {
      await _open(
        tester,
        lyrics: lyrics,
        extra: [
          lyricsDictPromptProvider.overrideWith((ref, key) => ReadingLang.ja),
        ],
      );
      expect(find.byType(KDownloadButton), findsNothing);
      await tester.longPress(find.text(line));
      await _frames(tester);
      expect(find.byType(KDownloadButton), findsOneWidget);
    });
  }

  testWidgets('a tap on a line seeks and keeps the lyrics up', (tester) async {
    final host = await _open(tester);
    await host.run(
      tester,
      () async => host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
      ),
    );
    await settleIo(tester);
    await host.run(tester, () => tester.tap(find.text('Line 4')));
    await _frames(tester);
    expect(host.h.engine.commands.where((c) => c.startsWith('seek:')), [
      'seek:16000',
    ]);
    expect(_turned(host), isTrue);
  });

  testWidgets('a hold opens the lyrics screen', (tester) async {
    await _open(tester);
    await tester.longPress(find.text('Line 3'));
    await _frames(tester);
    expect(find.byType(LyricsScreen), findsOneWidget);
  });

  testWidgets('the view comes back 5 s after a scroll by hand, or at once by '
      'the button', (tester) async {
    await _open(tester);
    final line = find.text('Line 3');
    final home = tester.getTopLeft(line).dy;
    await tester.drag(_synced, const Offset(0, -120));
    await _frames(tester);
    expect(tester.getTopLeft(line).dy, lessThan(home - 60));
    await tester.tap(find.byType(KLocateButton));
    await _frames(tester);
    expect(tester.getTopLeft(line).dy, closeTo(home, 1));
    await tester.drag(_synced, const Offset(0, -120));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(tester.getTopLeft(line).dy, lessThan(home - 60));
    await tester.pump(const Duration(seconds: 3));
    await _frames(tester);
    expect(tester.getTopLeft(line).dy, closeTo(home, 1));
  });

  for (final (name, lyrics, view) in [
    ('synced', LyricsShown(syncedLyrics(40)), _synced),
    ('plain', LyricsShown(plainLyrics(60)), _plain),
  ]) {
    testWidgets('$name: a pull at the top collapses the page', (tester) async {
      await _open(tester, lyrics: lyrics);
      await tester.timedDrag(
        view,
        const Offset(0, 500),
        const Duration(milliseconds: 150),
      );
      await settlePanel(tester);
      await _frames(tester);
      expect(find.byType(NowPlayingCoverSides), findsNothing);
    });

    testWidgets(
      '$name: a pull in the middle and at the end stays on the page',
      (tester) async {
        final host = await _open(tester, lyrics: lyrics);
        for (var i = 0; i < 12; i++) {
          await tester.fling(view, const Offset(0, -250), 4000);
          await _frames(tester);
        }
        await tester.drag(view, const Offset(0, -300));
        await settlePanel(tester);
        expect(_panel(tester), 1);
        expect(host.container.read(nowPlayingPanelProvider).queue, isFalse);
        await tester.drag(view, const Offset(0, 100));
        await settlePanel(tester);
        expect(_panel(tester), 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('$name: a sideways swipe changes the song and keeps the side', (
      tester,
    ) async {
      final host = await _open(tester, lyrics: lyrics);
      final before = host.container.read(nowPlayingProvider).value!.entryId;
      await host.run(tester, () async {
        await tester.drag(_sides, const Offset(-200, 0));
        // The skip is sent once the slide has finished.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      });
      await _frames(tester);
      expect(
        host.container.read(nowPlayingProvider).value!.entryId,
        isNot(before),
      );
      expect(_turned(host), isTrue);
      expect(view, findsOneWidget);
    });
  }

  testWidgets('plain lyrics: a tap on them turns the cover back', (
    tester,
  ) async {
    final host = await _open(tester, lyrics: LyricsShown(plainLyrics(60)));
    await tester.tap(find.text('Plain 2'));
    await _frames(tester);
    expect(_turned(host), isFalse);
    expect(host.h.engine.commands.where((c) => c.startsWith('seek:')), isEmpty);
  });

  final states = <(String, TrackLyrics, String, String?)>[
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
    ('off', const LyricsOff(null), 'Lyrics are off for this song', 'Turn on'),
  ];

  for (final (size, scale) in [
    (const Size(412, 915), 1.0),
    (const Size(360, 800), 2.0),
  ]) {
    testWidgets('$size ×$scale: every state shows its sentence and action, no '
        'Hide', (tester) async {
      final host = await _open(tester, size: size, textScale: scale);
      for (final (name, lyrics, title, action) in states) {
        host.container.read(_songLyrics.notifier).set(lyrics);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final inSides = find.descendant(of: _sides, matching: find.text(title));
        expect(inSides, findsOneWidget, reason: name);
        expect(
          find.descendant(of: _sides, matching: find.byType(KErrorAction)),
          action == null ? findsNothing : findsOneWidget,
          reason: name,
        );
        if (action != null) expect(find.text(action), findsOneWidget);
        expect(find.text('Hide'), findsNothing, reason: name);
        expect(tester.takeException(), isNull, reason: name);
      }
      await tester.tapAt(_beside(tester));
      await _frames(tester);
      expect(_turned(host), isFalse);
    });
  }

  for (final size in [const Size(360, 640), const Size(360, 800)]) {
    testWidgets('$size: a pull down collapses the page in every state', (
      tester,
    ) async {
      for (final (name, lyrics, _, _) in states) {
        await _open(tester, size: size, textScale: 1.3, lyrics: lyrics);
        await tester.timedDrag(
          _sides,
          const Offset(0, 500),
          const Duration(milliseconds: 150),
        );
        await settlePanel(tester);
        await _frames(tester);
        expect(_sides, findsNothing, reason: name);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      }
    });
  }

  testWidgets('a state button runs its action', (tester) async {
    final searched = <TrackId>[];
    final host = await _open(
      tester,
      lyrics: const LyricsLookupFailed(
        reason: LookupFailReason.network,
        asked: 1,
      ),
      extra: [lyricsRetryProvider.overrideWithValue(searched.add)],
    );
    await tester.tap(find.text('Try again'));
    await _frames(tester);
    expect(searched, [const TrackId(1)]);
    expect(_turned(host), isTrue);
  });

  testWidgets('a translation is asked for only while the lyrics side shows', (
    tester,
  ) async {
    final host = await _open(
      tester,
      turned: false,
      extra: translationOverrides(),
    );
    await tester.runAsync(() => turnTranslationOn(host.container));
    await _frames(tester);
    expect(translationAsks, 0);
    host.container.read(nowPlayingPanelProvider.notifier).openQueue();
    await tester.pump();
    await settlePanel(tester);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await _frames(tester);
    expect(translationAsks, 0);
    host.container.read(nowPlayingPanelProvider.notifier).closeQueue();
    await tester.pump();
    await settlePanel(tester);
    await _frames(tester);
    expect(translationAsks, 1);
  });
}
