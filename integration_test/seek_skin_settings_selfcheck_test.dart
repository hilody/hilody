import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Navigator, Scrollable, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_sheet.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skins_page.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KFlatStyledSeekBar, KSeekStyleCard, SetupValueRow;
import 'package:integration_test/integration_test.dart';

import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINSETTINGS-CHECK';

/// Self-check of `SeekBarSkinsPage` (`/settings/appearance/seek-bar`) and
/// `SeekBarSkinSheet`:
/// 1. Installs two pushed skins (`neon.zip`, `cat.zip`) from `skinzips/`
///    (`cat.zip` uses a `flat` track so it is eligible as a ★ fallback).
/// 2. Opens `SeekBarSkinsPage`, verifies both skin cards appear in the unified
///    grid alongside the 7 built-in styles.
/// 3. Taps the Neon card to select it, taps again to open `SeekBarSkinSheet`,
///    switches colour source (`plugin` -> `mine`), verifies tuning persists in
///    `seekStyleTuningProvider`, and closes cleanly.
/// 4. Opens the ★ fallback picker UI (`showSeekBarSkinFallbackPicker`) from the
///    fallback row, selects `cat`, verifies `seekFallbackChoiceProvider` updates
///    and the `cat` card shows ★ without changing the chosen main style (`neon`).
/// Between 3 and 4 it installs the scene skin (`scene.zip`), opens its sheet
/// and verifies the pictures are drawn and nothing can be tuned.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/`. Run commands
/// from `hilody-community/`.
///
/// Linux:
/// ```bash
/// ART=$(../.claude/scripts/it-prepare.sh <ref> linux seek_skin_settings_selfcheck_test.dart)
/// SKIN_ZIPS=test/plugins/fixtures/skins/zips SHOT_DIR=<dir> ../.claude/scripts/it-run.sh "$ART"
/// ```
///
/// Android phone (`pm clear` + push BEFORE `it-run.sh`, NEVER pass `--clear`):
/// ```bash
/// adb -s <serial> shell pm clear io.github.hilody.hilody
/// adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_AUDIO
/// adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_IMAGES
/// adb -s <serial> shell mkdir -p /sdcard/Android/data/io.github.hilody.hilody/files/skinzips
/// adb -s <serial> push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
/// adb -s <serial> push test/plugins/fixtures/skins/scene.zip /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
/// ART=$(../.claude/scripts/it-prepare.sh <ref> android seek_skin_settings_selfcheck_test.dart)
/// ../.claude/scripts/it-run.sh "$ART"
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'seek bar settings page shows installed skins, tunes skin sheet, and sets ★ fallback via picker',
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
        requiredSlugs: const ['neon', 'cat'],
      );

      final style0 = container.read(seekStyleChoiceProvider);
      final fallback0 = container.read(seekFallbackChoiceProvider);
      final tuning0 = container.read(seekStyleTuningProvider);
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
        androidDirName: 'skinsettings-shots',
        fileName: 'skinsettings-$platform-$state',
      );

      try {
        final neonId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/neon.zip',
          installedByRun: installedByRun,
        );
        final catId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/cat.zip',
          installedByRun: installedByRun,
        );
        await app.pumpUntil(
          () {
            final byId = container
                .read(installedSkinSeekStylesProvider)
                .value
                ?.byId;
            return byId != null &&
                byId.containsKey(neonId) &&
                byId.containsKey(catId);
          },
          what: 'neon and cat visible in installedSkinSeekStylesProvider',
          listen: [installedSkinSeekStylesProvider],
        );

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

        final pageL10n = AppLocalizations.of(
          tester.element(find.byType(SeekBarSkinsPage)),
        );
        final (neonStyle, catStyle) = await withActiveProviders(
          container,
          [installedSkinSeekStylesProvider],
          () async {
            await app.pumpUntil(() {
              final byId = container
                  .read(installedSkinSeekStylesProvider)
                  .value
                  ?.byId;
              return byId != null &&
                  byId.containsKey(neonId) &&
                  byId.containsKey(catId);
            }, what: 'neon and cat ready on SeekBarSkinsPage');
            final byId = container
                .read(installedSkinSeekStylesProvider)
                .requireValue
                .byId;
            return (byId[neonId]!, byId[catId]!);
          },
        );
        expect(
          catStyle.canBeFallback,
          isTrue,
          reason: 'cat.zip (flat track) must be eligible as a ★ fallback skin',
        );

        final neonCard = find.byWidgetPredicate(
          (w) => w is KSeekStyleCard && w.title == neonStyle.name,
        );
        final catCard = find.byWidgetPredicate(
          (w) => w is KSeekStyleCard && w.title == catStyle.name,
        );
        await app.pumpUntil(
          () => neonCard.evaluate().isNotEmpty && catCard.evaluate().isNotEmpty,
          what: 'installed skin cards in SeekBarSkinsPage grid',
        );
        await shot('page-grid');

        // First tap selects Neon; second tap opens SeekBarSkinSheet.
        // ensureVisible left the card below the screen on the phone (text
        // scale 150): drag the page until the target's centre hit-tests.
        Future<void> reveal(Finder target) async {
          // The row scrolls sideways first.
          await tester.ensureVisible(target);
          await tester.pump();
          await tester.dragUntilVisible(
            target.hitTestable(),
            find
                .descendant(
                  of: find.byType(SeekBarSkinsPage),
                  matching: find.byType(Scrollable),
                )
                .first,
            const Offset(0, -200),
          );
          await settle();
        }

        await reveal(neonCard.first);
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

        // A scene skin: long press opens its sheet without choosing it.
        final sceneId = await installSkinZipOrFail(
          container,
          sceneSkinZip(zipDir),
          installedByRun: installedByRun,
        );
        final sceneName = await withActiveProviders(
          container,
          [installedSkinSeekStylesProvider],
          () async {
            await app.pumpUntil(
              () =>
                  container
                      .read(installedSkinSeekStylesProvider)
                      .value
                      ?.byId[sceneId] !=
                  null,
              what: 'scene skin listed',
            );
            return container
                .read(installedSkinSeekStylesProvider)
                .requireValue
                .byId[sceneId]!
                .name;
          },
        );
        await settle();
        final sceneCard = find.byWidgetPredicate(
          (w) => w is KSeekStyleCard && w.title == sceneName,
        );
        await reveal(sceneCard);
        await tester.longPress(sceneCard);
        await app.pumpUntil(
          () => sheet.evaluate().isNotEmpty,
          what: 'scene skin sheet opened',
        );
        await app.pumpUntil(
          () => find
              .descendant(of: sheet, matching: find.byType(KFlatStyledSeekBar))
              .evaluate()
              .any(
                (e) =>
                    (e.widget as KFlatStyledSeekBar).skin?.skin.scene != null,
              ),
          what: 'scene pictures in the sheet preview',
        );
        await settle();
        expect(
          find.descendant(
            of: sheet,
            matching: find.text(l10n.skinsSeekBarSceneNoTuning),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: sheet,
            matching: find.text(l10n.settingsSeekBarColourMine),
          ),
          findsNothing,
        );
        await shot('scene-sheet');
        await Navigator.of(sheet.evaluate().first).maybePop();
        await app.pumpUntil(
          () => sheet.evaluate().isEmpty,
          what: 'scene skin sheet closed',
        );
        await settle();

        // Pick ★ fallback = cat through the real fallback picker UI and verify
        // main style stays Neon.
        final fallbackRow = find.ancestor(
          of: find.text(pageL10n.settingsSeekBarFallbackRowTitle),
          matching: find.byType(SetupValueRow),
        );
        expect(fallbackRow, findsOneWidget);
        await reveal(fallbackRow.first);
        await tester.tap(fallbackRow.first);

        final pickerTitle = find.text(
          pageL10n.settingsSeekBarFallbackPickerTitle,
        );
        await app.pumpUntil(
          () => pickerTitle.evaluate().isNotEmpty,
          what: '★ fallback picker sheet opened',
        );
        await settle();

        final catOption = find.text(catStyle.name).last;
        await tester.ensureVisible(catOption);
        await tester.tap(catOption);
        await app.pumpUntil(
          () =>
              pickerTitle.evaluate().isEmpty &&
              container.read(seekFallbackChoiceProvider) == SkinFallback(catId),
          what: '★ fallback set to cat via picker and picker closed',
        );
        await settle();

        expect(container.read(seekFallbackChoiceProvider), SkinFallback(catId));
        expect(container.read(seekStyleChoiceProvider), SkinSeekStyle(neonId));
        await tester.ensureVisible(catCard.first);
        expect(
          tester.widget<KSeekStyleCard>(catCard.first).fallback,
          isTrue,
          reason: 'cat card must show ★ fallback mark',
        );
        await shot('star-on-cat');
        debugPrint('$_p ★ fallback picked as cat without changing main Neon');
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
            () => container.read(seekSkinRandomProvider.notifier).set(random0),
            () => container
                .read(seekSkinBeforeRandomProvider.notifier)
                .set(beforeRandom0),
            () => container
                .read(seekFallbackChoiceProvider.notifier)
                .set(fallback0),
            () => container.read(seekStyleChoiceProvider.notifier).set(style0),
            () => container.read(seekStyleTuningProvider.notifier).set(tuning0),
            settle,
          ],
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
