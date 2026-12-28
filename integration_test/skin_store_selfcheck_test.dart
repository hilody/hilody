import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Size, ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/style/scene_layer.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart'
    show hilodySkinsRepoUrl, isHilodySkinRepo;
import 'package:hilody/src/plugins/state/skins/skin_store_filter.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/plugins/repos/repositories_page.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_page.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_panel.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_stage_area.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/store/skin_store_card.dart';
import 'package:hilody/src/screens/skins/store/skin_store_page.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KDestructiveButton, KPreviewSplitLayout;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, TextField, Tooltip;

import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart';

const _p = 'SKINSTORE-CHECK';

/// Self-check of Cửa hàng skin (Skin Store) and Xem thử (Skin Preview):
/// 1. Online mode (requires an empty repository list): adds the official Hilody
///    skins repository via the Repositories page suggestion row. Offline mode
///    (`SKIN_OFFLINE=1` env var on Linux, or `skinzips/OFFLINE` marker file on
///    Android/Linux): installs and removes `cat.zip` offline. Asserts which
///    mode ran.
/// 2. Serves two real versions (v1 and v2) of a fixture skin (`neon.zip`) from
///    a loopback skin repository, filters by name in the store search field so
///    lazy grids build the card, opens Xem thử, asserts preview stage/panel
///    geometry (desktop side-by-side split vs mobile vertical stack), installs
///    via "Cài và dùng", and verifies v1→v2 update in place.
/// 3. Installs a second fixture skin (`firefly.zip`), switches active choice
///    away from `Selfcheck Neon`, enables random mode, verifies "Dùng" in Xem
///    thử selects `Selfcheck Neon` and turns random off.
/// 4. Re-enables random mode with 2 skins, clears store search and searches for
///    `firefly`, triggers removal via the UI, asserts the confirmation dialog
///    warns that random mode will turn off, confirms removal, and verifies
///    `firefly` disappears and random turns off.
///
/// Fixture zips come from `test/plugins/fixtures/skins/zips/` (built in
/// `hilody-skins` via `python3 tools/build.py`). Run commands from
/// `hilody-community/`.
///
/// Linux:
/// ```bash
/// ART=$(../.claude/scripts/it-prepare.sh <ref> linux skin_store_selfcheck_test.dart)
/// SKIN_ZIPS=test/plugins/fixtures/skins/zips SHOT_DIR=<dir> ../.claude/scripts/it-run.sh "$ART"
/// # Offline mode on Linux: add SKIN_OFFLINE=1
/// ```
///
/// Android phone (`pm clear` + push BEFORE `it-run.sh`, NEVER pass `--clear`):
/// ```bash
/// adb -s <serial> shell pm clear io.github.hilody.hilody
/// adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_AUDIO
/// adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_IMAGES
/// adb -s <serial> shell mkdir -p /sdcard/Android/data/io.github.hilody.hilody/files/skinzips
/// adb -s <serial> push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
/// # Optional offline mode on Android:
/// # adb -s <serial> shell touch /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/OFFLINE
/// ART=$(../.claude/scripts/it-prepare.sh <ref> android skin_store_selfcheck_test.dart)
/// ../.claude/scripts/it-run.sh "$ART"
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('skin store: repo suggestion, preview, install, update, use, remove warning', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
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
    final offline = resolveSkinOfflineMode(zipDir);

    final style0 = container.read(seekStyleChoiceProvider);
    final fallback0 = container.read(seekFallbackChoiceProvider);
    final random0 = container.read(seekSkinRandomProvider);
    final beforeRandom0 = container.read(seekSkinBeforeRandomProvider);

    final installedByRun = <String>{};
    final addedRepoIds = <int>{};
    LocalSkinRepoServer? server;
    Object? primaryError;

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

    Future<void> setStoreSearch(String query) async {
      final field = find.descendant(
        of: find.byType(SkinStorePage),
        matching: find.byType(TextField),
      );
      await app.pumpUntil(
        () => field.evaluate().isNotEmpty,
        what: 'SkinStorePage search TextField',
      );
      // Tap first: after a round trip to Xem thử the field has lost its text
      // input connection and enterText alone changes nothing.
      await tester.tap(field.first);
      await tester.pump();
      await tester.enterText(field.first, query);
      await app.pumpUntil(
        () => container.read(skinStoreFilterProvider).query == query,
        what: 'skinStoreFilterProvider query == "$query"',
      );
      await settle();
    }

    void assertPreviewGeometry({required bool expectDesktop}) {
      expect(find.byType(KPreviewSplitLayout), findsOneWidget);
      final stage = find.byType(SkinPreviewStageArea);
      final panel = find.byType(SkinPreviewPanel);
      expect(stage, findsOneWidget);
      expect(panel, findsOneWidget);
      final stageRect = tester.getRect(stage);
      final panelRect = tester.getRect(panel);
      if (expectDesktop) {
        expect(
          stageRect.right,
          lessThanOrEqualTo(panelRect.left + 1),
          reason:
              'desktop split layout must place stage ($stageRect) left of panel ($panelRect)',
        );
        expect(
          (stageRect.top - panelRect.top).abs(),
          lessThan(4),
          reason:
              'desktop split layout stage ($stageRect) and panel ($panelRect) must align at top',
        );
      } else {
        expect(
          stageRect.bottom,
          lessThanOrEqualTo(panelRect.top + 1),
          reason:
              'mobile layout must stack stage ($stageRect) above panel ($panelRect)',
        );
        expect(
          (stageRect.left - panelRect.left).abs(),
          lessThan(4),
          reason:
              'mobile stacked layout stage ($stageRect) and panel ($panelRect) must align at left',
        );
      }
    }

    try {
      // 1. Official Hilody skins repo via suggestion row (online, empty repo
      //    list required) or pushed zip from skinzips/ (explicit offline mode).
      String? ranMode;
      if (!offline) {
        final reposBefore = await withActiveProviders(
          container,
          [repoViewsProvider],
          () async {
            await app.pumpUntil(
              () => container.read(repoViewsProvider).hasValue,
              what: 'repoViewsProvider settled',
            );
            return container.read(repoViewsProvider).requireValue;
          },
        );
        if (reposBefore.isNotEmpty) {
          throw TestFailure(
            'Online skin store UI check requires an empty repository list '
            '(found ${reposBefore.length} existing repo(s)). '
            'Clear app data first (Android: `pm clear io.github.hilody.hilody` '
            'before pushing skinzips/ and run it-run.sh without --clear; '
            'Linux: fresh XDG), or run offline via SKIN_OFFLINE=1 / skinzips/$skinOfflineMarkerName.',
          );
        }
        container.read(routerProvider).go(SkinPaths.repositories);
        await app.pumpUntil(
          () => find.byType(RepositoriesPage).evaluate().isNotEmpty,
          what: 'RepositoriesPage from skins',
        );
        await settle();
        final suggestion = find.byKey(const ValueKey(hilodySkinsRepoUrl));
        await app.pumpUntil(
          () => suggestion.evaluate().isNotEmpty,
          what: 'the Hilody skin suggestion on RepositoriesPage',
        );
        await tester.ensureVisible(suggestion);
        await settle();
        await shot('repo-suggestion');
        await tester.tap(suggestion);
        final added = await withActiveProviders(
          container,
          [repoViewsProvider],
          () async {
            await app.pumpUntil(() {
              final views = container.read(repoViewsProvider).value;
              return views != null &&
                  views.any(
                    (r) => isHilodySkinRepo(r.url) && r.errorKind == null,
                  );
            }, what: 'Hilody skins repo added via suggestion row');
            return container
                .read(repoViewsProvider)
                .requireValue
                .firstWhere((r) => isHilodySkinRepo(r.url));
          },
        );
        addedRepoIds.add(added.id);
        ranMode = 'online';
        debugPrint('$_p added official Hilody skins repo id=${added.id}');
      } else {
        debugPrint('$_p offline mode: installing pushed zip cat.zip');
        final offlineId = await installSkinZipOrFail(
          container,
          '${zipDir.path}/cat.zip',
          installedByRun: installedByRun,
        );
        expect(offlineId, isNotEmpty);
        await removeSkinOrFail(
          container,
          offlineId,
          installedByRun: installedByRun,
          pumpUntil: app.pumpUntil,
        );
        ranMode = 'offline';
      }
      expect(
        ranMode,
        offline ? 'offline' : 'online',
        reason: 'selfcheck must verify which repo/offline mode ran',
      );
      debugPrint('$_p mode=$ranMode');

      // 2. Start loopback skin repo with v1 of a unique selfcheck skin built
      //    from pushed neon.zip so install + v1->v2 update are deterministic.
      final neonBytes = File('${zipDir.path}/neon.zip').readAsBytesSync();
      const testSkinSlug = 'selfcheck-neon';
      const testSkinName = 'Selfcheck Neon';
      final v1Zip = repackSkinZip(
        neonBytes,
        version: 1,
        id: testSkinSlug,
        name: testSkinName,
      );
      final v2Zip = repackSkinZip(
        neonBytes,
        version: 2,
        id: testSkinSlug,
        name: testSkinName,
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
      final existingBefore = await withActiveProviders(container, [
        installedSkinRowsProvider,
      ], () => container.read(installedSkinRowsProvider.future));
      if (existingBefore.any((s) => s.installId == repoSkinId)) {
        throw TestFailure(
          'Profile already has $repoSkinId; clear app data before pushing '
          'skinzips/ and run it-run.sh without --clear.',
        );
      }

      // Open Cửa hàng skin, wait for model entry, filter by fixture name so
      // the lazy grid builds the card even behind the full official catalog.
      container.read(routerProvider).go(SkinPaths.store);
      await app.pumpUntil(
        () => find.byType(SkinStorePage).evaluate().isNotEmpty,
        what: 'SkinStorePage',
      );
      await app.pumpUntil(
        () {
          final items = container.read(skinStoreItemsProvider).value;
          return items != null && items.any((i) => i.installId == repoSkinId);
        },
        what: 'Selfcheck Neon entry in skinStoreItemsProvider',
        listen: [skinStoreItemsProvider],
      );
      await setStoreSearch(testSkinName);

      final cardFinder = find.byWidgetPredicate(
        (w) => w is SkinStoreCard && w.item.installId == repoSkinId,
      );
      await app.pumpUntil(
        () => cardFinder.evaluate().isNotEmpty,
        what: 'Selfcheck Neon card built after search',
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

      // Verify preview stage/panel geometry for desktop split vs mobile stack.
      if (Platform.isAndroid) {
        assertPreviewGeometry(expectDesktop: false);
        await shot('preview-initial');
      } else {
        assertPreviewGeometry(expectDesktop: true);
        await shot('preview-initial');
        tester.view.physicalSize = const Size(400, 820);
        await settle();
        assertPreviewGeometry(expectDesktop: false);
        await shot('preview-mobile');
        tester.view.physicalSize = const Size(1400, 900);
        await settle();
        assertPreviewGeometry(expectDesktop: true);
      }

      // Tap "Cài và dùng": installs v1 and selects it as active style.
      await tester.tap(installAndUseBtn);
      final installedV1Version = await withActiveProviders(
        container,
        [installedSkinSeekStylesProvider],
        () async {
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
          return container
              .read(installedSkinSeekStylesProvider)
              .requireValue
              .byId[repoSkinId]!
              .version;
        },
      );
      expect(installedV1Version, 1);
      debugPrint('$_p installed v1 and selected $repoSkinId');

      // 3. Publish v2 on the loopback server, refresh, and update in place.
      server.publishSkin(skinId: testSkinSlug, version: 2, zipBytes: v2Zip);
      final refreshRes = await container
          .read(storeOpsProvider)
          .refresh(localRepoId);
      expect(refreshRes?.error, isNull, reason: 'local repo refresh failed');

      await app.pumpUntil(
        () {
          final view = container.read(skinStoreViewProvider).value;
          return view != null &&
              view.updates.any((i) => i.installId == repoSkinId);
        },
        what: 'v2 shown in Cập nhật',
        listen: [skinStoreViewProvider],
      );

      final updateBtn = find.widgetWithText(
        FilledButton,
        previewL10n.skinsPreviewUpdateTo(2),
      );
      await app.pumpUntil(
        () => updateBtn.evaluate().isNotEmpty,
        what: 'Update to v2 button in Xem thử',
      );
      // The "Cài và dùng" snack bar covers the button's centre on a phone
      // until it times out; tap only once the button really hit-tests.
      await app.pumpUntil(
        () => updateBtn.hitTestable().evaluate().isNotEmpty,
        what: 'Update to v2 button not covered',
      );
      await tester.tap(updateBtn);
      await app.pumpUntil(
        () {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          return installed?.byId[repoSkinId]?.version == 2;
        },
        what: 'Selfcheck Neon updated to v2',
        listen: [installedSkinSeekStylesProvider],
      );
      debugPrint('$_p updated $repoSkinId to v2');

      // 4. Install second skin from pushed zip (`firefly.zip`), switch away
      //    from `repoSkinId` so "Dùng" genuinely changes the active choice,
      //    enable random, then tap "Dùng" in Xem thử and verify selection +
      //    random off.
      final fireflyId = await installSkinZipOrFail(
        container,
        '${zipDir.path}/firefly.zip',
        installedByRun: installedByRun,
      );
      await app.pumpUntil(
        () {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          return installed != null && installed.byId.containsKey(fireflyId);
        },
        what: 'firefly skin visible in installed styles',
        listen: [installedSkinSeekStylesProvider],
      );

      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));
      expect(
        container.read(seekStyleChoiceProvider),
        isNot(SkinSeekStyle(repoSkinId)),
        reason: '"Dùng" check must start with repoSkinId not selected',
      );

      final enabled1 = await container
          .read(seekRandomStateProvider.notifier)
          .setEnabled(true);
      expect(enabled1, isTrue, reason: 'enabling random with 2 skins failed');
      await settle();
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(
        container.read(seekStyleChoiceProvider),
        isNot(SkinSeekStyle(repoSkinId)),
      );

      final useBtn = find.widgetWithText(
        FilledButton,
        previewL10n.skinsPreviewUse,
      );
      await app.pumpUntil(
        () => useBtn.evaluate().isNotEmpty,
        what: '"Dùng" button shown in Xem thử while random is active',
      );
      await app.pumpUntil(
        () => useBtn.hitTestable().evaluate().isNotEmpty,
        what: '"Dùng" button not covered',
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

      // 5. Re-enable random with 2 skins, go back to Store, clear search and
      //    filter to firefly, tap Remove, verify random-off warning, confirm,
      //    and assert firefly disappears and random is off.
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
      final fireflyName = await withActiveProviders(
        container,
        [installedSkinSeekStylesProvider, skinStoreItemsProvider],
        () async {
          await app.pumpUntil(
            () =>
                container
                    .read(installedSkinSeekStylesProvider)
                    .value
                    ?.byId
                    .containsKey(fireflyId) ??
                false,
            what: 'firefly in installedSkinSeekStylesProvider',
          );
          final name = container
              .read(installedSkinSeekStylesProvider)
              .requireValue
              .byId[fireflyId]!
              .name;
          await app.pumpUntil(() {
            final items = container.read(skinStoreItemsProvider).value;
            return items != null && items.any((i) => i.installId == fireflyId);
          }, what: 'firefly entry in skinStoreItemsProvider');
          return name;
        },
      );
      // Clear any lingering search query before filtering to firefly.
      await setStoreSearch('');
      await setStoreSearch(fireflyName);

      final fireflyCard = find.byWidgetPredicate(
        (w) => w is SkinStoreCard && w.item.installId == fireflyId,
      );
      await app.pumpUntil(
        () => fireflyCard.evaluate().isNotEmpty,
        what: 'firefly card in SkinStorePage',
      );
      final removeAction = find.descendant(
        of: fireflyCard.first,
        // find.byTooltip matches Flutter's own Tooltip, not material_ui's.
        matching: find.byWidgetPredicate(
          (w) =>
              w is Tooltip &&
              w.message == storeL10n.skinsCardRemoveTooltip(fireflyName),
        ),
      );
      // The grid rebuilds while the search filter settles; wait for the card
      // to stay put before scrolling and tapping.
      await app.pumpUntil(
        () => removeAction.evaluate().length == 1,
        what: 'firefly card Remove action',
      );
      await tester.ensureVisible(removeAction);
      await app.pumpUntil(
        () => removeAction.hitTestable().evaluate().length == 1,
        what: 'firefly Remove action not covered',
      );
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
      await app.pumpUntil(
        () {
          final installed = container
              .read(installedSkinSeekStylesProvider)
              .value;
          final rows = container.read(installedSkinRowsProvider).value;
          return installed != null &&
              rows != null &&
              !installed.byId.containsKey(fireflyId) &&
              rows.every((r) => r.installId != fireflyId) &&
              !container.read(seekSkinRandomProvider);
        },
        what: 'firefly removed from UI + DB and random turned off',
        listen: [installedSkinSeekStylesProvider, installedSkinRowsProvider],
      );
      installedByRun.remove(fireflyId);
      await setStoreSearch('');
      debugPrint('$_p removed $fireflyId and random turned off');
    } on Object catch (e) {
      primaryError = e;
      rethrow;
    } finally {
      await server?.close();
      await cleanupSkinSelfcheck(
        container: container,
        pumpUntil: app.pumpUntil,
        prefix: _p,
        installedByRun: installedByRun,
        addedRepoIds: addedRepoIds,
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
          settle,
        ],
      );
    }
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('a set with lyrics: install, use both, remove', (tester) async {
    final picker = SkinSelfcheckFilePicker();
    final app = await startHilody(
      tester,
      overrides: [documentPickerProvider.overrideWithValue(picker)],
    );
    final container = app.container;
    final zipDir = await resolveSkinZipDir(
      tester,
      requiredSlugs: const ['firefly'],
    );
    final style0 = container.read(seekStyleChoiceProvider);
    final lyrics0 = container.read(lyricsStyleChoiceProvider);
    final installedByRun = <String>{};
    // Kept out of the repository: a seek bar skin with a chat lyrics block.
    final zip = File('${Directory.systemTemp.path}/selfcheck-set.zip')
      ..writeAsBytesSync(
        repackSkinZip(
          File('${zipDir.path}/firefly.zip').readAsBytesSync(),
          version: 1,
          id: 'selfcheck-set',
          name: 'Selfcheck Set',
          extra: {
            'lyrics': {'kind': 'chat'},
          },
        ),
      );
    Object? primaryError;
    try {
      final id = await installSkinZipOrFail(
        container,
        zip.path,
        installedByRun: installedByRun,
      );
      container
          .read(routerProvider)
          .go(SkinPaths.previewInstalled(id, part: 'lyrics'));
      await app.pumpUntil(
        () => find.byType(SkinPreviewPage).evaluate().isNotEmpty,
        what: 'SkinPreviewPage of the set',
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SkinPreviewPage)),
      );
      final useSet = find.widgetWithText(FilledButton, l10n.skinsPreviewUseSet);
      await app.pumpUntil(
        () => useSet.hitTestable().evaluate().isNotEmpty,
        what: 'Use the whole set',
      );
      await captureSelfcheckShot(
        tester,
        prefix: _p,
        androidDirName: 'skinstore-shots',
        fileName: 'skinstore-set-preview',
      );
      await tester.tap(useSet);
      await app.pumpUntil(
        () =>
            container.read(lyricsStyleChoiceProvider) == SkinLyricsStyle(id) &&
            container.read(seekStyleChoiceProvider) == SkinSeekStyle(id),
        what: 'both parts chosen',
      );

      await tester.tap(find.byTooltip(l10n.skinsSeekBarRemove));
      await app.pumpUntil(
        () => find.byType(KDestructiveButton).evaluate().isNotEmpty,
        what: 'the remove dialog',
      );
      await tester.tap(find.byType(KDestructiveButton));
      await app.pumpUntil(
        () =>
            container.read(lyricsStyleChoiceProvider) ==
                const BuiltinLyricsStyle(LyricsStyle.chat) &&
            container.read(seekStyleChoiceProvider) != SkinSeekStyle(id),
        what: 'both parts back to built-in styles',
      );
      installedByRun.remove(id);
    } on Object catch (e) {
      primaryError = e;
      rethrow;
    } finally {
      if (zip.existsSync()) zip.deleteSync();
      await cleanupSkinSelfcheck(
        container: container,
        pumpUntil: app.pumpUntil,
        prefix: _p,
        installedByRun: installedByRun,
        addedRepoIds: <int>{},
        primaryError: primaryError,
        restoreSteps: [
          () => container.read(seekStyleChoiceProvider.notifier).set(style0),
          () => container.read(lyricsStyleChoiceProvider.notifier).set(lyrics0),
        ],
      );
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  for (final (kind, lyrics, base) in const [
    ('chat', {'kind': 'chat'}, LyricsStyle.chat),
    (
      'scene',
      {
        'kind': 'list',
        'scene': {
          'rest': 'assets/rest.png',
          'played': 'assets/played.png',
          'tileHeight': 360,
        },
      },
      LyricsStyle.list,
    ),
  ]) {
    testWidgets('a $kind lyrics skin alone: install, preview, use, remove', (
      tester,
    ) async {
      final app = await startHilody(tester);
      final container = app.container;
      final lyrics0 = container.read(lyricsStyleChoiceProvider);
      final installedByRun = <String>{};
      final zip = File('${Directory.systemTemp.path}/selfcheck-$kind.zip')
        ..writeAsBytesSync(await _lyricsOnlyZip(tester, kind, lyrics));
      Object? primaryError;
      try {
        final id = await installSkinZipOrFail(
          container,
          zip.path,
          installedByRun: installedByRun,
        );
        container
            .read(routerProvider)
            .go(SkinPaths.previewInstalled(id, part: 'lyrics'));
        await app.pumpUntil(
          () => find.byType(SyncedLyricsView).evaluate().isNotEmpty,
          what: 'the lyrics preview of $kind',
        );
        if (kind == 'scene') {
          await app.pumpUntil(
            () => find.byKey(lyricsSceneKey).evaluate().isNotEmpty,
            what: 'the pictures of the scene',
          );
        }
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SkinPreviewPage)),
        );
        await captureSelfcheckShot(
          tester,
          prefix: _p,
          androidDirName: 'skinstore-shots',
          fileName: 'skinstore-$kind-preview',
        );
        final use = find.widgetWithText(FilledButton, l10n.skinsPreviewUse);
        await app.pumpUntil(
          () => use.hitTestable().evaluate().isNotEmpty,
          what: 'Use',
        );
        await tester.tap(use);
        await app.pumpUntil(
          () =>
              container.read(lyricsStyleChoiceProvider) == SkinLyricsStyle(id),
          what: '$kind chosen',
        );
        await tester.tap(find.byTooltip(l10n.skinsSeekBarRemove));
        await app.pumpUntil(
          () => find.byType(KDestructiveButton).evaluate().isNotEmpty,
          what: 'the remove dialog',
        );
        await tester.tap(find.byType(KDestructiveButton));
        await app.pumpUntil(
          () =>
              container.read(lyricsStyleChoiceProvider) ==
              BuiltinLyricsStyle(base),
          what: 'back to the built-in style under $kind',
        );
        installedByRun.remove(id);
      } on Object catch (e) {
        primaryError = e;
        rethrow;
      } finally {
        if (zip.existsSync()) zip.deleteSync();
        await cleanupSkinSelfcheck(
          container: container,
          pumpUntil: app.pumpUntil,
          prefix: _p,
          installedByRun: installedByRun,
          addedRepoIds: <int>{},
          primaryError: primaryError,
          restoreSteps: [
            () =>
                container.read(lyricsStyleChoiceProvider.notifier).set(lyrics0),
          ],
        );
      }
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}

/// A package with a lyrics part and nothing else; a scene gets two one-colour
/// tiles.
Future<List<int>> _lyricsOnlyZip(
  WidgetTester tester,
  String kind,
  Map<String, Object?> lyrics,
) async {
  final out = Archive();
  final manifest = utf8.encode(
    jsonEncode({
      'schema': 1,
      'id': 'selfcheck-$kind',
      'version': 1,
      'name': 'Selfcheck $kind',
      'license': 'CC0',
      'lyrics': lyrics,
    }),
  );
  out.addFile(ArchiveFile('skin.json', manifest.length, manifest));
  if (kind == 'scene') {
    await tester.runAsync(() async {
      for (final (name, colour) in const [
        ('assets/rest.png', ui.Color(0xFF808080)),
        ('assets/played.png', ui.Color(0xFFD9822B)),
      ]) {
        final recorder = ui.PictureRecorder();
        ui.Canvas(
          recorder,
        ).drawCircle(const ui.Offset(84, 180), 60, ui.Paint()..color = colour);
        final image = await recorder.endRecording().toImage(168, 360);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final png = data!.buffer.asUint8List();
        out.addFile(ArchiveFile(name, png.length, png));
      }
    });
  }
  return ZipEncoder().encode(out);
}
