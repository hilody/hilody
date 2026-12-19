import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_filter.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/plugins/repos/repositories_page.dart';
import 'package:hilody/src/screens/skins/common/hilody_skin_suggestion_row.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_page.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/store/skin_store_card.dart';
import 'package:hilody/src/screens/skins/store/skin_store_page.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KDestructiveButton, KPreviewSplitLayout;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINSTORE-CHECK';

/// Self-check of Cửa hàng skin (Skin Store) and Xem thử (Skin Preview):
/// 1. Adds the official Hilody skins repository via the Repositories page
///    suggestion row (network; or when `SKIN_OFFLINE=1` is set, installs a
///    pushed zip from `skinzips/` offline).
/// 2. Serves two real versions (v1 and v2) of a fixture skin (`neon.zip`) from
///    a loopback skin repository, opens Xem thử on mobile and (on Linux)
///    desktop split layouts, installs via "Cài và dùng", verifies v1→v2 update
///    in place.
/// 3. Installs a second fixture skin (`firefly.zip`), enables random mode,
///    verifies "Dùng" in Xem thử selects a skin and turns random off.
/// 4. Re-enables random mode with 2 skins, triggers removal via the UI, asserts
///    the confirmation dialog warns that random mode will turn off, confirms
///    removal, and verifies random turns off.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/` (built in
/// `hilody-skins` via `python3 tools/build.py`).
/// - Linux: pass `SKIN_ZIPS=<path/to/test/plugins/fixtures/skins/zips>`
/// - Android: push before running:
///   `adb push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/`
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> skin_store_selfcheck_test.dart
/// SKIN_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh [--clear] <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'skin store: repo suggestion, preview, install, update, use, remove warning',
    (tester) async {
      final platform = Platform.isAndroid ? 'android' : 'linux';
      final offline = Platform.environment['SKIN_OFFLINE'] == '1';
      if (!Platform.isAndroid) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1400, 900);
        addTearDown(tester.view.reset);
      }

      final picker = SkinSelfcheckFilePicker();
      final app = await startHilody(
        tester,
        overrides: [documentPickerProvider.overrideWithValue(picker)],
      );
      final container = app.container;
      final zipDir = await resolveSkinZipDir(
        tester,
        requiredSlugs: const ['neon', 'firefly', 'cat'],
      );

      final style0 = container.read(seekStyleChoiceProvider);
      final fallback0 = container.read(seekFallbackChoiceProvider);
      final random0 = container.read(seekSkinRandomProvider);
      final beforeRandom0 = container.read(seekSkinBeforeRandomProvider);

      final installedByRun = <String>{};
      final addedRepoIds = <int>{};
      LocalSkinRepoServer? server;

      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      Future<void> shot(String state) => captureSelfcheckShot(
        tester,
        prefix: _p,
        androidDirName: 'skinstore-shots',
        fileName: 'skinstore-$platform-$state',
      );

      try {
        // 1. Official Hilody skins repo via suggestion row (online) or pushed zip
        //    from skinzips/ (explicit offline mode).
        if (!offline) {
          await app.pumpUntil(
            () => container.read(repoViewsProvider).hasValue,
            what: 'repoViewsProvider settled',
          );
          final reposBefore = container.read(repoViewsProvider).requireValue;
          if (reposBefore.isEmpty) {
            container.read(routerProvider).go(SkinPaths.repositories);
            await app.pumpUntil(
              () => find.byType(RepositoriesPage).evaluate().isNotEmpty,
              what: 'RepositoriesPage (fromSkins)',
            );
            await settle();
            final suggestion = find.byType(HilodySkinSuggestionRow);
            expect(
              suggestion,
              findsOneWidget,
              reason:
                  'empty RepositoriesPage from skins must show suggestion row',
            );
            await shot('repo-suggestion');
            await tester.tap(suggestion);
            await app.pumpUntil(() {
              final views = container.read(repoViewsProvider).value;
              return views != null &&
                  views.any(
                    (r) => isHilodySkinRepo(r.url) && r.errorKind == null,
                  );
            }, what: 'Hilody skins repo added via suggestion row');
            final added = container
                .read(repoViewsProvider)
                .requireValue
                .firstWhere((r) => isHilodySkinRepo(r.url));
            addedRepoIds.add(added.id);
            debugPrint('$_p added official Hilody skins repo id=${added.id}');
          } else {
            final hasHilody = reposBefore.any((r) => isHilodySkinRepo(r.url));
            if (!hasHilody) {
              final res = await container
                  .read(storeOpsProvider)
                  .add(hilodySkinsRepoUrl);
              switch (res) {
                case RepoAdded(:final repoId):
                  addedRepoIds.add(repoId);
                case RepoAddFailed(:final error):
                  throw TestFailure(
                    'Adding Hilody skins repo failed: $error '
                    '(set SKIN_OFFLINE=1 for offline runs)',
                  );
              }
            }
            debugPrint('$_p official Hilody skins repo ready');
          }
        } else {
          debugPrint('$_p offline mode: installing pushed zip cat.zip');
          final offlineId = await installSkinZipOrFail(
            container,
            '${zipDir.path}/cat.zip',
            installedByRun: installedByRun,
          );
          expect(offlineId, isNotEmpty);
          await container.read(skinOpsProvider).remove(offlineId);
          installedByRun.remove(offlineId);
        }

        // 2. Start loopback skin repo with v1 of a unique selfcheck skin built
        //    from pushed neon.zip so install + v1->v2 update are deterministic.
        final neonBytes = File('${zipDir.path}/neon.zip').readAsBytesSync();
        const testSkinSlug = 'selfcheck-neon';
        final v1Zip = repackSkinZip(
          neonBytes,
          version: 1,
          id: testSkinSlug,
          name: 'Selfcheck Neon',
        );
        final v2Zip = repackSkinZip(
          neonBytes,
          version: 2,
          id: testSkinSlug,
          name: 'Selfcheck Neon',
        );

        server = await LocalSkinRepoServer.start();
        server.publishSkin(skinId: testSkinSlug, version: 1, zipBytes: v1Zip);
        final localAdd = await container
            .read(storeOpsProvider)
            .add(server.catalogUrl);
        final localRepoId = switch (localAdd) {
          RepoAdded(:final repoId) => repoId,
          RepoAddFailed(:final error) => throw TestFailure(
            'Adding local selfcheck skin repo failed: $error',
          ),
        };
        addedRepoIds.add(localRepoId);
        final repoSkinId = repoSkinInstallId(server.catalogUrl, testSkinSlug);

        // Ensure clean profile before installing.
        final existingBefore = await container.read(
          installedSkinRowsProvider.future,
        );
        if (existingBefore.any((s) => s.installId == repoSkinId)) {
          throw TestFailure('Profile already has $repoSkinId; run --clear');
        }

        // Open Cửa hàng skin and wait for our card to appear.
        container.read(routerProvider).go(SkinPaths.store);
        await app.pumpUntil(
          () => find.byType(SkinStorePage).evaluate().isNotEmpty,
          what: 'SkinStorePage',
        );
        final cardFinder = find.byWidgetPredicate(
          (w) => w is SkinStoreCard && w.item.installId == repoSkinId,
        );
        await app.pumpUntil(
          () => cardFinder.evaluate().isNotEmpty,
          what: 'Selfcheck Neon card in SkinStorePage',
        );
        await settle();
        await shot('store-v1');

        // Open Xem thử from the card.
        await tester.ensureVisible(cardFinder.first);
        await tester.tap(cardFinder.first);
        await app.pumpUntil(
          () => find.byType(SkinPreviewPage).evaluate().isNotEmpty,
          what: 'SkinPreviewPage',
        );
        await settle();
        final previewL10n = AppLocalizations.of(
          tester.element(find.byType(SkinPreviewPage)),
        );
        final installAndUseBtn = find.widgetWithText(
          FilledButton,
          previewL10n.skinsPreviewInstallAndUse,
        );
        await app.pumpUntil(
          () =>
              installAndUseBtn.evaluate().isNotEmpty &&
              tester.widget<FilledButton>(installAndUseBtn).onPressed != null,
          what: '"Cài và dùng" enabled in Xem thử',
        );

        // Verify desktop split layout + mobile layout when width is configurable.
        expect(find.byType(KPreviewSplitLayout), findsOneWidget);
        await shot('preview-initial');
        if (!Platform.isAndroid) {
          tester.view.physicalSize = const Size(400, 820);
          await settle();
          expect(find.byType(KPreviewSplitLayout), findsOneWidget);
          await shot('preview-mobile');
          tester.view.physicalSize = const Size(1400, 900);
          await settle();
        }

        // Tap "Cài và dùng": installs v1 and selects it as active style.
        await tester.tap(installAndUseBtn);
        await app.pumpUntil(() {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          return installed != null && installed.byId.containsKey(repoSkinId);
        }, what: 'Selfcheck Neon v1 installed');
        installedByRun.add(repoSkinId);
        await app.pumpUntil(
          () =>
              container.read(seekStyleChoiceProvider) ==
              SkinSeekStyle(repoSkinId),
          what: 'Selfcheck Neon selected by Cài và dùng',
        );
        expect(
          container
              .read(installedSkinSeekStylesProvider)
              .requireValue
              .byId[repoSkinId]!
              .version,
          1,
        );
        debugPrint('$_p installed v1 and selected $repoSkinId');

        // 3. Publish v2 on the loopback server, refresh, and update in place.
        server.publishSkin(skinId: testSkinSlug, version: 2, zipBytes: v2Zip);
        final refreshRes = await container
            .read(storeOpsProvider)
            .refresh(localRepoId);
        expect(refreshRes?.error, isNull, reason: 'local repo refresh failed');

        await app.pumpUntil(() {
          final view = container.read(skinStoreViewProvider).value;
          return view != null &&
              view.updates.any((i) => i.installId == repoSkinId);
        }, what: 'v2 shown in Cập nhật');

        final updateBtn = find.widgetWithText(
          FilledButton,
          previewL10n.skinsPreviewUpdateTo(2),
        );
        await app.pumpUntil(
          () => updateBtn.evaluate().isNotEmpty,
          what: 'Update to v2 button in Xem thử',
        );
        await tester.tap(updateBtn);
        await app.pumpUntil(() {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          return installed?.byId[repoSkinId]?.version == 2;
        }, what: 'Selfcheck Neon updated to v2');
        debugPrint('$_p updated $repoSkinId to v2');

        // 4. Install second skin from pushed zip (`firefly.zip`), enable random,
        //    then tap "Dùng" in Xem thử and verify random turns off.
        final fireflyId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/firefly.zip',
          installedByRun: installedByRun,
        );
        await app.pumpUntil(() {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          return installed != null && installed.byId.containsKey(fireflyId);
        }, what: 'firefly skin visible in installed styles');

        final enabled1 = await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true);
        expect(enabled1, isTrue, reason: 'enabling random with 2 skins failed');
        await settle();
        expect(container.read(seekSkinRandomProvider), isTrue);

        final useBtn = find.widgetWithText(
          FilledButton,
          previewL10n.skinsPreviewUse,
        );
        await app.pumpUntil(
          () => useBtn.evaluate().isNotEmpty,
          what: '"Dùng" button shown in Xem thử while random is active',
        );
        await tester.tap(useBtn);
        await app.pumpUntil(
          () =>
              !container.read(seekSkinRandomProvider) &&
              container.read(seekStyleChoiceProvider) ==
                  SkinSeekStyle(repoSkinId),
          what: '"Dùng" selects skin and turns random off',
        );
        debugPrint('$_p Dùng turned random off and selected $repoSkinId');

        // 5. Re-enable random with 2 skins, go back to Store, tap Remove on
        //    firefly, verify random-off warning in confirm dialog, confirm, and
        //    assert firefly is removed and random is now off.
        final enabled2 = await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true);
        expect(enabled2, isTrue);
        await settle();

        container.read(routerProvider).go(SkinPaths.store);
        await app.pumpUntil(
          () => find.byType(SkinStorePage).evaluate().isNotEmpty,
          what: 'return to SkinStorePage',
        );
        await settle();
        final storeL10n = AppLocalizations.of(
          tester.element(find.byType(SkinStorePage)),
        );
        final fireflyCard = find.byWidgetPredicate(
          (w) => w is SkinStoreCard && w.item.installId == fireflyId,
        );
        await app.pumpUntil(
          () => fireflyCard.evaluate().isNotEmpty,
          what: 'firefly card in SkinStorePage',
        );
        await tester.ensureVisible(fireflyCard.first);
        final fireflyName = container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[fireflyId]!
            .name;
        final removeAction = find.descendant(
          of: fireflyCard.first,
          matching: find.byTooltip(
            storeL10n.skinsCardRemoveTooltip(fireflyName),
          ),
        );
        expect(removeAction, findsOneWidget);
        await tester.tap(removeAction);
        await settle();

        // Confirm dialog must include the random-will-turn-off warning.
        expect(
          find.textContaining(storeL10n.skinsRemoveRandomOff),
          findsOneWidget,
          reason: 'removal dialog must warn that random mode will turn off',
        );
        await shot('remove-random-warning');

        await tester.tap(find.byType(KDestructiveButton));
        await app.pumpUntil(() {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          return installed != null &&
              !installed.byId.containsKey(fireflyId) &&
              !container.read(seekSkinRandomProvider);
        }, what: 'firefly removed and random turned off');
        installedByRun.remove(fireflyId);
        debugPrint('$_p removed $fireflyId and random turned off');
      } finally {
        await server?.close();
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
        for (final repoId in addedRepoIds.toList()) {
          await container.read(storeOpsProvider).remove(repoId);
        }
        await settle();
        debugPrint('$_p cleanup done');
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
