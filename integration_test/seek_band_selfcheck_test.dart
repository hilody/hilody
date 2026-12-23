import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_header.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_previews.dart';
import 'package:hilody/src/shell/ui/player_bar.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show
        KFlatStyledSeekBar,
        KIconButton,
        KSquiggleSeekBar,
        KTimeRow,
        KWaveformSeekBar,
        KWaveformStatus,
        NowPlayingBleed,
        NowPlayingCoverBox,
        seekBandHeight;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/open_lyrics_screen.dart';

const _p = 'SEEKBAND-CHECK';

/// Self-check of the 72 dp seek band: every built-in style in Now Playing,
/// the lyrics screen, the Settings seek bar page, the tap strip above the
/// Play disc, and the flexible cover of the mobile page at small sizes and
/// 200 % text. Linux also runs the desktop panel at 1400x900 and the mobile
/// shell at 412x915, 360x640 and 360x520; Android runs at the phone's size.
///
/// Screenshots go to `$SHOT_DIR` as `seekband-<platform>-<state>.png` (Android:
/// the app's external files dir, `seekband-shots/`); every line of the log has
/// the prefix `SEEKBAND-CHECK`. Every setting it changes is restored.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_band_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('72 dp seek band in Now Playing, lyrics and settings', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
    }
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final app = await startHilody(tester);
    final container = app.container;
    final player = container.read(playerControllerProvider);

    final style0 = container.read(seekStyleChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    debugPrint('$_p before: $style0 ${tuning0.toJson()}');

    // What did not hold; the test fails with this list at the end, after the
    // settings are back, so one drift does not hide the others.
    final problems = <String>[];
    void check(bool ok, String what) {
      if (!ok) {
        problems.add(what);
        debugPrint('$_p PROBLEM $what');
      }
    }

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String state) async {
      final name = 'seekband-$platform-$state';
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          debugPrint('$_p shot $name ${image.width}x${image.height}');
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (Platform.isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('$_p screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/seekband-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('$_p shot $name ${file.path}');
          return;
        }
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/hilody-it-shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/$name.png').writeAsBytesSync(png);
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        debugPrint('$_p screenshot $name FAILED: $e');
      }
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    String f1(double v) => v.toStringAsFixed(1);

    /// Logs the framework errors since the last call (overflow and others).
    void drainErrors(String label) {
      Object? e;
      while ((e = tester.takeException()) != null) {
        final text = e.toString().split('\n').first;
        check(false, '$label: framework error: $text');
      }
    }

    final textScale0 = container.read(appTextScaleProvider);

    /// Sets the window size and the text scale. 200 % needs the system factor
    /// and the app setting together (the app snaps 200 to 150 and a system-only
    /// change does not relayout): 1.4 x 150 % reaches the 2.0 cap. Waits until
    /// the page's own scaler reports it.
    Future<void> setView(Size? size, double scale) async {
      if (size != null) {
        tester.view.physicalSize = size;
      }
      final big = scale > 1.5;
      tester.platformDispatcher.textScaleFactorTestValue = big ? 1.4 : scale;
      await container
          .read(appTextScaleProvider.notifier)
          .set(big ? 150 : textScale0);
      await settle();
      final nav = find.byType(Navigator).first;
      final want = big ? 27.9 : 0.0;
      await app.pumpUntil(
        () {
          final px = MediaQuery.textScalerOf(tester.element(nav)).scale(14);
          return big ? px >= want : px <= 14 * 1.5 + 0.1;
        },
        what: 'the text scaler to reach ${big ? '200 %' : 'the base scale'}',
        timeout: const Duration(seconds: 10),
      );
      await settle();
      debugPrint(
        '$_p text scale ${big ? 200 : 100} %: 14 sp -> '
        '${MediaQuery.textScalerOf(tester.element(nav)).scale(14)}',
      );
    }

    Duration? duration() =>
        container.read(playbackPositionProvider).value?.duration;
    Duration position() =>
        container.read(playbackPositionProvider).value?.position ??
        Duration.zero;
    bool playing() => container.read(isPlayingProvider);

    /// Sizes of the pieces of one screen (under [scope]) in one line.
    void geo(String label, Finder scope) {
      final sb = StringBuffer('$_p geo $label:');
      Rect? rectOf(String name, Finder what) {
        final found = find.descendant(of: scope, matching: what);
        if (found.evaluate().isEmpty) {
          sb.write(' $name=none');
          return null;
        }
        final r = tester.getRect(found.first);
        sb.write(
          ' $name=${f1(r.width)}x${f1(r.height)}@(${f1(r.left)},${f1(r.top)})',
        );
        return r;
      }

      final view = tester.view.physicalSize / tester.view.devicePixelRatio;
      sb.write(' view=${f1(view.width)}x${f1(view.height)}');
      sb.write(
        ' text14=${MediaQuery.textScalerOf(tester.element(find.byType(Navigator).first)).scale(14)}',
      );
      final slot = rectOf('band', find.byType(NowPlayingSeekSlot));
      rectOf('waveBar', find.byType(KWaveformSeekBar));
      rectOf('squiggleBar', find.byType(KSquiggleSeekBar));
      rectOf('flatBar', find.byType(KFlatStyledSeekBar));
      final cover = rectOf('cover', find.byType(NowPlayingCoverBox));
      final controls = rectOf('controls', find.byType(NowPlayingControls));
      rectOf('disc', find.byType(PlayPauseButton));
      rectOf('column', find.byType(DesktopTrackColumn));
      final scroll = find.descendant(
        of: scope,
        matching: find.byType(Scrollable),
      );
      final sb2 = StringBuffer();
      double? extent;
      if (cover != null && scroll.evaluate().isNotEmpty) {
        extent = tester
            .state<ScrollableState>(scroll.first)
            .position
            .maxScrollExtent;
        sb.write(' maxScroll=${f1(extent)}');
      }
      debugPrint(sb.toString());
      if (slot != null) {
        check(
          (slot.height - seekBandHeight).abs() < 0.5,
          '$label: band height ${f1(slot.height)} != $seekBandHeight',
        );
      }
      if (controls != null) {
        // The lyrics screen has the smaller disc.
        final want = scope.evaluate().first.widget is LyricsScreen
            ? lyricsFooterPlaySize
            : nowPlayingControlsHeight;
        check(
          (controls.height - want).abs() < 0.5,
          '$label: controls height ${f1(controls.height)} != $want',
        );
      }
      // The full-bleed picture is not a square inside the column.
      if (cover != null && find.byType(NowPlayingBleed).evaluate().isEmpty) {
        // The box spans the column; its height is the cover's side.
        final side = cover.height;
        final cap = NowPlayingCoverBox.sideFor(view.width);
        final min = math.min(NowPlayingCoverBox.minSide, cap);
        check(
          side >= min - 0.5 && side <= cap + 0.5,
          '$label: cover ${f1(side)} outside ${f1(min)}..${f1(cap)}',
        );
        // The line page keeps the sound bar over the pinned deck.
        final line = find.descendant(
          of: scope,
          matching: find.byType(NowPlayingLyricLine),
        );
        final hasLine = line.evaluate().isNotEmpty;
        sb2.write(' lyrics=${hasLine ? 'line' : 'card'}');
        final deck = find.descendant(
          of: scope,
          matching: find.byType(NowPlayingDeck),
        );
        check(deck.evaluate().isNotEmpty, '$label: no deck on the page');
        if (deck.evaluate().isNotEmpty) {
          final rect = tester.getRect(deck.first);
          sb2.write(' deck=${f1(rect.top)}..${f1(rect.bottom)}');
          // A screen under 480 high scrolls the deck with the page.
          if (view.height >= 480) {
            check(
              (rect.bottom - view.height).abs() < 0.5,
              '$label: the deck ends at ${f1(rect.bottom)}, not at the '
              'screen edge ${f1(view.height)}',
            );
          }
        }
        final bar = find.descendant(
          of: scope,
          matching: find.byType(NowPlayingSoundBar),
        );
        if (hasLine) {
          check(
            side >= math.min(NowPlayingCoverBox.lineMinSide, cap) &&
                bar.evaluate().isNotEmpty &&
                deck.evaluate().isNotEmpty &&
                (view.height < 480 ||
                    tester.getRect(bar.first).bottom <=
                        tester.getRect(deck.first).top + 0.5),
            '$label: lyric line with cover ${f1(side)}, scrolls by $extent',
          );
        }
        // A card page too, until the cover is as small as it gets.
        if (!hasLine &&
            view.height >= 480 &&
            side > min + 0.5 &&
            tester.state<ScrollableState>(scroll.first).position.pixels == 0 &&
            bar.evaluate().isNotEmpty &&
            deck.evaluate().isNotEmpty) {
          check(
            tester.getRect(bar.first).bottom <=
                tester.getRect(deck.first).top + 0.5,
            '$label: the deck covers the sound bar',
          );
        }
        debugPrint(
          '$_p geo $label: coverSide=${f1(side)} cap=${f1(cap)} '
          'min=${f1(min)}${sb2.toString()}',
        );
      }
      drainErrors(label);
    }

    /// A tap in the strip above the Play disc (time row and the gap under it)
    /// must toggle play; a tap in the band's empty lower margin, just above
    /// the strip, must seek.
    Future<void> stripCheck(String label, Finder scope) async {
      final disc = find.descendant(
        of: scope,
        matching: find.byType(PlayPauseButton),
      );
      final dur = duration();
      if (disc.evaluate().isEmpty || dur == null) {
        debugPrint('$_p strip $label: SKIP (no disc or duration)');
        return;
      }
      final stripFinder = find.descendant(
        of: scope,
        matching: find.byKey(NowPlayingSeekControls.stripKey),
      );
      if (stripFinder.evaluate().isEmpty) {
        // Only the mobile page and lyrics screen call this, and both have a
        // strip: a missing one is a failure. The desktop panel has none and
        // never reaches this function.
        check(false, 'strip $label: the play strip is missing');
        return;
      }
      final strip = tester.getRect(stripFinder.first);
      final top = tester.getRect(disc.first).topCenter;
      final view = tester.view.physicalSize / tester.view.devicePixelRatio;
      if (top.dy < 50 || top.dy + 20 > view.height) {
        debugPrint(
          '$_p strip $label: SKIP (disc off screen, top=${f1(top.dy)})',
        );
        return;
      }
      Future<void> rewind() async {
        if (playing()) await player.pause();
        await player.seek(dur * 0.25);
        await settle();
      }

      // On the strip: toggles playback.
      await rewind();
      final before = playing();
      await tester.tapAt(strip.center);
      var toggled = false;
      try {
        await app.pumpUntil(
          () => playing() != before,
          what: 'play toggle after a tap above the disc',
          timeout: const Duration(seconds: 4),
        );
        toggled = true;
      } on TestFailure {
        toggled = false;
      }
      final drift = (position() - dur * 0.25).inMilliseconds.abs();
      debugPrint(
        '$_p strip $label: tap on the strip toggled=$toggled '
        'playing $before->${playing()} moved ${drift}ms of ${dur.inMilliseconds}ms',
      );
      check(toggled, 'strip $label: a tap on the strip did not toggle');
      await rewind();

      // On the band: seeks, playback state unchanged.
      final before2 = playing();
      // The band's empty lower margin, just above the strip (at any text size).
      await tester.tapAt(Offset(strip.center.dx, strip.top - 11));
      var sought = false;
      try {
        await app.pumpUntil(
          () =>
              (position() - dur * 0.25).inMilliseconds.abs() >
              dur.inMilliseconds * 0.1,
          what: 'seek after a tap on the band',
          timeout: const Duration(seconds: 4),
        );
        sought = true;
      } on TestFailure {
        sought = false;
      }
      final at = position().inMilliseconds / dur.inMilliseconds;
      debugPrint(
        '$_p strip $label: tap on the band sought=$sought '
        'at ${(at * 100).toStringAsFixed(0)} % playing $before2->${playing()}',
      );
      check(sought, 'strip $label: a tap on the band did not seek');
      check(
        playing() == before2,
        'strip $label: a tap on the band toggled playback',
      );
      await rewind();
    }

    /// The page has no play strip: the format line under the band opens the
    /// song info (and Back returns), and a tap in the band's lower margin
    /// still seeks without toggling playback.
    Future<void> formatCheck(String label, Finder scope) async {
      final row = find.descendant(of: scope, matching: find.byType(KTimeRow));
      final dur = duration();
      if (row.evaluate().isEmpty || dur == null) {
        debugPrint('$_p format $label: SKIP (no time row or duration)');
        return;
      }
      final strip = find.descendant(
        of: scope,
        matching: find.byKey(NowPlayingSeekControls.stripKey),
      );
      check(strip.evaluate().isEmpty, 'format $label: a play strip is drawn');
      final rect = tester.getRect(row.first);
      final view = tester.view.physicalSize / tester.view.devicePixelRatio;
      if (rect.top < 50 || rect.bottom + 20 > view.height) {
        debugPrint('$_p format $label: SKIP (time row off screen)');
        return;
      }
      if (playing()) await player.pause();
      await player.seek(dur * 0.25);
      await settle();
      final before = playing();
      await tester.tapAt(Offset(rect.center.dx, rect.top - 11));
      var sought = false;
      try {
        await app.pumpUntil(
          () =>
              (position() - dur * 0.25).inMilliseconds.abs() >
              dur.inMilliseconds * 0.1,
          what: 'seek after a tap on the band',
          timeout: const Duration(seconds: 4),
        );
        sought = true;
      } on TestFailure {
        sought = false;
      }
      check(sought, 'format $label: a tap on the band did not seek');
      check(
        playing() == before,
        'format $label: a tap on the band toggled playback',
      );
      await tester.tapAt(rect.center);
      final info = find.byType(SongInfoView);
      var opened = false;
      try {
        await app.pumpUntil(
          () => info.evaluate().isNotEmpty,
          what: 'the song info after a tap on the format line',
          timeout: const Duration(seconds: 4),
        );
        opened = true;
      } on TestFailure {
        opened = false;
      }
      check(opened, 'format $label: the format line did not open the info');
      if (opened) {
        await Navigator.of(tester.element(info.first)).maybePop();
        await settle();
      }
    }

    /// Waits for the waveform of the band under [scope] when the style draws it.
    Future<void> useStyle(
      SeekBarStyle style,
      Finder scope, {
      SquiggleAmplitude? amplitude,
    }) async {
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(style));
      if (amplitude != null) {
        await container
            .read(seekStyleTuningProvider.notifier)
            .update(
              (t) => t.withValue(
                SeekBarStyle.squiggle.name,
                'amplitude',
                amplitude.name,
              ),
            );
      }
      await settle();
      if (waveSeekBarStyles.contains(style)) {
        final bar = find.descendant(
          of: scope,
          matching: find.byType(KWaveformSeekBar),
        );
        await app.pumpUntil(
          () =>
              bar.evaluate().isNotEmpty &&
              tester.widget<KWaveformSeekBar>(bar.first).status ==
                  KWaveformStatus.ready,
          what: 'the waveform to be ready for $style',
          timeout: const Duration(seconds: 90),
        );
        await settle();
      }
    }

    final styleStates = <(String, SeekBarStyle, SquiggleAmplitude?)>[
      ('bars', SeekBarStyle.bars, null),
      ('dots', SeekBarStyle.dots, null),
      ('line', SeekBarStyle.line, null),
      ('mirror', SeekBarStyle.mirror, null),
      ('squiggle-high', SeekBarStyle.squiggle, SquiggleAmplitude.high),
      ('flat', SeekBarStyle.flat, null),
    ];

    Future<void> everyStyle(String prefix, Finder scope) async {
      for (final (name, style, amp) in styleStates) {
        await useStyle(style, scope, amplitude: amp);
        geo('$prefix-$name', scope);
        await shot('$prefix-$name');
      }
    }

    Future<void> settingsPage(String prefix) async {
      container.read(routerProvider).go(SettingsPaths.seekBar);
      await settle();
      await settle();
      final previews = find.byType(SeekStylePreview);
      final sizes = [
        for (var i = 0; i < previews.evaluate().length; i++)
          '${f1(tester.getSize(previews.at(i)).width)}x'
              '${f1(tester.getSize(previews.at(i)).height)}',
      ];
      debugPrint('$_p geo $prefix-settings: stylePreviews=$sizes');
      drainErrors('$prefix-settings');
      await shot('$prefix-settings');
    }

    try {
      // Mini player / player bar first: the app's own library page.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));

      // A fixture track only: the phone's own library is never played.
      final ids = await app.trackIdsByTitle();
      final id = TrackId(ids[fixtureTracks.first.title]!);
      await player.playTracks([
        id,
      ], context: const PlayContext(PlayContextKind.songs));
      await app.pumpUntil(
        () => container.read(nowPlayingProvider).value?.trackId == id,
        what: 'the fixture track to be playing',
        listen: [nowPlayingProvider],
      );
      await player.pause();
      final posSub = container.listen(playbackPositionProvider, (_, _) {});
      final Duration fixtureDuration;
      try {
        await app.pumpUntil(
          () => duration() != null,
          what: 'the duration of the fixture track',
        );
        fixtureDuration = duration()!;
      } finally {
        posSub.close();
      }
      await player.seek(fixtureDuration ~/ 4);
      await settle();
      debugPrint('$_p fixture duration $fixtureDuration');

      Future<void> mobilePhase(
        String prefix,
        List<(Size?, double)> configs,
        Size? extraSize,
      ) async {
        container.read(routerProvider).go('/library/songs');
        await settle();
        final mini = find.byType(MiniPlayer).hitTestable();
        await app.pumpUntil(
          () => mini.evaluate().isNotEmpty,
          what: 'the mini player',
        );
        final miniRect = tester.getRect(mini.first);
        debugPrint(
          '$_p geo $prefix-miniplayer: ${f1(miniRect.width)}x${f1(miniRect.height)}',
        );
        drainErrors('$prefix-miniplayer');
        await shot('$prefix-miniplayer');

        await tester.tap(mini.first);
        final page = find.byType(MobileNowPlaying);
        await app.pumpUntil(
          () => page.evaluate().isNotEmpty,
          what: 'the mobile Now Playing page',
        );
        await settle();

        // Every style at the first config (the real size, text 100 %).
        await everyStyle('$prefix-np', page);
        await useStyle(SeekBarStyle.bars, page);
        await formatCheck('$prefix-np', page);

        // Lyrics screen: bars and squiggle, strip check.
        await openLyricsScreen(tester, app);
        final lyrics = find.byType(LyricsScreen);
        await settle();
        geo('$prefix-lyrics', lyrics);
        await shot('$prefix-lyrics');
        await stripCheck('$prefix-lyrics', lyrics);
        await useStyle(
          SeekBarStyle.squiggle,
          lyrics,
          amplitude: SquiggleAmplitude.high,
        );
        geo('$prefix-lyrics-squiggle', lyrics);
        await shot('$prefix-lyrics-squiggle');
        await useStyle(SeekBarStyle.bars, lyrics);
        await tester.tap(
          find
              .descendant(
                of: find.byType(LyricsScreenHeader),
                matching: find.byType(KIconButton),
              )
              .first,
        );
        await app.pumpUntil(
          () => lyrics.evaluate().isEmpty,
          what: 'the lyrics screen to close',
        );
        await settle();

        // Sizes and text scales of the flexible cover.
        for (final (size, scale) in configs) {
          await setView(size, scale);
          final label = size == null
              ? '$prefix-np-phone-x${scale.toStringAsFixed(0)}'
              : '$prefix-np-${size.width.toInt()}x${size.height.toInt()}-x${scale.toStringAsFixed(0)}';
          geo(label, page);
          await shot(label);
          await formatCheck(label, page);
          // Scroll fallback: show the end of the page too.
          final scroll = find.descendant(
            of: page,
            matching: find.byType(Scrollable),
          );
          if (scroll.evaluate().isNotEmpty) {
            final pos = tester.state<ScrollableState>(scroll.first).position;
            if (pos.maxScrollExtent > 0.5) {
              pos.jumpTo(pos.maxScrollExtent);
              await settle();
              await shot('$label-scrolled');
              pos.jumpTo(0);
              await settle();
            }
          }
        }
        // 200 % text on the lyrics screen and the Thanh tua page.
        await setView(extraSize, 2);
        await openLyricsScreen(tester, app);
        final lyrics2 = find.byType(LyricsScreen);
        await settle();
        geo('$prefix-lyrics-x2', lyrics2);
        await shot('$prefix-lyrics-x2');
        await stripCheck('$prefix-lyrics-x2', lyrics2);
        await tester.tap(
          find
              .descendant(
                of: find.byType(LyricsScreenHeader),
                matching: find.byType(KIconButton),
              )
              .first,
        );
        await app.pumpUntil(
          () => lyrics2.evaluate().isEmpty,
          what: 'the lyrics screen to close',
        );
        await settle();
        await settingsPage('$prefix-x2');
        await setView(extraSize, 1);
      }

      if (Platform.isAndroid) {
        await settingsPage('android');
        await mobilePhase('android', [(null, 1), (null, 2)], null);
      } else {
        // Desktop: player bar, then the panel.
        container.read(routerProvider).go('/library/songs');
        await settle();
        final bar = find.byType(PlayerBar);
        await app.pumpUntil(
          () => bar.evaluate().isNotEmpty,
          what: 'the desktop player bar',
        );
        debugPrint(
          '$_p geo desktop-playerbar: ${f1(tester.getSize(bar.first).width)}x'
          '${f1(tester.getSize(bar.first).height)}',
        );
        drainErrors('desktop-playerbar');
        await shot('desktop-playerbar');
        await settingsPage('desktop');

        container.read(nowPlayingPanelProvider.notifier).open();
        final panel = find.byType(DesktopNowPlaying);
        await app.pumpUntil(
          () => panel.evaluate().isNotEmpty,
          what: 'the desktop Now Playing panel',
        );
        await settle();
        await everyStyle('desktop-np', panel);
        await useStyle(SeekBarStyle.bars, panel);
        // The desktop panel has no strip: the 8 dp gap sits between the band
        // and the transport row (a tap there seeks), so only log it.
        final band = tester.getRect(
          find.descendant(of: panel, matching: find.byType(NowPlayingSeekSlot)),
        );
        final disc = tester.getRect(
          find
              .descendant(of: panel, matching: find.byType(PlayPauseButton))
              .first,
        );
        debugPrint(
          '$_p geo desktop-np-gap: band bottom ${f1(band.bottom)} '
          'disc top ${f1(disc.top)} gap ${f1(disc.top - band.bottom)}',
        );
        container.read(nowPlayingPanelProvider.notifier).close();
        await settle();

        // Mobile shell at small sizes.
        await setView(const Size(412, 915), 1);
        await settingsPage('mobile412');
        await mobilePhase('mobile412', [
          (const Size(412, 915), 1),
          (const Size(412, 915), 2),
          (const Size(360, 640), 1),
          (const Size(360, 640), 2),
          (const Size(360, 520), 2),
        ], const Size(360, 640));
      }
    } finally {
      // Put every changed setting back, also when an assertion failed.
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await container.read(appTextScaleProvider.notifier).set(textScale0);
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      if (playing()) await player.pause();
      await settle();
      debugPrint('$_p restored: $style0 ${tuning0.toJson()}');
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
