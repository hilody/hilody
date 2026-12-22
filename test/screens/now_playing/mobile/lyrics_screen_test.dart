import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_scroll.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/track_translation_notifier.dart';
import 'package:hilody/src/lyrics/state/translation/translation_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_settings_link.dart';
import 'package:hilody/src/lyrics/ui/lyrics_source_button.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_body.dart';
import 'package:hilody/src/lyrics/ui/translation/translate_button.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/playback_time_label.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_route.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';

import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/app_color_tint.dart';
import '../support/lyrics_block.dart';
import '../support/play_strip_checks.dart';

import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show plainLyrics, syncedLyrics;
import '../../../lyrics/ui/translation/translation_ui_host.dart';
import '../../../playback/support/ui_host.dart';
import '../../../support/icon_button_finders.dart';

class _IdleTranslation extends TrackTranslation {
  _IdleTranslation(super.trackId);

  @override
  TranslationView build() => TranslationView.idle;
}

final _routes = <RouteBase>[
  GoRoute(
    path: lyricsSettingsLocation,
    builder: (context, state) => const Text('lyrics settings page'),
  ),
];

Future<void> _pumpFor(WidgetTester tester, [int steps = 8]) async {
  await tester.pump();
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The lyrics of the playing song, set by the test.
class _SongLyrics extends Notifier<TrackLyrics> {
  @override
  TrackLyrics build() => LyricsShown(syncedLyrics(40));

  void set(TrackLyrics lyrics) => state = lyrics;
}

final _songLyrics = NotifierProvider<_SongLyrics, TrackLyrics>(_SongLyrics.new);

/// Now Playing at 390 x 844 with the lyrics screen open on top. It opens from
/// a song with lyrics; [lyrics] show once it is open, because the line of most
/// states without lyrics does something else than opening it.
Future<UiHost> _openScreen(
  WidgetTester tester, {
  TrackLyrics lyrics = const LyricsNone(),
  int Function()? line,
  bool followQueue = false,
  bool translate = false,
  Size size = const Size(390, 844),
  List<Override> extra = const [],
}) async {
  final overrides = <Override>[
    if (!followQueue)
      playingLyricsProvider.overrideWith(
        (ref) => PlayingLyrics(
          entryId: 1,
          trackId: const TrackId(1),
          lyrics: ref.watch(_songLyrics),
        ),
      ),
    playingLyricsLineProvider.overrideWith((ref) => line?.call() ?? 5),
    trackLyricsProvider.overrideWith((ref, id) => ref.watch(_songLyrics)),
    // The modal of the translate button reads the translation of the song;
    // its engine is the app root's, not this host's.
    if (translate)
      ...translationOverrides()
    else
      trackTranslationProvider.overrideWith2((id) => _IdleTranslation(id)),
    ...extra,
  ];
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Text('home'),
    overrides: overrides,
    rootRoutes: _routes,
    size: size,
  );
  await openNowPlaying(tester);
  await tapLyrics(tester);
  await _pumpFor(tester);
  host.container.read(_songLyrics.notifier).set(lyrics);
  await _pumpFor(tester);
  await settleIo(tester);
  return host;
}

/// Loads a 240 s duration for the playing entry, so the seek bar seeks.
Future<void> _loadDuration(WidgetTester tester, UiHost host) async {
  await host.run(
    tester,
    () async => host.h.engine.emit(
      EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
    ),
  );
  await settleIo(tester);
}

/// The elapsed time label in the lyrics screen's footer.
String _elapsed(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.descendant(
          of: find.byType(LyricsScreen),
          matching: find.byWidgetPredicate(
            (w) => w is PlaybackTimeLabel && !w.total,
          ),
        ),
        matching: find.byType(Text),
      ),
    )
    .data!;

Iterable<String> _seeks(UiHost host) =>
    host.h.engine.commands.where((c) => c.startsWith('seek:'));

