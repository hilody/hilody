import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/store_skill_rows.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../../support/test_app_paths.dart';
import '../settings/ai/ai_settings_host.dart';
import '../settings/ai/ai_skills_host.dart';
import 'skill_page_host.dart';

void main() {
  testWidgets('a copy to edit is the user\'s own skill and outlives it', (
    tester,
  ) async {
    final db = SkillDb();
    final dir = Directory.systemTemp.createTempSync('skill_copy');
    addTearDown(() => dir.deleteSync(recursive: true));
    final rows = StoreSkillRows(db.db);
    addTearDown(rows.dispose);
    final pack = skillPack();
    await rows.insert(pack);
    final installId = installIdOf(pack.repoUrl);
    final h = await openAiSettings(
      tester,
      location: SkillPaths.page(installId),
      locale: const Locale('vi'),
      storeSkills: null,
      overrides: [
        ...db.overrides,
        appPathsProvider.overrideWithValue(TestAppPaths.under(dir)),
      ],
    );

    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo bản để sửa'));
    await tester.pumpAndSettle();
    expect(find.text('Nhạc chạy bộ (bản sao)'), findsOneWidget);
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();

    final copy = (await db.stored(h)).single;
    expect(copy.name, 'Nhạc chạy bộ (bản sao)');
    expect(copy.instructions, pack.instructions);
    expect(copy.tools, pack.tools);
    expect((await rows.all()).single.skill.name, pack.name);

    h.router.go(SkillPaths.page(installId));
    await tester.pumpAndSettle();
    await tester.tap(byAnyIconButton('Gỡ skill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gỡ'));
    await tester.pumpAndSettle();
    expect(await h.container.read(storeSkillRowsProvider).all(), isEmpty);
    expect((await db.stored(h)).single.name, 'Nhạc chạy bộ (bản sao)');
  });
}
