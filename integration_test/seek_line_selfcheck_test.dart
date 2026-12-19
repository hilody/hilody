import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KSeekKind, KWaveformSeekBar, KWaveformStatus;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';

/// Self-check of the "Đường" (line) seek bar style: the Settings page with
/// the Đường card chosen, and Now Playing mid-song with rest dim, outline and
/// hidden, then in the light theme. Works on Linux (1400x900) and Android.
/// Screenshots go to `$SHOT_DIR` as `seekline-<platform>-<state>.png`; logs
/// carry the prefix `SEEKLINE-CHECK`. Every setting it changes is restored.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_line_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('line seek style on the settings page and in Now Playing', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }

    final app = await startHilody(tester);
    final container = app.container;
    final player = container.read(playerControllerProvider);

    final style0 = container.read(seekStyleChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    final theme0 = container.read(themeChoiceProvider);
    debugPrint('SEEKLINE-CHECK before: $style0 ${tuning0.toJson()} $theme0');

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String name) async {
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          debugPrint(
            'SEEKLINE-CHECK shot $name size ${image.width}x${image.height}',
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (Platform.isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('SEEKLINE-CHECK screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/seekline-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('SEEKLINE-CHECK shot $name ${file.path}');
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
        debugPrint('SEEKLINE-CHECK screenshot $name FAILED: $e');
      }
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    try {
      // Choose the line style through the setting, then show its page.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.line));
      await container
          .read(seekStyleTuningProvider.notifier)
          .update((t) => t.withValue('line', 'rest', WaveRest.dim.name));
      await settle();
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.line),
      );

      container.read(routerProvider).go(SettingsPaths.seekBar);
      await settle();
      await shot('seekline-$platform-settings');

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

      final Finder page;
      if (Platform.isAndroid) {
        final mini = find.byType(MiniPlayer).hitTestable();
        await app.pumpUntil(
          () => mini.evaluate().isNotEmpty,
          what: 'the mini player',
        );
        await tester.tap(mini.first);
        page = find.byType(MobileNowPlaying);
      } else {
        container.read(nowPlayingPanelProvider.notifier).open();
        page = find.byType(DesktopNowPlaying);
      }
      final bar = find.descendant(
        of: page,
        matching: find.byType(KWaveformSeekBar),
      );
      await app.pumpUntil(
        () => page.evaluate().isNotEmpty && bar.evaluate().isNotEmpty,
        what: 'Now Playing with its seek bar',
      );
      // The waveform is decoded in the background: wait for it, bounded.
      await app.pumpUntil(
        () =>
            bar.evaluate().isNotEmpty &&
            tester.widget<KWaveformSeekBar>(bar.first).status ==
                KWaveformStatus.ready,
        what: 'the waveform to be ready',
        timeout: const Duration(seconds: 90),
      );
      final widget = tester.widget<KWaveformSeekBar>(bar.first);
      expect(widget.kind, KSeekKind.line);
      expect(widget.levels, isNotNull, reason: 'waveform levels are there');
      final duration = widget.duration;
      expect(duration, isNotNull, reason: 'the track has a duration');
      await player.seek(duration! ~/ 2);
      await settle();
      debugPrint(
        'SEEKLINE-CHECK bar kind ${widget.kind}, duration $duration, '
        'levels ${widget.levels!.length}',
      );

      Future<void> state(WaveRest rest, String name) async {
        await container
            .read(seekStyleTuningProvider.notifier)
            .update((t) => t.withValue('line', 'rest', rest.name));
        await settle();
        expect(
          waveOptionsOf(
            container.read(seekStyleTuningProvider),
            SeekBarStyle.line,
          ).rest,
          rest,
        );
        expect(tester.widget<KWaveformSeekBar>(bar.first).kind, KSeekKind.line);
        await shot('seekline-$platform-$name');
      }

      await state(WaveRest.dim, 'dim');
      await state(WaveRest.outline, 'outline');
      await state(WaveRest.hidden, 'hidden');

      // Light theme, rest dim.
      await container.read(themeChoiceProvider.notifier).set(ThemeChoice.light);
      await state(WaveRest.dim, 'light-dim');
      await state(WaveRest.outline, 'light-outline');
    } finally {
      // Put every changed setting back, also when an assertion failed.
      await container.read(themeChoiceProvider.notifier).set(theme0);
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      await settle();
      debugPrint(
        'SEEKLINE-CHECK restored: $style0 ${tuning0.toJson()} $theme0',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
