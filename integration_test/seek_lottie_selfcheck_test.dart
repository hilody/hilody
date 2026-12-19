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
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart' show KLottieThumb, KSeekSkinLayer;
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart'
    show SkinOverlayPainter;
import 'package:integration_test/integration_test.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINLOTTIE-CHECK';

/// Self-check of Lottie-thumb seek bar skin rendering (`vinyl.zip`) in Now
/// Playing: installs `vinyl` from `skinzips/`, selects it, verifies the mounted
/// Now Playing `KSeekSkinLayer`'s `SkinOverlayPainter` attaches the decoded
/// animated `KLottieThumb` with `showThumb == true` and `motion == true` (no
/// decode failures), verifies reduced motion propagates
/// `MediaQuery.disableAnimations` and flips the mounted
/// `SkinOverlayPainter.motion` from `true` to `false` while keeping the vinyl
/// thumb and `showThumb == true`, and cleans up only what this run installed.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`. Run commands
/// from `hilody-community/`.
///
/// Linux:
/// ```bash
/// ART=$(../.claude/scripts/it-prepare.sh <ref> linux seek_lottie_selfcheck_test.dart)
/// SKIN_ZIPS=test/plugins/fixtures/skins/zips SHOT_DIR=<dir> ../.claude/scripts/it-run.sh "$ART"
/// ```
///
/// Android phone (`pm clear` + push BEFORE `it-run.sh`, NEVER pass `--clear`).
/// This selfcheck calls `playTracks`; it turns off "Tạm dừng khi âm lượng về 0"
/// (`pauseAtSilenceProvider`) itself before playback and restores it in
/// cleanup. Outside 20:00–24:00 local time, save the current media volume, set
/// it to 0 before running, and restore it afterwards:
/// ```bash
/// adb -s <serial> shell pm clear io.github.hilody.hilody
/// adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_AUDIO
/// adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_IMAGES
/// adb -s <serial> shell mkdir -p /sdcard/Android/data/io.github.hilody.hilody/files/skinzips
/// adb -s <serial> push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
/// # Outside 20:00-24:00:
/// # adb -s <serial> shell cmd media_session volume --stream 3 --get
/// # adb -s <serial> shell cmd media_session volume --stream 3 --set 0
/// ART=$(../.claude/scripts/it-prepare.sh <ref> android seek_lottie_selfcheck_test.dart)
/// ../.claude/scripts/it-run.sh "$ART"
/// # Restore saved volume afterwards:
/// # adb -s <serial> shell cmd media_session volume --stream 3 --set <saved>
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
      final pauseAtSilence0 = container.read(pauseAtSilenceProvider);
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

      Finder overlayPaintFinder(Finder skinLayer) => find.descendant(
        of: skinLayer.first,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is SkinOverlayPainter,
        ),
      );

      SkinOverlayPainter? mountedOverlayPainter(Finder skinLayer) {
        if (skinLayer.evaluate().isEmpty) return null;
        final paints = overlayPaintFinder(skinLayer);
        if (paints.evaluate().isEmpty) return null;
        return tester.widget<CustomPaint>(paints.first).painter!
            as SkinOverlayPainter;
      }

      try {
        // Turn off "Tạm dừng khi âm lượng về 0" after startHilody seeds
        // settings and before any playback so volume-0 phone runs work;
        // restored in verified cleanup below.
        await container.read(pauseAtSilenceProvider.notifier).set(false);
        expect(container.read(pauseAtSilenceProvider), isFalse);

        // Install vinyl.zip strictly (fails immediately if missing or refused).
        final vinylId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/vinyl.zip',
          installedByRun: installedByRun,
        );
        await app.pumpUntil(
          () {
            final byId = container
                .read(installedSkinSeekStylesProvider)
                .value
                ?.byId;
            return byId != null && byId.containsKey(vinylId);
          },
          what: 'vinyl skin in installedSkinSeekStylesProvider',
          listen: [installedSkinSeekStylesProvider],
        );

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
          listen: [nowPlayingProvider],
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
        await app.pumpUntil(
          () {
            final painter = mountedOverlayPainter(layer);
            return painter != null &&
                painter.skin.thumb is KLottieThumb &&
                painter.showThumb &&
                painter.motion;
          },
          what: 'mounted SkinOverlayPainter with vinyl KLottieThumb, showThumb=true, motion=true',
        );
        await settle();

        final (resolved, vinylStyle) = await withActiveProviders(
          container,
          [seekRandomResolvedStyleProvider, installedSkinSeekStylesProvider],
          () async => (
            container.read(seekRandomResolvedStyleProvider),
            container
                .read(installedSkinSeekStylesProvider)
                .requireValue
                .byId[vinylId]!,
          ),
        );
        expect(resolved.shownMain, isA<DrawnSkin>());
        expect((resolved.shownMain! as DrawnSkin).skin.installId, vinylId);
        expect(
          container.read(skinDecodeFailuresProvider).isFailed(vinylStyle),
          isFalse,
          reason: 'vinyl Lottie skin must decode without failure',
        );

        final overlayPaint = overlayPaintFinder(layer);
        expect(overlayPaint, findsOneWidget);
        final overlaySize = tester.getSize(overlayPaint.first);
        expect(overlaySize.width, greaterThan(0));
        expect(overlaySize.height, greaterThan(0));
        final normalPainter = mountedOverlayPainter(layer)!;
        expect(normalPainter.skin.thumb, isA<KLottieThumb>());
        final lottieThumb = normalPainter.skin.thumb! as KLottieThumb;
        expect(lottieThumb.animated, isTrue);
        expect(lottieThumb.frameCount, greaterThan(1));
        expect(normalPainter.showThumb, isTrue);
        expect(normalPainter.thumbRect(overlaySize), isNotNull);
        expect(
          MediaQuery.disableAnimationsOf(tester.element(layer.first)),
          isFalse,
          reason: 'normal motion mode must keep animations enabled on KSeekSkinLayer',
        );
        expect(
          normalPainter.motion,
          isTrue,
          reason: 'normal motion mode must pass motion=true to mounted SkinOverlayPainter',
        );
        await shot('vinyl-normal');
        debugPrint(
          '$_p vinyl rendered with KLottieThumb (${lottieThumb.frameCount} frames)',
        );

        // Reduced motion propagates MediaQuery.disableAnimations to
        // KSeekSkinLayer and flips the mounted SkinOverlayPainter.motion from
        // true to false while keeping the vinyl thumb and showThumb=true.
        await container.read(appMotionProvider.notifier).set(false);
        await app.pumpUntil(
          () {
            final painter = mountedOverlayPainter(layer);
            return painter != null &&
                MediaQuery.disableAnimationsOf(tester.element(layer.first)) &&
                !painter.motion;
          },
          what: 'reduced motion flipped mounted SkinOverlayPainter.motion to false',
        );
        await settle();
        expect(
          MediaQuery.disableAnimationsOf(tester.element(layer.first)),
          isTrue,
          reason: 'appMotion=false must disable animations on KSeekSkinLayer',
        );
        final reducedPainter = mountedOverlayPainter(layer);
        expect(reducedPainter, isNotNull);
        expect(reducedPainter!.skin.thumb, isA<KLottieThumb>());
        expect(
          reducedPainter.showThumb,
          isTrue,
          reason: 'vinyl thumb must stay enabled under reduced motion',
        );
        expect(
          reducedPainter.motion,
          isFalse,
          reason: 'reduced motion must flip mounted SkinOverlayPainter.motion to false',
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
            () => container
                .read(pauseAtSilenceProvider.notifier)
                .set(pauseAtSilence0),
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