/// Lets go in the real zone, so a seek reaches the engine before checking.
/// Real time runs once more after the frames: a spring the release started
/// in the real zone finishes there, before the test ends.
Future<void> _release(WidgetTester tester, UiHost host, TestGesture g) async {
  await tester.runAsync(() async {
    await g.up();
    await host.h.settle();
  });
  await _pumpFor(tester);
  await settleIo(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _pumpFor(tester);
}

void main() {
  group('pull-down page', _pullTests);

  testWidgets('header, lyrics and footer are there', (tester) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    expect(find.byType(LyricsScreen), findsOneWidget);
    expect(byIconButton('Minimise'), findsOneWidget);
    final screen = tester.getRect(find.byType(LyricsScreen));
    // ⌄ and ♥ keep the edge of the Now Playing header (16 + their padding).
    expect(
      tester.getRect(byIconButton('Minimise')).left,
      closeTo(screen.left + 16, 0.01),
    );
    expect(
      tester.getRect(find.byType(FavoriteButton)).right,
      closeTo(screen.right - 16, 0.01),
    );
    expect(find.text('T0'), findsWidgets);
    expect(find.byType(FavoriteButton), findsOneWidget);
    expect(find.byType(LyricsBody), findsOneWidget);
    expect(find.byType(NowPlayingSeekSlot), findsOneWidget);
    expect(find.byType(PreviousButton), findsOneWidget);
    expect(find.byType(NextButton), findsOneWidget);
    expect(tester.getSize(find.byType(PlayPauseButton)).width, 56);
    // The lyrics line of the playing song is in the body.
    expect(find.text('Line 5'), findsOneWidget);
  });

  testWidgets('the footer: band, time row, gap 8, then Shuffle · Previous · '
      'Play · Next · Repeat in one row', (tester) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    final seek = tester.getRect(find.byType(NowPlayingSeekSlot));
    final time = tester.getRect(find.byType(KTimeRow));
    final parts = [
      find.byType(ShuffleButton),
      find.byType(PreviousButton),
      find.byType(PlayPauseButton),
      find.byType(NextButton),
      find.byType(RepeatButton),
    ];
    expect(time.top, seek.bottom);
    expect(tester.getRect(parts[2]).top, closeTo(time.bottom + 8, 0.01));
    expect({for (final t in parts) tester.getCenter(t).dy}.length, 1);
    final xs = [for (final t in parts) tester.getCenter(t).dx];
    expect(xs, [...xs]..sort());
    double glyph(Finder f) => tester
        .getSize(find.descendant(of: f, matching: find.byType(Icon)).first)
        .width;
    expect(
      [glyph(parts[0]), glyph(parts[1]), glyph(parts[3]), glyph(parts[4])],
      [20, 24, 24, 20],
    );
    final column = tester.getRect(find.byType(NowPlayingSeekControls));
    expect(
      (tester.getRect(parts[1]).left + tester.getRect(parts[3]).right) / 2,
      closeTo(column.center.dx, 0.01),
    );
    expect(tester.getRect(parts[2]).left - tester.getRect(parts[1]).right, 12);
    // Shuffle and Repeat never overlap the buttons next to them.
    expect(
      tester.getRect(parts[0]).right,
      lessThanOrEqualTo(tester.getRect(parts[1]).left),
    );
    expect(
      tester.getRect(parts[4]).left,
      greaterThanOrEqualTo(tester.getRect(parts[3]).right),
    );
  });

  testWidgets('Repeat on the lyrics screen opens its menu above the footer '
      'row', (tester) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    final button = find.byType(RepeatButton);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionRow), findsNWidgets(5));
    expect(
      tester.getRect(find.byType(SelectionRow).last).bottom,
      lessThanOrEqualTo(tester.getTopLeft(button).dy),
    );
    expect(
      tester.getRect(find.byType(SelectionRow).first).right,
      lessThanOrEqualTo(390 - 16),
    );
  });

  testWidgets('Dịch is inert without lyrics and live with them', (
    tester,
  ) async {
    await _openScreen(tester);
    final none = tester.widget<KIconButton>(
      byIconButton('Translate lyrics · No lyrics to translate'),
    );
    expect(none.onPressed, isNull);
  });

  testWidgets('Dịch opens "Translate lyrics" over the screen', (tester) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    final button = tester.widget<KIconButton>(
      byIconButton('Translate lyrics · Off'),
    );
    expect(button.onPressed, isNotNull);
    await tester.tap(find.byType(TranslateButton));
    await tester.pumpAndSettle();
    expect(find.byType(TranslateBody), findsOneWidget);
    expect(find.byType(LyricsScreen), findsOneWidget);
  });

  testWidgets('the source button opens the modal over the screen', (
    tester,
  ) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    await tester.tap(find.byType(LyricsSourceButton));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsOneWidget);
    expect(find.byType(LyricsScreen), findsOneWidget);
  });

  testWidgets('the modal settings button leaves the lyrics screen and Now '
      'Playing for Settings', (tester) async {
    final host = await _openScreen(
      tester,
      lyrics: LyricsShown(syncedLyrics(40)),
    );
    await tester.tap(find.byType(LyricsSourceButton));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Lyrics settings',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsNothing);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('lyrics settings page'), findsOneWidget);
    expect(
      host.router!.routerDelegate.currentConfiguration.last.matchedLocation,
      lyricsSettingsLocation,
    );
    expect(tester.takeException(), isNull);
    // The translate button's database stream ends with the screen: let its
    // zero-length timer fire.
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('the trailing buttons touch: no gap between them', (
    tester,
  ) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    Rect rect(Finder f) => tester.getRect(f);
    final source = rect(find.byType(LyricsSourceButton));
    final translate = rect(find.byType(TranslateButton));
    final favourite = rect(find.byType(FavoriteButton));
    expect(translate.left, closeTo(source.right, 0.01));
    expect(favourite.left, closeTo(translate.right, 0.01));
  });

  testWidgets('Back order: modal, then the lyrics screen, then Now Playing', (
    tester,
  ) async {
    await _openScreen(tester, lyrics: LyricsShown(syncedLyrics(40)));
    await tester.tap(find.byType(LyricsSourceButton));
    await tester.pumpAndSettle();
    await _back(tester);
    expect(find.byType(LyricsForTrackBody), findsNothing);
    expect(find.byType(LyricsScreen), findsOneWidget);
    await _back(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  testWidgets('the minimise button closes it and leaves Now Playing', (
    tester,
  ) async {
    await _openScreen(tester);
    await tester.tap(byIconButton('Minimise'));
    await _pumpFor(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  testWidgets('Back closes it and leaves Now Playing open', (tester) async {
    await _openScreen(tester);
    await _back(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await _back(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a pull down on the header closes it', (tester) async {
    await _openScreen(tester);
    await tester.drag(find.text('T0').first, const Offset(0, 260));
    await _pumpFor(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  for (final style in SeekBarStyle.values) {
    testWidgets('the footer is 72 dp in the ${style.name} style', (
      tester,
    ) async {
      final host = await _openScreen(
        tester,
        lyrics: LyricsShown(syncedLyrics(40)),
      );
      await host.container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(style));
      await _pumpFor(tester);
      final slot = find.descendant(
        of: find.byType(LyricsScreen),
        matching: find.byType(NowPlayingSeekSlot),
      );
      expect(tester.getSize(slot).height, 72);
      final bar = switch (style) {
        SeekBarStyle.squiggle => find.byType(KSquiggleSeekBar),
        SeekBarStyle.strands => find.byType(KStrandsSeekBar),
        SeekBarStyle.flat => find.byType(KFlatStyledSeekBar),
        _ => find.byType(KWaveformSeekBar),
      };
      expect(
        find.descendant(of: find.byType(LyricsScreen), matching: bar),
        findsOneWidget,
      );
    });
  }

  testWidgets('the footer bar follows the custom seek bar colour', (
    tester,
  ) async {
    final host = await _openScreen(
      tester,
      lyrics: LyricsShown(syncedLyrics(40)),
    );
    const paint = SeekPaint(
      mode: SeekPaintMode.gradient,
      a: SeekBoxCustom(0xFFE53935),
      b: SeekBoxCustom(0xFF3949AB),
    );
    await host.container.read(seekPaintProvider.notifier).set(paint);
    await _pumpFor(tester);
    final bar = tester.widget<KWaveformSeekBar>(
      find.descendant(
        of: find.byType(LyricsScreen),
        matching: find.byType(KWaveformSeekBar),
      ),
    );
    final scheme = Theme.of(tester.element(find.byType(LyricsScreen)))
        .colorScheme;
    expect(bar.look.colors, seekColoursOf(paint, scheme));
  });

  testWidgets('the footer keeps its 72 band and its place between songs', (
    tester,
  ) async {
    var known = true;
    final host = await _openScreen(
      tester,
      lyrics: LyricsShown(syncedLyrics(40)),
      extra: [
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            known
                ? TrackInfo(
                    id: id,
                    title: 'Song',
                    status: TrackAvailability.present,
                    relPath: 'song.flac',
                    artist: 'Art',
                    album: 'A' * 200,
                  )
                : null,
          ),
        ),
      ],
    );
    Finder inScreen(Finder f) =>
        find.descendant(of: find.byType(LyricsScreen), matching: f);
    final slot = inScreen(find.byType(NowPlayingSeekSlot));
    expect(tester.getSize(slot).height, 72);
    final seek = tester.getTopLeft(slot);
    final play = tester.getTopLeft(inScreen(find.byType(PlayPauseButton)));
    // A song whose info is not known yet (no title, no artist).
    known = false;
    host.container.invalidate(trackInfoProvider);
    await tester.pump();
    await settleIo(tester);
    expect(find.byType(LyricsScreen), findsOneWidget);
    expect(tester.getTopLeft(slot), seek);
    expect(tester.getTopLeft(inScreen(find.byType(PlayPauseButton))), play);
  });

  testWidgets('a short pull on the footer springs back', (tester) async {
    await _openScreen(tester);
    await tester.drag(
      find.byType(NowPlayingSeekSlot).last,
      const Offset(0, 40),
    );
    await _pumpFor(tester);
    expect(find.byType(LyricsScreen), findsOneWidget);
  });

  group('seek bar in the footer', () {
    double shift(WidgetTester tester) =>
        tester.getTopLeft(find.byType(Scaffold).last).dy;

    testWidgets('drag right then up 60: no seek, the screen stays put', (
      tester,
    ) async {
      final host = await _openScreen(tester);
      await _loadDuration(tester, host);
      final bar = tester.getRect(find.byType(KWaveformSeekBar).last);
      final g = await tester.startGesture(Offset(bar.left + 40, bar.center.dy));
      await g.moveBy(const Offset(80, 0));
      await tester.pump();
      await g.moveBy(const Offset(0, -30));
      await g.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(find.text('Release to cancel'), findsOneWidget);
      expect(shift(tester), 0);
      await _release(tester, host, g);
      expect(_seeks(host), isEmpty);
      expect(find.text('Release to cancel'), findsNothing);
      expect(find.byType(LyricsScreen), findsOneWidget);
      expect(shift(tester), 0);

      // The same drag without going up seeks once.
      final again = await tester.startGesture(
        Offset(bar.left + 40, bar.center.dy),
      );
      await again.moveBy(const Offset(80, 0));
      await tester.pump();
      await _release(tester, host, again);
      expect(_seeks(host), hasLength(1));
    });

    testWidgets('a drag shows the finger time as elapsed in the footer', (
      tester,
    ) async {
      final host = await _openScreen(tester);
      await _loadDuration(tester, host);
      String shown() => _elapsed(tester);
      expect(shown(), '0:00');
      final bar = tester.getRect(
        find.descendant(
          of: find.byType(KWaveformSeekBar).last,
          matching: find.byType(KSeekGestureArea),
        ),
      );
      final g = await tester.startGesture(Offset(bar.left + 40, bar.center.dy));
      await g.moveTo(
        Offset(bar.left + 6 + (bar.width - 12) * 65.5 / 240, bar.center.dy),
      );
      await tester.pump();
      expect(shown(), '1:05');
      await g.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(shown(), '0:00');
      await _release(tester, host, g);
      expect(_seeks(host), isEmpty);
      expect(shown(), '0:00');
    });

    testWidgets('a hold then a pull down pulls the screen, no seek', (
      tester,
    ) async {
      final host = await _openScreen(tester);
      await _loadDuration(tester, host);
      final bar = tester.getRect(find.byType(KWaveformSeekBar).last);
      final g = await tester.startGesture(bar.center);
      await tester.pump(const Duration(milliseconds: 200));
      // The middle of a 240 s bar, as the elapsed time (and in the bubble).
      expect(_elapsed(tester), '2:00');
      await g.moveBy(const Offset(0, 20));
      await g.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(shift(tester), greaterThan(20));
      expect(find.text('2:00'), findsNothing);
      expect(_elapsed(tester), '0:00');
      expect(find.text('Release to cancel'), findsNothing);
      await _release(tester, host, g);
      expect(_seeks(host), isEmpty);
      expect(find.byType(LyricsScreen), findsOneWidget);
      expect(shift(tester), closeTo(0, 0.01));
    });

    testWidgets('a hold then straight up: no seek, no cancel text', (
      tester,
    ) async {
      final host = await _openScreen(tester);
      await _loadDuration(tester, host);
      final bar = tester.getRect(find.byType(KWaveformSeekBar).last);
      final g = await tester.startGesture(bar.center);
      await tester.pump(const Duration(milliseconds: 200));
      // As the elapsed time (and in the bubble).
      expect(_elapsed(tester), '2:00');
      await g.moveBy(const Offset(0, -30));
      await g.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(find.text('2:00'), findsNothing);
      expect(_elapsed(tester), '0:00');
      expect(find.text('Release to cancel'), findsNothing);
      await _release(tester, host, g);
      expect(_seeks(host), isEmpty);
      expect(find.byType(LyricsScreen), findsOneWidget);
      expect(shift(tester), 0);
    });
  });

  testWidgets('scrolling the lyrics never closes it', (tester) async {
    await _openScreen(tester, lyrics: LyricsShown(plainLyrics(80)));
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -400));
    await tester.drag(list, const Offset(0, 150));
    await _pumpFor(tester);
    expect(find.byType(LyricsScreen), findsOneWidget);
  });

  testWidgets('a pull down past the top of the lyrics closes it', (
    tester,
  ) async {
    await _openScreen(tester, lyrics: LyricsShown(plainLyrics(80)));
    final list = find.byType(ListView);
    // At the top already: this drag is all overscroll.
    await tester.drag(list, const Offset(0, 300));
    await _pumpFor(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  testWidgets(
    'source configuration leaves both player pages for source settings',
    (tester) async {
      final host = await _openScreen(
        tester,
        lyrics: const LyricsLookupFailed(
          reason: LookupFailReason.needsConfig,
          asked: 1,
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(LyricsBody),
          matching: find.text('Open settings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LyricsScreen), findsNothing);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.text('lyrics settings page'), findsOneWidget);
      expect(
        host.router!.routerDelegate.currentConfiguration.uri.toString(),
        lyricsSourcesSettingsLocation,
      );
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets('the off state shows a button that opens the modal', (
    tester,
  ) async {
    await _openScreen(tester, lyrics: const LyricsOff(null));
    expect(find.text('Lyrics are off for this song'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsOneWidget);
  });

  testWidgets('with no track left the screen and the page leave, once', (
    tester,
  ) async {
    final host = await _openScreen(tester);
    final ids = {for (final i in host.h.c.queueState.items) i.entryId};
    await host.run(tester, () async => host.h.c.remove(ids));
    await settleIo(tester);
    await _pumpFor(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging back up gives the pull back before the text scrolls', (
    tester,
  ) async {
    await _openScreen(tester, lyrics: LyricsShown(plainLyrics(80)));
    double shift() => tester.getTopLeft(find.byType(Scaffold).last).dy;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump();
    final pulled = shift();
    expect(pulled, greaterThan(20));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(shift(), lessThan(pulled - 20));
    await gesture.up();
    await _pumpFor(tester);
    expect(shift(), closeTo(0, 0.01));
    expect(find.byType(LyricsScreen), findsOneWidget);
  });

  testWidgets('a tablet width uses the larger lyrics line', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      overrides: [
        playingLyricsProvider.overrideWithValue(
          PlayingLyrics(
            entryId: 1,
            trackId: const TrackId(1),
            lyrics: LyricsShown(plainLyrics(5)),
          ),
        ),
      ],
      rootRoutes: _routes,
      size: const Size(700, 1000),
    );
    await openNowPlaying(tester);
    await tapLyrics(tester);
    await _pumpFor(tester);
    final style = tester.widget<Text>(find.text('Plain 0')).style!;
    expect(style.fontSize, closeTo(34 * 0.7, 1e-9));
  });

  testWidgets(
    'the footer: Previous and Next onSurface, Shuffle onSurfaceVariant',
    (tester) async {
      await _openScreen(tester);
      final footer = find.byType(NowPlayingControls);
      Finder inFooter(String tooltip) =>
          find.descendant(of: footer, matching: byIconButton(tooltip));
      final scheme = Theme.of(tester.element(footer)).colorScheme;
      expect(glyphColorOf(tester, inFooter('Previous')), scheme.onSurface);
      expect(glyphColorOf(tester, inFooter('Next')), scheme.onSurface);
      expect(
        glyphColorOf(tester, inFooter('Shuffle')),
        scheme.onSurfaceVariant,
      );
    },
  );

  testWidgets('the strip above the play disc plays; the band still seeks', (
    tester,
  ) async {
    final host = await _openScreen(tester);
    await _loadDuration(tester, host);
    await checkPlayStrip(tester, host, within: find.byType(LyricsScreen));
  });
}

// Localize just the page. The player harness uses English Material delegates.
class _VietnameseLyricsRoute extends LyricsScreenRoute {
  @override
  Widget buildContent(BuildContext context) => Localizations.override(
    context: context,
    locale: const Locale('vi'),
    delegates: GlobalMaterialLocalizations.delegates,
    child: super.buildContent(context),
  );
}

final _screen = find.byType(LyricsScreen);
final _lyricsList = find.descendant(
  of: _screen,
  matching: find.byType(Scrollable),
);

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(_lyricsList).position;

double _shift(WidgetTester tester) => tester.getTopLeft(_screen).dy;

Future<TestGesture> _pullList(WidgetTester tester, double distance) async {
  final gesture = await tester.startGesture(tester.getCenter(_lyricsList));
  await gesture.moveBy(Offset(0, distance));
  await tester.pump();
  return gesture;
}

void _expectAnchor(WidgetTester tester, int index) {
  final area = tester.getRect(find.byType(SyncedLyricsView));
  final line = tester.getRect(
    find.byWidgetPredicate((w) => w is LyricsLine && w.index == index),
  );
  expect(
    line.top + lyricsAnchor * line.height,
    closeTo(area.top + lyricsAnchor * area.height, 1),
  );
}

void _pullTests() {
  const short = KPanelFeel.commitDistance / 2;
  const phone = Size(390, 844);

  testWidgets(
    'one drag scrolls 200 then pulls the page past the threshold',
    (tester) async {
      await _openScreen(tester, lyrics: LyricsShown(plainLyrics(80)));
      final position = _position(tester);
      position.jumpTo(200);
      await tester.pump();
      expect(position.pixels, 200);
      const pull = KPanelFeel.commitDistance + 1;
      final gesture = await _pullList(tester, 200 + pull);
      expect(position.pixels, 0);
      expect(_shift(tester), closeTo(pull, .01));
      await gesture.up();
      await _pumpFor(tester);
      expect(_screen, findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('at 800 wide the empty body still pulls a full page', (
    tester,
  ) async {
    const tablet = Size(800, 1000);
    await _openScreen(tester, size: tablet);
    expect(tester.getSize(_screen), tablet);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(LyricsBody)),
    );
    await gesture.moveBy(const Offset(0, short));
    await tester.pump();
    expect(_shift(tester), closeTo(short, .01));
    await gesture.moveBy(const Offset(0, KPanelFeel.commitDistance));
    await gesture.up();
    await _pumpFor(tester);
    expect(_screen, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  for (final kind in [AppColorKind.wallpaper, AppColorKind.custom]) {
    testWidgets('the tint takes the app colours on ${kind.name}', (
      tester,
    ) async {
      await _openScreen(tester, extra: appColorWithoutCover(kind));
      expectAppColorTint(
        tester,
        find.descendant(
          of: _screen,
          matching: find.byType(CoverTintBackground),
        ),
      );
    });
  }

  testWidgets('Now Playing paints behind the tint halfway down', (
    tester,
  ) async {
    await _openScreen(tester);
    final boundary = find
        .descendant(
          of: find.byType(MobileNowPlaying, skipOffstage: false),
          matching: find.byType(RepaintBoundary, skipOffstage: false),
          skipOffstage: false,
        )
        .first;
    bool painted() =>
        tester.renderObject(boundary).debugLayer?.attached == true;
    expect(painted(), isFalse);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('T0').first),
    );
    await gesture.moveBy(Offset(0, phone.height / 2));
    await tester.pump();
    final tint = find.descendant(
      of: _screen,
      matching: find.byType(CoverTintBackground),
    );
    expect(tester.getTopLeft(tint).dy, closeTo(phone.height / 2, .01));
    expect(painted(), isTrue);
    await gesture.cancel();
    await _pumpFor(tester);
    expect(painted(), isFalse);
  });

  testWidgets('the named lyrics route dismisses to Now Playing', (
    tester,
  ) async {
    await pumpPlayerPanel(
      tester,
      overrides: [playingLyricsProvider.overrideWithValue(PlayingLyrics.none)],
    );
    await openNowPlaying(tester);
    final context = tester.element(find.byType(MobileNowPlaying));
    unawaited(
      Navigator.of(context, rootNavigator: true).push(_VietnameseLyricsRoute()),
    );
    await _pumpFor(tester);
    final dismiss = find.semantics.byAction(SemanticsAction.dismiss);
    final data = dismiss.evaluate().single.getSemanticsData();
    expect(data.flagsCollection.namesRoute, isTrue);
    expect(data.flagsCollection.scopesRoute, isTrue);
    expect(data.label, 'Lời bài hát');
    tester.semantics.performAction(dismiss, SemanticsAction.dismiss);
    await _pumpFor(tester);
    expect(_screen, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  for (final translate in [false, true]) {
    testWidgets(
      translate
          ? 'an arriving translation makes the pending reveal instant'
          : 'line changes wait for release then glide to the latest line',
      (tester) async {
        var line = 0;
        final host = await _openScreen(
          tester,
          lyrics: LyricsShown(syncedLyrics(40)),
          line: () => line,
          translate: translate,
        );
        if (translate) {
          await turnTranslationOn(host.container);
          await _pumpFor(tester);
        }
        final position = _position(tester);
        // Align the leading padding with the top without simulating a
        // user scroll, which would pause line following before the pull.
        position.correctBy(-position.pixels);
        final gesture = await _pullList(tester, short);
        expect(_shift(tester), closeTo(short, .01));
        for (final next in [2, 4]) {
          line = next;
          host.container.invalidate(playingLyricsLineProvider);
          await _pumpFor(tester);
          expect(_shift(tester), closeTo(short, .01));
          expect(position.pixels, 0);
          if (translate && next == 2) {
            host.container
                .read(viewBox.notifier)
                .set(readyView({'Line 0': 'Dòng 0', 'Line 4': 'Dòng 4'}));
            await _pumpFor(tester);
            expect(find.text('Dòng 0'), findsWidgets);
            expect(_shift(tester), closeTo(short, .01));
            expect(position.pixels, 0);
          }
        }
        await gesture.up();
        await tester.pump();
        if (translate) {
          _expectAnchor(tester, line);
        } else {
          await tester.pump(KMotion.lyricStep ~/ 2);
          expect(position.pixels, greaterThan(0));
          expect(position.isScrollingNotifier.value, isTrue);
        }
        await _pumpFor(tester);
        expect(_shift(tester), 0);
        _expectAnchor(tester, line);
      },
    );
  }

  testWidgets('auto-return waits for release on the synced list', (
    tester,
  ) async {
    final host = await _openScreen(
      tester,
      lyrics: LyricsShown(syncedLyrics(40)),
    );
    await host.container
        .read(lyricsAutoReturnProvider.notifier)
        .set(LyricsAutoReturn.s3);
    await tester.pump();
    final position = _position(tester);
    final gesture = await _pullList(tester, position.pixels + short);
    expect(find.byTooltip('Back to current line'), findsOneWidget);
    expect(_shift(tester), closeTo(short, .01));
    await tester.pump(const Duration(seconds: 3));
    await _pumpFor(tester);
    expect(find.byTooltip('Back to current line'), findsNothing);
    expect(_shift(tester), closeTo(short, .01));
    expect(position.pixels, 0);
    await gesture.up();
    await _pumpFor(tester);
    _expectAnchor(tester, 5);
  });

  testWidgets(
    'iOS bouncing past a full pull and returning short never pauses lyrics',
    (tester) async {
      await _openScreen(
        tester,
        lyrics: LyricsShown(syncedLyrics(40)),
        line: () => 0,
      );
      final position = _position(tester);
      position.correctBy(-position.pixels);
      final gesture = await _pullList(tester, phone.height + short);
      expect(_shift(tester), closeTo(phone.height, .01));
      expect(position.pixels, lessThan(0));
      await gesture.moveBy(Offset(0, short - phone.height));
      await tester.pump();
      expect(_shift(tester), closeTo(short, .01));
      expect(find.byTooltip('Back to current line'), findsNothing);
      await gesture.up();
      await _pumpFor(tester);
      expect(_shift(tester), 0);
      expect(position.pixels, closeTo(0, .01));
      expect(find.byTooltip('Back to current line'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  for (final newSong in [true, false]) {
    testWidgets(
      '${newSong ? "a song change" : "arriving synced lyrics"} cancels the list pull',
      (tester) async {
        final host = await _openScreen(
          tester,
          lyrics: LyricsShown(plainLyrics(80)),
          followQueue: true,
        );
        final gesture = await _pullList(tester, short);
        expect(_shift(tester), closeTo(short, .01));
        if (newSong) {
          await host.run(tester, host.h.c.next);
        } else {
          host.container
              .read(_songLyrics.notifier)
              .set(LyricsShown(syncedLyrics(40)));
        }
        await _pumpFor(tester);
        expect(find.text(newSong ? 'T1' : 'Line 5'), findsWidgets);
        expect(_shift(tester), 0);
        await gesture.moveBy(const Offset(0, KPanelFeel.commitDistance + 1));
        await tester.pump();
        expect(_shift(tester), 0);
        await gesture.up();
        await _pumpFor(tester);
        expect(_shift(tester), 0);
      },
    );
  }

  for (final modal in [false, true]) {
    testWidgets(
      'last song removed ${modal ? "under the lyrics source modal" : "during a pull"}',
      (tester) async {
        final host = await _openScreen(
          tester,
          lyrics: LyricsShown(plainLyrics(80)),
          followQueue: true,
        );
        TestGesture? gesture;
        if (modal) {
          await tester.tap(find.byType(LyricsSourceButton));
          await tester.pumpAndSettle();
          expect(find.byType(LyricsForTrackBody), findsOneWidget);
        } else {
          gesture = await _pullList(tester, short);
          expect(_shift(tester), closeTo(short, .01));
        }
        final ids = {for (final i in host.h.c.queueState.items) i.entryId};
        await host.run(tester, () async => host.h.c.remove(ids));
        await settleIo(tester);
        await _pumpFor(tester);
        await gesture?.up();
        await tester.pump();
        expect(find.byType(LyricsForTrackBody), findsNothing);
        expect(_screen, findsNothing);
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(find.text('home'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
