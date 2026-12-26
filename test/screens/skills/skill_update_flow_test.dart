import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/state/store_skill_ops.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../settings/support/settings_host.dart';
import 'skill_page_host.dart';

final _outdated = skillItem(
  installed: skillPack(),
  state: StoreItemState.updateAvailable,
);

StoreSkillNeedsReview _review({
  List<String> tools = const [],
  List<AiVariable> variables = const [],
  bool instructions = false,
}) => StoreSkillNeedsReview(
  pack: skillPack(instructions: 'Lời mới.', version: 2),
  fromVersion: 1,
  changes: (tools: tools, variables: variables, instructions: instructions),
);

/// The installed skill with a newer version, and an update already pressed.
Future<SettingsHarness> _update(WidgetTester tester, FakeSkillOps ops) async {
  final h = await openSkillPage(tester, ops, items: [_outdated]);
  await tester.tap(find.text('Cập nhật'));
  await tester.pumpAndSettle();
  return h;
}

String _notice(WidgetTester tester) =>
    tester.widget<KInlineNotice>(find.byType(KInlineNotice)).message;

void main() {
  testWidgets('a new tool opens the new version, nothing stored', (
    tester,
  ) async {
    final review = _review(
      tools: ['add_to_playlist'],
      variables: [AiVariable.lyrics],
    );
    final ops = FakeSkillOps()..onUpdate = () async => review;
    await _update(tester, ops);
    expect(_notice(tester), contains('(Sửa dữ liệu)'));
    expect(_notice(tester), contains('Gửi thêm dữ liệu: '));
    expect(_notice(tester), isNot(contains('Lời dặn')));
    expect(find.text('Lời mới.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Cập nhật'), findsOneWidget);
    expect(ops.applied, isEmpty);
  });

  testWidgets('only new words: one line, and Back stores nothing', (
    tester,
  ) async {
    final review = _review(instructions: true);
    final ops = FakeSkillOps()..onUpdate = () async => review;
    await _update(tester, ops);
    expect(_notice(tester), 'Lời dặn cho AI đã đổi.');
    await tester.tap(byAnyIconButton('Quay lại'));
    await tester.pumpAndSettle();
    expect(ops.applied, isEmpty);
    expect(find.byType(KInlineNotice), findsNothing);
  });

  testWidgets('nine names: six and the count of the rest', (tester) async {
    final review = _review(tools: [for (var i = 1; i <= 9; i++) 'tool_$i']);
    final ops = FakeSkillOps()..onUpdate = () async => review;
    await _update(tester, ops);
    expect(_notice(tester), contains('tool_6 (Không có trong Hilody)'));
    expect(_notice(tester), isNot(contains('tool_7')));
    expect(_notice(tester), endsWith(' · và 3 mục khác'));
  });

  testWidgets('an update in place only says so', (tester) async {
    await _update(tester, FakeSkillOps());
    expect(find.text('Đã cập nhật “Nhạc chạy bộ”.'), findsOneWidget);
    expect(find.byType(KInlineNotice), findsNothing);
  });

  testWidgets('a failed update says why and stays', (tester) async {
    final ops = FakeSkillOps()
      ..onUpdate = () async =>
          const StoreSkillFailed(StoreSkillProblem.storage);
    final h = await _update(tester, ops);
    expect(
      find.text('Không cập nhật được “Nhạc chạy bộ”: không lưu được'),
      findsOneWidget,
    );
    expect(locationOf(h), SkillPaths.page(_outdated.installId));
  });

  testWidgets('left while downloading: no page opens elsewhere', (
    tester,
  ) async {
    final pending = Completer<StoreSkillResult>();
    final ops = FakeSkillOps()..onUpdate = () => pending.future;
    final h = await openSkillPage(tester, ops, items: [_outdated]);
    await tester.tap(find.text('Cập nhật'));
    await tester.pump();
    h.router.go('/');
    await tester.pumpAndSettle();
    pending.complete(_review(instructions: true));
    await tester.pumpAndSettle();
    expect(locationOf(h), '/');
    expect(find.byType(KInlineNotice), findsNothing);
  });

  testWidgets('left while installing: the install still ends', (tester) async {
    final pending = Completer<StoreSkillResult>();
    final ops = FakeSkillOps()..onInstall = () => pending.future;
    final h = await openSkillPage(tester, ops);
    await tester.tap(find.text('Cài'));
    await tester.pump();
    h.router.go('/');
    await tester.pumpAndSettle();
    pending.complete(const StoreSkillDone(1));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ops.installs, hasLength(1));
  });

  testWidgets('remove asks first, then leaves', (tester) async {
    final ops = FakeSkillOps()..onLoad = () async => Ok(skillPack());
    final h = await openSkillPage(
      tester,
      ops,
      items: [skillItem(installed: skillPack())],
    );
    Future<void> remove() async {
      await tester.tap(byAnyIconButton('Gỡ skill'));
      await tester.pumpAndSettle();
      expect(find.text('Gỡ “Nhạc chạy bộ”?'), findsOneWidget);
    }

    await remove();
    await tester.tap(find.text('Huỷ'));
    await tester.pumpAndSettle();
    expect(ops.removed, isEmpty);

    await remove();
    await tester.tap(find.text('Gỡ'));
    await tester.pumpAndSettle();
    expect(ops.removed, [_outdated.installId]);
    expect(locationOf(h), SkillPaths.home);
    expect(find.text('Đã gỡ “Nhạc chạy bộ”.'), findsOneWidget);
  });
}
