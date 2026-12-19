import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Color, Size;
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
import 'package:hilody_ui/hilody_ui.dart'
    show KSeekKind, KSeekSkinLayer, KSkinFixedColor, KWaveformSeekBar;
import 'package:integration_test/integration_test.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINRANDOM-CHECK';
const _neonPrimary = KSkinFixedColor(Color(0xFFFF4FD8));
const _fireflyPrimary = KSkinFixedColor(Color(0xFFCCFF00));

/// Self-check of random-per-song seek bar skins in Now Playing:
/// 1. Two fixture skins (`neon.zip`, `firefly.zip`) installed from `skinzips/`.
/// 2. Random ON + next track -> mounted Now Playing main bar's decoded skin
///    changes to the other skin (`neon`: bars/#ff4fd8/glow 8; `firefly`:
///    dots/#ccff00/glow 12 with decoded emitter image).
/// 3. Random OFF + manual skin + next/previous track -> mounted Now Playing
///    main bar stays on `neon`.
/// 4. Removing one skin down to 1 -> random mode automatically turns OFF.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`.
///
/// Linux:
/// ```bash
/// ART=$(.claude/scripts/it-prepare.sh <ref> linux seek_skin_random_selfcheck_test.dart)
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
/// ART=$(.claude/scripts/it-prepare.sh <ref> android seek_skin_random_selfcheck_test.dart)
/// .claude/scripts/it-run.sh "$ART"
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'random seek bar skin changes per track, stays when off, turns off when <2 remain',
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
        requiredSlugs: const ['neon', 'firefly'],
      );

      final style0 = container.read(seekStyleChoiceProvider);
      final fallback0 = container.read(seekFallbackChoiceProvider);
      final random0 = container.read(seekSkinRandomProvider);
      final beforeRandom0 = container.read(seekSkinBeforeRandomProvider);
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
        androidDirName: 'skinrandom-shots',
        fileName: 'skinrandom-$platform-$state',
      );

      String? drawnSkinId() =>
          switch (container.read(seekRandomResolvedStyleProvider).shownMain) {
            DrawnSkin(:final skin) => skin.installId,
            _ => null,
          };

      final nowPlayingPage = Platform.isAndroid
          ? find.byType(MobileNowPlaying)
          : find.byType(DesktopNowPlaying);

      /// Checks whether the mounted Now Playing main `PlaybackWaveformSeekBar`
      /// is currently rendering the expected decoded fixture skin (`neon` or
      /// `firefly`), not a disconnected bar or undecoded fallback.
      bool mountedMainBarMatches({
        required String expectedId,
        required String neonId,
        required String fireflyId,
      }) {
        final seekBar = find.descendant(
          of: nowPlayingPage,
          matching: find.byType(PlaybackWaveformSeekBar),
        );
        if (seekBar.evaluate().isEmpty) return false;
        final waveBar = find.descendant(
          of: seekBar.first,
          matching: find.byType(KWaveformSeekBar),
        );
        if (waveBar.evaluate().isEmpty) return false;
        final bar = tester.widget<KWaveformSeekBar>(waveBar.first);
        final barSkin = bar.skin;
        if (barSkin == null) return false;
        final mainLayerFinder = find.descendant(
          of: waveBar.first,
          matching: find.byWidgetPredicate(
            (w) => w is KSeekSkinLayer && identical(w.style, barSkin),
          ),
        );
        if (mainLayerFinder.evaluate().isEmpty) return false;
        final layer = tester.widget<KSeekSkinLayer>(mainLayerFinder.first);
        final skin = layer.style.skin;
        if (expectedId == neonId) {
          return bar.kind == KSeekKind.bars &&
              skin.primary == _neonPrimary &&
              skin.glow == 8 &&
              skin.emitter == null;
        }
        if (expectedId == fireflyId) {
          return bar.kind == KSeekKind.dots &&
              skin.primary == _fireflyPrimary &&
              skin.glow == 12 &&
              skin.emitter != null;
        }
        return false;
      }

      Future<void> expectMountedMainBarSkin({
        required String expectedId,
        required String neonId,
        required String fireflyId,
        required String stepLabel,
      }) async {
        await app.pumpUntil(
          () => mountedMainBarMatches(
            expectedId: expectedId,
            neonId: neonId,
            fireflyId: fireflyId,
          ),
          what:
              'mounted Now Playing main seek bar decoded style for $stepLabel ($expectedId)',
        );
        expect(
          mountedMainBarMatches(
            expectedId: expectedId,
            neonId: neonId,
            fireflyId: fireflyId,
          ),
          isTrue,
          reason:
              'mounted Now Playing main seek bar must render decoded style for $stepLabel ($expectedId)',
        );
      }

      try {
        // 1. Install two fixture skins on a clean profile.
        final skinA = await installSkinZipOrFail(
          container,
          '${zipDir.path}/neon.zip',
          installedByRun: installedByRun,
        );
        final skinB = await installSkinZipOrFail(
          container,
          '${zipDir.path}/firefly.zip',
          installedByRun: installedByRun,
        );
        await app.pumpUntil(() {
          final byId = container
              .read(installedSkinSeekStylesProvider)
              .value
              ?.byId;
          return byId != null &&
              byId.containsKey(skinA) &&
              byId.containsKey(skinB);
        }, what: 'both skins in installedSkinSeekStylesProvider');

        // Play a 2-track queue from fixture tracks and open Now Playing.
        final ids = await app.trackIdsByTitle();
        final track1 = TrackId(ids[fixtureTracks[0].title]!);
        final track2 = TrackId(ids[fixtureTracks[1].title]!);
        await player.playTracks([
          track1,
          track2,
        ], context: const PlayContext(PlayContextKind.songs));
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == track1,
          what: 'track 1 playing',
        );
        await player.pause();

        if (Platform.isAndroid) {
          final mini = find.byType(MiniPlayer).hitTestable();
          await app.pumpUntil(
            () => mini.evaluate().isNotEmpty,
            what: 'MiniPlayer',
          );
          await tester.tap(mini.first);
        } else {
          container.read(nowPlayingPanelProvider.notifier).open();
        }
        await app.pumpUntil(
          () => nowPlayingPage.evaluate().isNotEmpty,
          what: 'Now Playing host',
        );
        await settle();

        // 2. Turn random ON -> skin is picked and rendered on the mounted main
        //    seek bar, and next track changes both provider and mounted bar.
        final enabled = await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true);
        expect(
          enabled,
          isTrue,
          reason: 'random mode must turn on with 2 skins',
        );
        await app.pumpUntil(
          () => drawnSkinId() == skinA || drawnSkinId() == skinB,
          what: 'random skin picked for track 1',
        );
        final skinOnTrack1 = drawnSkinId()!;
        await expectMountedMainBarSkin(
          expectedId: skinOnTrack1,
          neonId: skinA,
          fireflyId: skinB,
          stepLabel: 'random track 1',
        );
        await shot('random-track1');
        debugPrint('$_p random track1 skin=$skinOnTrack1');

        await player.next();
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == track2,
          what: 'track 2 playing',
        );
        await player.pause();
        await app.pumpUntil(
          () => drawnSkinId() != null && drawnSkinId() != skinOnTrack1,
          what: 'random skin to change on next track',
        );
        final skinOnTrack2 = drawnSkinId()!;
        expect(skinOnTrack2, isNot(skinOnTrack1));
        expect({skinOnTrack1, skinOnTrack2}, {skinA, skinB});
        await expectMountedMainBarSkin(
          expectedId: skinOnTrack2,
          neonId: skinA,
          fireflyId: skinB,
          stepLabel: 'random track 2',
        );
        await shot('random-track2');
        debugPrint('$_p random track2 skin=$skinOnTrack2');

        // 3. Turn random OFF, pick skinA manually -> next/previous keeps skinA
        //    on both provider and mounted main bar.
        await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(false);
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(SkinSeekStyle(skinA));
        await app.pumpUntil(
          () =>
              !container.read(seekSkinRandomProvider) && drawnSkinId() == skinA,
          what: 'random off and skinA drawn',
        );
        await expectMountedMainBarSkin(
          expectedId: skinA,
          neonId: skinA,
          fireflyId: skinB,
          stepLabel: 'random off before track switch',
        );
        await player.previous();
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == track1,
          what: 'back on track 1 with random off',
        );
        await player.pause();
        await settle();
        expect(
          drawnSkinId(),
          skinA,
          reason: 'manual skin must stay fixed across track changes when random is off',
        );
        await expectMountedMainBarSkin(
          expectedId: skinA,
          neonId: skinA,
          fireflyId: skinB,
          stepLabel: 'random off after track switch',
        );
        debugPrint('$_p random off stayed on $skinA');

        // 4. Turn random ON again, then remove skinB -> random turns OFF automatically.
        final enabledAgain = await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true);
        expect(enabledAgain, isTrue);
        await settle();
        expect(container.read(seekSkinRandomProvider), isTrue);

        await removeSkinOrFail(
          container,
          skinB,
          installedByRun: installedByRun,
          pumpUntil: app.pumpUntil,
        );
        await app.pumpUntil(
          () => !container.read(seekSkinRandomProvider),
          what: 'random mode automatically turned off when <2 skins remain',
        );
        await shot('after-removal-random-off');
        debugPrint('$_p removal down to 1 turned random off');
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
            () => container.read(seekSkinRandomProvider.notifier).set(random0),
            () => container
                .read(seekSkinBeforeRandomProvider.notifier)
                .set(beforeRandom0),
            () => container
                .read(seekFallbackChoiceProvider.notifier)
                .set(fallback0),
            () => container.read(seekStyleChoiceProvider.notifier).set(style0),
            settle,
          ],
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
