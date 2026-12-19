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
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart' show KLottieThumb, KSeekSkinLayer;
import 'package:integration_test/integration_test.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINLOTTIE-CHECK';

/// Self-check of Lottie-thumb seek bar skin rendering (`vinyl.zip`) in Now
/// Playing: installs the `vinyl` skin from `skinzips/`, selects it, verifies
/// `KSeekSkinLayer` + `KLottieThumb` decode and mount without decode failures,
/// checks both normal and reduced-motion states, and cleans up only what this
/// run installed.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`.
/// - Linux: `SKIN_ZIPS=<path/to/test/plugins/fixtures/skins/zips>`
/// - Android: `adb push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/`
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_lottie_selfcheck_test.dart
/// SKIN_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh [--clear] <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Lottie skin (vinyl) installs, decodes, and renders in Now Playing',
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
      final motion0 = container.read(appMotionProvider);
      final installedByRun = <String>{};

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

        final layer = find.descendant(
          of: page,
          matching: find.byType(KSeekSkinLayer),
        );
        final thumb = find.descendant(
          of: page,
          matching: find.byType(KLottieThumb),
        );
        await app.pumpUntil(
          () => layer.evaluate().isNotEmpty && thumb.evaluate().isNotEmpty,
          what: 'KSeekSkinLayer and KLottieThumb rendered for vinyl skin',
        );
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
        expect(tester.getSize(thumb.first).width, greaterThan(0));
        expect(tester.getSize(thumb.first).height, greaterThan(0));
        await shot('vinyl-normal');
        debugPrint('$_p vinyl rendered with KLottieThumb');

        // Reduced motion freezes Lottie cleanly without errors.
        await container.read(appMotionProvider.notifier).set(false);
        await settle();
        expect(thumb, findsOneWidget);
        await shot('vinyl-reduced-motion');
      } finally {
        if (container.read(isPlayingProvider)) await player.pause();
        if (!Platform.isAndroid) {
          container.read(nowPlayingPanelProvider.notifier).close();
        }
        await container.read(appMotionProvider.notifier).set(motion0);
        await container.read(seekSkinRandomProvider.notifier).set(random0);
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
