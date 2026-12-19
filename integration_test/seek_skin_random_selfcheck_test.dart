import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Size;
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
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINRANDOM-CHECK';

/// Self-check of random-per-song seek bar skins in Now Playing:
/// 1. Two fixture skins (`neon.zip`, `firefly.zip`) installed from `skinzips/`.
/// 2. Random ON + next track -> main seek bar skin changes to the other skin.
/// 3. Random OFF + manual skin + next track -> main seek bar skin stays fixed.
/// 4. Removing one skin down to 1 -> random mode automatically turns OFF.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`.
/// - Linux: `SKIN_ZIPS=<path/to/test/plugins/fixtures/skins/zips>`
/// - Android: `adb push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/`
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_skin_random_selfcheck_test.dart
/// SKIN_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh [--clear] <artifact dir>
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
          await app.pumpUntil(
            () => find.byType(MobileNowPlaying).evaluate().isNotEmpty,
            what: 'MobileNowPlaying',
          );
        } else {
          container.read(nowPlayingPanelProvider.notifier).open();
          await app.pumpUntil(
            () => find.byType(DesktopNowPlaying).evaluate().isNotEmpty,
            what: 'DesktopNowPlaying',
          );
        }
        await settle();

        // 2. Turn random ON -> skin is picked, and next track changes it.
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
        await shot('random-track2');
        debugPrint('$_p random track2 skin=$skinOnTrack2');

        // 3. Turn random OFF, pick skinA manually -> next/previous keeps skinA.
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
        debugPrint('$_p random off stayed on $skinA');

        // 4. Turn random ON again, then remove skinB -> random turns OFF automatically.
        final enabledAgain = await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true);
        expect(enabledAgain, isTrue);
        await settle();
        expect(container.read(seekSkinRandomProvider), isTrue);

        await container.read(skinOpsProvider).remove(skinB);
        installedByRun.remove(skinB);
        await app.pumpUntil(
          () => !container.read(seekSkinRandomProvider),
          what: 'random mode automatically turned off when <2 skins remain',
        );
        await shot('after-removal-random-off');
        debugPrint('$_p removal down to 1 turned random off');
      } finally {
        if (container.read(isPlayingProvider)) await player.pause();
        if (!Platform.isAndroid) {
          container.read(nowPlayingPanelProvider.notifier).close();
        }
        await container.read(seekSkinRandomProvider.notifier).set(random0);
        await container
            .read(seekSkinBeforeRandomProvider.notifier)
            .set(beforeRandom0);
        await container
            .read(seekFallbackChoiceProvider.notifier)
            .set(fallback0);
        await container.read(seekStyleChoiceProvider.notifier).set(style0);
        for (final id in installedByRun.toList()) {
          await container.read(skinOpsProvider).remove(id);
        }
        await settle();
        debugPrint('$_p cleanup done');
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
