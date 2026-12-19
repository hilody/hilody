import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show CustomPaint, MediaQuery, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart' show KLottieThumb, KSeekSkinLayer;
import 'package:integration_test/integration_test.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINLOTTIE-CHECK';

/// Self-check of Lottie-thumb seek bar skin rendering (`vinyl.zip`) in Now
/// Playing: installs `vinyl` from `skinzips/`, selects it, verifies the mounted
/// Now Playing `KSeekSkinLayer` decodes and attaches an animated `KLottieThumb`
/// with a non-zero overlay painter and no decode failures, verifies reduced
/// motion propagates `MediaQuery.disableAnimations` to `KSeekSkinLayer` and
/// freezes `KLottieThumb` at frame 0, and cleans up only what this run
/// installed.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`.
///
/// Linux:
/// ```bash
/// ART=$(.claude/scripts/it-prepare.sh <ref> linux seek_lottie_selfcheck_test.dart)
/// SKIN_ZIPS=test/plugins/fixtures/skins/zips SHOT_DIR=<dir> .claude/scripts/it-run.sh "$ART"
/// ```
///
/// Android phone (`pm clear` + push BEFORE `it-run.sh`, NEVER pass `--clear`).
/// Outside 20:00–24:00 local time, this selfcheck calls `playTracks`, so set
/// media volume to 0 and turn off "Tạm dừng khi âm lượng về 0" before running
/// (restore both afterwards):
/// ```bash
/// adb -s 12f5c1bf0505 shell pm clear io.github.hilody.hilody
/// adb -s 12f5c1bf0505 shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_AUDIO
/// adb -s 12f5c1bf0505 shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_IMAGES
/// adb -s 12f5c1bf0505 shell mkdir -p /sdcard/Android/data/io.github.hilody.hilody/files/skinzips
/// adb -s 12f5c1bf0505 push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
/// # Outside 20:00-24:00:
/// # adb -s 12f5c1bf0505 shell cmd media_session volume --stream 3 --set 0
/// ART=$(.claude/scripts/it-prepare.sh <ref> android seek_lottie_selfcheck_test.dart)
/// .claude/scripts/it-run.sh "$ART"
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Lottie skin (vinyl) installs, decodes, renders, and obeys reduced motion in Now Playing',
    (tester) async {
      final platform = Platform.isAndroid ? 'android' : 'linux';
      if (!Platform.isAndroid) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1400, 900);
        addTearDown(tester.view.reset);
      }

      final app = await startHilody(
        tester,
        overrides: [
          documentPickerProvider.overrideWithValue(SkinSelfcheckFilePicker()),
        ],
      );
      final container = app.container;
      final player = container.read(playerControllerProvider);
      final zipDir = await resolveSkinZipDir(
        tester,
        requiredSlugs: const ['vinyl'],
      );

      final style0 = container.read(seekStyleChoiceProvider);
      final random0 = container.read(seekSkinRandomProvider);
      final beforeRandom0 = container.read(seekSkinBeforeRandomProvider);
      final motion0 = container.read(appMotionProvider);
      final installedByRun = <String>{};
      Object? primaryError;

      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      Future<void> shot(String state) => captureSelfcheckShot(
        tester,
        prefix: _p,
        androidDirName: 'skinlottie-shots',
        fileName: 'skinlottie-$platform-$state',
      );

      try {
        // Install vinyl.zip strictly (fails immediately if missing or refused).
        final vinylId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/vinyl.zip',
          installedByRun: installedByRun,
        );
        await app.pumpUntil(() {
          final byId = container
              .read(installedSkinSeekStylesProvider)
              .value
              ?.byId;
          return byId != null && byId.containsKey(vinylId);
        }, what: 'vinyl skin in installedSkinSeekStylesProvider');

        await container.read(appMotionProvider.notifier).set(true);
        await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(false);
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(SkinSeekStyle(vinylId));

        final ids = await app.trackIdsByTitle();
        final track = TrackId(ids[fixtureTracks.first.title]!);
        await player.playTracks([
          track,
        ], context: const PlayContext(PlayContextKind.songs));
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == track,
          what: 'fixture track loaded',
        );
        await player.pause();

        final Finder page;
        if (Platform.isAndroid) {
          final mini = find.byType(MiniPlayer).hitTestable();
          await app.pumpUntil(
            () => mini.evaluate().isNotEmpty,
            what: 'MiniPlayer',
          );
          await tester.tap(mini.first);
          page = find.byType(MobileNowPlaying);
        } else {
          container.read(nowPlayingPanelProvider.notifier).open();
          page = find.byType(DesktopNowPlaying);
        }
        await app.pumpUntil(
          () => page.evaluate().isNotEmpty,
          what: 'Now Playing host',
        );

        final seekBar = find.descendant(
          of: page,
          matching: find.byType(PlaybackWaveformSeekBar),
        );
        final layer = find.descendant(
          of: seekBar,
          matching: find.byType(KSeekSkinLayer),
        );
        await app.pumpUntil(() {
          if (layer.evaluate().isEmpty) return false;
          final w = tester.widget<KSeekSkinLayer>(layer.first);
          return w.style.skin.thumb is KLottieThumb;
        }, what: 'KSeekSkinLayer with decoded KLottieThumb for vinyl skin');
        await settle();

        final resolved = container.read(seekRandomResolvedStyleProvider);
        expect(resolved.shownMain, isA<DrawnSkin>());
        expect((resolved.shownMain! as DrawnSkin).skin.installId, vinylId);
        final vinylStyle = container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[vinylId]!;
        expect(
          container.read(skinDecodeFailuresProvider).isFailed(vinylStyle),
          isFalse,
          reason: 'vinyl Lottie skin must decode without failure',
        );

        final layerWidget = tester.widget<KSeekSkinLayer>(layer.first);
        final lottieThumb = layerWidget.style.skin.thumb! as KLottieThumb;
        expect(lottieThumb.animated, isTrue);
        expect(lottieThumb.frameCount, greaterThan(1));
        expect(tester.getSize(layer.first).width, greaterThan(0));
        expect(tester.getSize(layer.first).height, greaterThan(0));
        final overlayPaint = find.descendant(
          of: layer.first,
          matching: find.byType(CustomPaint),
        );
        expect(overlayPaint, findsWidgets);
        expect(tester.getSize(overlayPaint.last).width, greaterThan(0));
        expect(tester.getSize(overlayPaint.last).height, greaterThan(0));
        expect(
          MediaQuery.disableAnimationsOf(tester.element(layer.first)),
          isFalse,
          reason: 'normal motion mode must keep animations enabled on KSeekSkinLayer',
        );
        await shot('vinyl-normal');
        debugPrint(
          '$_p vinyl rendered with KLottieThumb (${lottieThumb.frameCount} frames)',
        );

        // Reduced motion propagates MediaQuery.disableAnimations to
        // KSeekSkinLayer and freezes KLottieThumb at frame 0 without errors.
        await container.read(appMotionProvider.notifier).set(false);
        await app.pumpUntil(
          () => MediaQuery.disableAnimationsOf(tester.element(layer.first)),
          what: 'reduced motion propagated to KSeekSkinLayer',
        );
        await settle();
        expect(
          MediaQuery.disableAnimationsOf(tester.element(layer.first)),
          isTrue,
          reason: 'appMotion=false must disable animations on KSeekSkinLayer',
        );
        final reducedThumb =
            tester.widget<KSeekSkinLayer>(layer.first).style.skin.thumb
                as KLottieThumb?;
        expect(reducedThumb, isNotNull);
        expect(
          reducedThumb!.frameAt(time: 1.0, playing: true, motion: false),
          0,
          reason: 'reduced motion must freeze KLottieThumb at frame 0',
        );
        expect(
          container.read(skinDecodeFailuresProvider).isFailed(vinylStyle),
          isFalse,
        );
        expect(tester.takeException(), isNull);
        await shot('vinyl-reduced-motion');
      } on Object catch (e) {
        primaryError = e;
        rethrow;
      } finally {
        await cleanupSkinSelfcheck(
          container: container,
          pumpUntil: app.pumpUntil,
          prefix: _p,
          installedByRun: installedByRun,
          primaryError: primaryError,
          restoreSteps: [
            () async {
              if (container.read(isPlayingProvider)) await player.pause();
              if (!Platform.isAndroid) {
                container.read(nowPlayingPanelProvider.notifier).close();
              }
            },
            () => container.read(appMotionProvider.notifier).set(motion0),
            () => container.read(seekSkinRandomProvider.notifier).set(random0),
            () => container
                .read(seekSkinBeforeRandomProvider.notifier)
                .set(beforeRandom0),
            () => container.read(seekStyleChoiceProvider.notifier).set(style0),
            settle,
          ],
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
