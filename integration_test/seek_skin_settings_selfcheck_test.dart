import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Navigator, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_sheet.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skins_page.dart';
import 'package:hilody_ui/hilody_ui.dart' show KSeekStyleCard;
import 'package:integration_test/integration_test.dart';

import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINSETTINGS-CHECK';

/// Self-check of `SeekBarSkinsPage` (`/settings/appearance/seek-bar`) and
/// `SeekBarSkinSheet`:
/// 1. Installs two pushed skins (`neon.zip`, `firefly.zip`) from `skinzips/`.
/// 2. Opens `SeekBarSkinsPage`, verifies both skin cards appear in the unified
///    grid alongside the 7 built-in styles.
/// 3. Taps the Neon card to select it, taps again to open `SeekBarSkinSheet`,
///    switches colour source (`plugin` -> `mine`), verifies tuning persists in
///    `seekStyleTuningProvider`, and closes cleanly.
/// 4. Sets an eligible skin (`firefly`) as ★ fallback without changing the
///    chosen main style (`neon`).
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`.
/// - Linux: `SKIN_ZIPS=<path/to/test/plugins/fixtures/skins/zips>`
/// - Android: `adb push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/`
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_skin_settings_selfcheck_test.dart
/// SKIN_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh [--clear] <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'seek bar settings page shows installed skins, tunes skin sheet, and sets ★ fallback',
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
      final zipDir = await resolveSkinZipDir(
        tester,
        requiredSlugs: const ['neon', 'firefly'],
      );

      final style0 = container.read(seekStyleChoiceProvider);
      final fallback0 = container.read(seekFallbackChoiceProvider);
      final tuning0 = container.read(seekStyleTuningProvider);
      final random0 = container.read(seekSkinRandomProvider);
      final installedByRun = <String>{};

      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      Future<void> shot(String state) => captureSelfcheckShot(
        tester,
        prefix: _p,
        androidDirName: 'skinsettings-shots',
        fileName: 'skinsettings-$platform-$state',
      );

      try {
        final neonId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/neon.zip',
          installedByRun: installedByRun,
        );
        final fireflyId = await installSkinZipOrFail(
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
              byId.containsKey(neonId) &&
              byId.containsKey(fireflyId);
        }, what: 'neon and firefly visible in installedSkinSeekStylesProvider');

        await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(false);
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(const BuiltinSeekStyle(SeekBarStyle.bars));

        container.read(routerProvider).go(SettingsPaths.seekBar);
        await app.pumpUntil(
          () => find.byType(SeekBarSkinsPage).evaluate().isNotEmpty,
          what: 'SeekBarSkinsPage',
        );
        await settle();

        final neonStyle = container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[neonId]!;
        final fireflyStyle = container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[fireflyId]!;

        final neonCard = find.byWidgetPredicate(
          (w) => w is KSeekStyleCard && w.title == neonStyle.name,
        );
        final fireflyCard = find.byWidgetPredicate(
          (w) => w is KSeekStyleCard && w.title == fireflyStyle.name,
        );
        await app.pumpUntil(
          () =>
              neonCard.evaluate().isNotEmpty &&
              fireflyCard.evaluate().isNotEmpty,
          what: 'installed skin cards in SeekBarSkinsPage grid',
        );
        await shot('page-grid');

        // First tap selects Neon; second tap opens SeekBarSkinSheet.
        await tester.ensureVisible(neonCard.first);
        await tester.tap(neonCard.first);
        await app.pumpUntil(
          () =>
              container.read(seekStyleChoiceProvider) == SkinSeekStyle(neonId),
          what: 'Neon skin selected on first tap',
        );
        await settle();

        await tester.tap(neonCard.first);
        final sheet = find.byType(SeekBarSkinSheet);
        await app.pumpUntil(
          () => sheet.evaluate().isNotEmpty,
          what: 'SeekBarSkinSheet opened on second tap',
        );
        await settle();
        await shot('skin-sheet');

        // Switch colour source from own colours -> mine via the sheet.
        final l10n = AppLocalizations.of(tester.element(sheet));
        final mineLabel = find.descendant(
          of: sheet,
          matching: find.text(l10n.settingsSeekBarColourMine),
        );
        expect(
          mineLabel,
          findsOneWidget,
          reason: 'Neon has own colours so Colour source control must appear',
        );
        await tester.ensureVisible(mineLabel);
        await tester.tap(mineLabel);
        await app.pumpUntil(
          () =>
              container
                  .read(seekStyleTuningProvider)
                  .entryOf('skin:$neonId')?['colour'] ==
              'mine',
          what: 'skin tuning colour=mine persisted',
        );
        debugPrint('$_p tuned skin:$neonId colour=mine');

        // Close sheet.
        await Navigator.of(sheet.evaluate().first).maybePop();
        await app.pumpUntil(
          () => sheet.evaluate().isEmpty,
          what: 'SeekBarSkinSheet closed',
        );
        await settle();

        // Set ★ fallback to firefly and verify main style stays Neon.
        await container
            .read(seekFallbackChoiceProvider.notifier)
            .set(SkinFallback(fireflyId));
        await settle();
        expect(
          container.read(seekFallbackChoiceProvider),
          SkinFallback(fireflyId),
        );
        expect(container.read(seekStyleChoiceProvider), SkinSeekStyle(neonId));
        expect(
          tester.widget<KSeekStyleCard>(fireflyCard.first).fallback,
          isTrue,
          reason: 'firefly card must show ★ fallback mark',
        );
        await shot('star-on-firefly');
        debugPrint('$_p ★ fallback set to firefly without changing main Neon');
      } finally {
        await container.read(seekSkinRandomProvider.notifier).set(random0);
        await container
            .read(seekFallbackChoiceProvider.notifier)
            .set(fallback0);
        await container.read(seekStyleChoiceProvider.notifier).set(style0);
        await container.read(seekStyleTuningProvider.notifier).set(tuning0);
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
