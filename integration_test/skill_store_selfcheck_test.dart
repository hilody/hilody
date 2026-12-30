import 'dart:io';

import 'package:flutter/widgets.dart' show AxisDirection, Scrollable, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/skills/page/skill_page.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody/src/screens/skills/store/skill_store_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton, TextField;

import '../test/ai/support/stand_in_chat_core.dart';
import '../test/support/icon_button_finders.dart';
import 'support/harness.dart';
import 'support/skin_selfcheck_support.dart' show captureSelfcheckShot;

const _p = 'SKILLSTORE-CHECK';

/// The catalog to check; pass `--dart-define=SKILLS_CATALOG=<url>` for another.
const _catalog = String.fromEnvironment(
  'SKILLS_CATALOG',
  defaultValue: 'https://raw.githubusercontent.com/hilody/hilody-plugins/main/skills.json',
);

/// A read-only skill, updated in place.
const _readOnly = 'learn-english';

/// A skill that may change data: its new version has to be read first.
const _writes = 'tidy-playlist';

/// Self-check of the page of a repository skill, on the real app with the real
/// catalog (needs the network, makes no sound): adds the repository, installs
/// each listed skill from its page, updates two of them after lowering their
/// stored version, searches, filters and updates all from the store, switches "/", copies one and removes them. Removes the
/// repository, the skills and the copy it made.
///
/// Linux, from `hilody-community/`:
/// ```bash
/// ART=$(../.claude/scripts/it-prepare.sh <ref> linux skill_store_selfcheck_test.dart)
/// SHOT_DIR=<dir> ../.claude/scripts/it-run.sh "$ART"
/// ```
/// Android: the same with `android`, after `pm clear` and `pm grant` of the
/// two media permissions.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('skill pages: install, update, review, copy, remove', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);
    }
    // The skill pages need a chat engine; none of this runs a turn.
    final app = await startHilody(
      tester,
      overrides: [chatCoreProvider.overrideWithValue(StandInChatCore())],
    );
    final container = app.container;
    final router = container.read(routerProvider);

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> shot(String state) => captureSelfcheckShot(
      tester,
      prefix: _p,
      androidDirName: 'skillstore-shots',
      fileName: 'skillstore-$platform-$state',
    );

    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(SkillPage).last));

    Future<int?> versionOf(String installId) async =>
        (await container.read(storeSkillRowsProvider).byId(installId))?.version;

    Future<void> tap(Finder finder, String what) async {
      await app.pumpUntil(
        () => finder.hitTestable().evaluate().isNotEmpty,
        what: what,
      );
      await tester.tap(finder.hitTestable().first);
      await settle();
    }

    Finder button(String label) => find.widgetWithText(FilledButton, label);

    Future<void> open(String installId) async {
      router.go('/library/songs');
      await settle();
      router.go(SkillPaths.page(installId));
      await app.pumpUntil(
        () =>
            find.byType(SkillPage).evaluate().isNotEmpty &&
            find.text(l10n().aiSetStoreToolsTitle).evaluate().isNotEmpty,
        what: 'the read file of $installId',
      );
      await settle();
    }

    /// Changes an installed row behind the app's back and reloads the list.
    Future<void> sql(String statement, List<Object> args) async {
      await container
          .read(appDatabaseProvider)
          .customStatement(statement, args);
      container.invalidate(storeSkillsProvider);
      await settle();
    }

    expect(
      await container.read(storeSkillRowsProvider).all(),
      isEmpty,
      reason: 'start with no store skill',
    );
    final userSkills = {
      for (final s in await container.read(aiSkillsProvider.future)) s.id,
    };
    int? addedRepo;
    final ids = <String, String>{}; // catalog id → install id

    try {
      final added = await container.read(storeOpsProvider).add(_catalog);
      expect(added, isA<RepoAdded>(), reason: '$_p could not add the catalog');
      addedRepo = (added as RepoAdded).repoId;
      await app.pumpUntil(
        () =>
            container.read(storeSkillItemsProvider).value?.isNotEmpty ?? false,
        what: 'the skills of the catalog',
        listen: [storeSkillItemsProvider],
      );
      final sub = container.listen(storeSkillItemsProvider, (_, _) {});
      for (final item in sub.read().requireValue) {
        ids[item.entry!.id] = item.installId;
      }
      sub.close();
      expect(ids.keys, containsAll([_readOnly, _writes]));

      for (final MapEntry(key: skillId, value: installId) in ids.entries) {
        await open(installId);
        await shot('$skillId-before');
        await tap(button(l10n().aiSetStoreInstall), 'Cài of $skillId');
        await app.pumpUntil(
          () async => await versionOf(installId) != null,
          what: '$skillId stored',
        );
        await settle();
        await shot('$skillId-installed');
        if (!Platform.isAndroid) {
          tester.view.physicalSize = const Size(900, 900);
          await settle();
          await shot('$skillId-installed-900');
          tester.view.physicalSize = const Size(1280, 900);
          await settle();
        }
      }

      final versions = {
        for (final id in [_readOnly, _writes]) id: (await versionOf(ids[id]!))!,
      };
      for (final id in versions.keys) {
        await sql(
          'UPDATE ai_store_skills SET version = 0, '
          "instructions = instructions || ' x' WHERE install_id = ?",
          [ids[id]!],
        );
      }

      // Read only: updated in place.
      await open(ids[_readOnly]!);
      await tap(button(l10n().pluginsUpdate), 'Cập nhật of $_readOnly');
      await app.pumpUntil(
        () async => await versionOf(ids[_readOnly]!) == versions[_readOnly],
        what: '$_readOnly updated in place',
      );

      // May change data: the page of the new version, Back stores nothing.
      await open(ids[_writes]!);
      await tap(button(l10n().pluginsUpdate), 'Cập nhật of $_writes');
      final notice = find.byType(KInlineNotice);
      await app.pumpUntil(
        () => notice.evaluate().isNotEmpty,
        what: 'the review notice',
      );
      await settle();
      await shot('$_writes-review');
      await tap(byAnyIconButton(l10n().tooltipBack), 'Back from the review');
      expect(await versionOf(ids[_writes]!), 0);
      await tap(button(l10n().pluginsUpdate), 'Cập nhật of $_writes again');
      await app.pumpUntil(
        () => notice.evaluate().isNotEmpty,
        what: 'the review notice again',
      );
      await tap(button(l10n().pluginsUpdate), 'Cập nhật on the review');
      await app.pumpUntil(
        () async => await versionOf(ids[_writes]!) == versions[_writes],
        what: '$_writes updated',
      );

      // The store: search, filter, then "update all" with one of the two new
      // versions to be read first.
      for (final id in versions.keys) {
        await sql(
          'UPDATE ai_store_skills SET version = 0, '
          "instructions = instructions || ' y' WHERE install_id = ?",
          [ids[id]!],
        );
      }
      router.go('/library/songs');
      await settle();
      router.go(SkillPaths.home);
      await app.pumpUntil(
        () => find.byType(SkillStorePage).evaluate().isNotEmpty,
        what: 'the store',
      );
      await settle();
      final store = AppLocalizations.of(
        tester.element(find.byType(SkillStorePage)),
      );
      final names = {
        for (final skill in await container.read(storeSkillRowsProvider).all())
          skill.skill.id: skill.skill.name,
      };
      // The page's own list, not the sideways one inside the search field.
      final list = find
          .descendant(
            of: find.byType(SkillStorePage),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      // The list is lazy: what is below the screen is built once scrolled to.
      Future<void> scrollTo(Finder finder) async {
        await tester.scrollUntilVisible(finder, 200, scrollable: list);
        await settle();
      }

      await shot('store');
      if (!Platform.isAndroid) {
        tester.view.physicalSize = const Size(900, 900);
        await settle();
        await shot('store-900');
        tester.view.physicalSize = const Size(1280, 900);
        await settle();
      }

      final search = find.descendant(
        of: find.byType(SkillStorePage),
        matching: find.byType(TextField),
      );
      await tester.enterText(search, names[ids[_writes]]!);
      await settle();
      expect(find.text(names[ids[_writes]]!), findsWidgets);
      expect(find.text(names[ids[_readOnly]]!), findsNothing);
      await shot('store-search');
      await tester.enterText(search, '');
      await settle();

      await tap(byAnyIconButton(store.pluginsFilterTooltip), 'Lọc');
      await tap(find.text(store.aiSetSkillToolWrite).last, 'Sửa dữ liệu chip');
      await shot('store-filter');
      await tap(find.text(store.pluginsFilterDone), 'Xong');
      expect(find.text(names[ids[_readOnly]]!), findsNothing);
      await tap(byAnyIconButton(store.pluginsFilterTooltip), 'Lọc again');
      await tap(find.text(store.skinsFilterReset), 'Đặt lại');
      await tap(find.text(store.pluginsFilterDone), 'Xong again');
      await scrollTo(find.text(names[ids[_readOnly]]!));

      final updateAll = find.text(store.pluginsUpdateAll(2));
      await tester.scrollUntilVisible(updateAll, -200, scrollable: list);
      await tap(updateAll, 'Cập nhật tất cả');
      await app.pumpUntil(
        () async => await versionOf(ids[_readOnly]!) == versions[_readOnly],
        what: '$_readOnly updated with the rest',
      );
      await app.pumpUntil(
        () => find
            .textContaining(store.aiSetStoreAllReview(1))
            .evaluate()
            .isNotEmpty,
        what: 'the summary of update all',
      );
      expect(await versionOf(ids[_writes]!), 0);
      await shot('store-update-all');

      await open(ids[_readOnly]!);
      await tap(find.byType(KSwitch), 'the "/" switch');
      await tap(find.byType(KSwitch), 'the "/" switch back');

      await tap(find.byType(KMoreButton), 'the ⋮ button');
      await tap(find.text(l10n().aiSetStoreCopy), 'Tạo bản để sửa');
      final saveLabel = AppLocalizations.of(
        tester.element(find.byType(SkillPage, skipOffstage: false).first),
      ).aiSetEdSave;
      await tap(find.text(saveLabel), 'Lưu');
      await app.pumpUntil(
        () async =>
            (await container.read(aiSkillStoreProvider).all()).length >
            userSkills.length,
        what: 'the copy saved',
      );

      for (final (tools, name) in [
        ('[]', 'no-tools'),
        ('["web_search"]', 'unknown-tool'),
      ]) {
        await sql(
          'UPDATE ai_store_skills SET tools_json = ? '
          'WHERE install_id = ?',
          [tools, ids[_readOnly]!],
        );
        await open(ids[_readOnly]!);
        await shot(name);
      }

      for (final installId in ids.values) {
        await open(installId);
        await tap(byAnyIconButton(l10n().aiSetStoreRemove), 'Gỡ');
        await tap(find.text(l10n().aiSetStoreRemoveConfirm), 'confirm Gỡ');
        await app.pumpUntil(
          () async => await versionOf(installId) == null,
          what: '$installId removed',
        );
      }
    } finally {
      for (final installId in ids.values) {
        await container.read(storeSkillRowsProvider).delete(installId);
      }
      final ops = container.read(skillOpsProvider);
      for (final skill in await container.read(aiSkillStoreProvider).all()) {
        if (!userSkills.contains(skill.id)) {
          await ops.delete(skill.id, expectedUpdatedAt: skill.updatedAt);
        }
      }
      if (addedRepo != null) {
        await container.read(storeOpsProvider).remove(addedRepo);
      }
    }
  });
}
