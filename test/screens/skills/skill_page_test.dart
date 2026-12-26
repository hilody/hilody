import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/state/store_skill_ops.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import 'skill_page_host.dart';

bool _enabled(WidgetTester tester, String label) =>
    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, label))
        .onPressed !=
    null;

StoreSkillNeedsReview _review() => StoreSkillNeedsReview(
  pack: skillPack(instructions: 'Lời mới.', version: 2),
  fromVersion: 1,
  changes: (tools: const [], variables: const [], instructions: true),
);

void main() {
  testWidgets('Cài waits for the file and stores the pack shown', (
    tester,
  ) async {
    final file = Completer<Load>();
    final ops = FakeSkillOps()..onLoad = () => file.future;
    await openSkillPage(tester, ops, settle: false);
    expect(find.text('Đang tải skill'), findsOneWidget);
    expect(_enabled(tester, 'Cài'), isFalse);

    final pack = skillPack();
    file.complete(Ok(pack));
    await tester.pumpAndSettle();
    expect(find.text('Tìm bài nhanh cho {{artist}}.'), findsOneWidget);
    expect(find.text('Tìm trong thư viện'), findsOneWidget);
    expect(find.text('Chỉ đọc'), findsOneWidget);
    expect(find.text('Dữ liệu gửi kèm'), findsOneWidget);
    expect(find.text('minhtune · bản 1 · 2 KB'), findsOneWidget);
    expect(find.textContaining('Chữ của tác giả'), findsOneWidget);

    await tester.tap(find.text('Cài'));
    await tester.pumpAndSettle();
    expect(ops.installs.single, same(pack));
    expect(
      find.text('Đã cài “Nhạc chạy bộ” · gõ “/” trong chat để dùng'),
      findsOneWidget,
    );
  });

  testWidgets('the instructions are plain text, with no link', (tester) async {
    const text = '# Tiêu đề\n[link](https://example.com)';
    final ops = FakeSkillOps()
      ..onLoad = () async => Ok(skillPack(instructions: text));
    await openSkillPage(tester, ops);
    expect(find.text(text), findsOneWidget);
  });

  testWidgets('each load error has its sentence and, when useful, a retry', (
    tester,
  ) async {
    const cases = {
      StoreSkillProblem.network: ('Không tải được hướng dẫn của skill.', true),
      StoreSkillProblem.changed: (
        'Không lấy được đúng tệp của skill từ repository này.',
        true,
      ),
      StoreSkillProblem.unreadable: (
        'Hilody không dùng được skill này.',
        false,
      ),
      StoreSkillProblem.storage: ('Có lỗi trên máy này', true),
    };
    for (final MapEntry(key: problem, value: (text, retry)) in cases.entries) {
      final ops = FakeSkillOps()..onLoad = () async => Err(problem);
      await openSkillPage(tester, ops);
      expect(find.textContaining(text), findsOneWidget, reason: '$problem');
      expect(_enabled(tester, 'Cài'), isFalse);
      expect(find.text('Thử lại'), retry ? findsOneWidget : findsNothing);
      if (retry) {
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(ops.loads, 2, reason: '$problem');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('online sources say they send search words', (tester) async {
    final ops = FakeSkillOps()
      ..onLoad = () async => Ok(skillPack(tools: ['search_source', 'nope']));
    final h = await openSkillPage(tester, ops);
    expect(find.textContaining('gửi từ khoá tìm'), findsOneWidget);
    expect(find.text('nope'), findsOneWidget);
    expect(find.text('Không có trong Hilody'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel(RegExp('nope\nKhông có trong Hilody')),
      findsOneWidget,
    );
    semantics.dispose();

    await h.container
        .read(aiToolGroupProvider(AiToolGroup.onlineSources).notifier)
        .set(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('Đang tắt trong Cài đặt'), findsOneWidget);
    expect(find.textContaining('gửi từ khoá tìm'), findsNothing);
  });

  testWidgets('a skill with no tool says so', (tester) async {
    final ops = FakeSkillOps()..onLoad = () async => Ok(skillPack(tools: []));
    await openSkillPage(tester, ops);
    expect(find.text('Skill này không dùng công cụ nào'), findsOneWidget);
  });

  testWidgets('installed, offline: readable, and only Cập nhật is off', (
    tester,
  ) async {
    final ops = FakeSkillOps();
    await openSkillPage(
      tester,
      ops,
      items: [
        skillItem(
          installed: skillPack(instructions: 'Đã cài.'),
          state: StoreItemState.updateAvailable,
        ),
      ],
      lastError: 'network',
    );
    expect(find.text('Đã cài.'), findsOneWidget);
    expect(_enabled(tester, 'Cập nhật'), isFalse);
    await tester.tap(find.byType(KSwitch));
    await tester.pumpAndSettle();
    expect(ops.switched, [false]);
    expect(
      tester
          .widget<KIconButton>(find.widgetWithIcon(KIconButton, KIcons.delete))
          .onPressed,
      isNotNull,
    );
    expect(ops.loads, 0);
  });

  testWidgets('the review shows the new text, stores it and goes back', (
    tester,
  ) async {
    final ops = FakeSkillOps();
    final review = _review();
    final h = await openSkillPage(
      tester,
      ops,
      items: [
        skillItem(
          installed: skillPack(),
          state: StoreItemState.updateAvailable,
        ),
      ],
      lastError: 'network',
      review: review,
    );
    expect(find.text('Bản mới có thay đổi:'), findsOneWidget);
    expect(find.text('Lời mới.'), findsOneWidget);
    expect(find.byIcon(KIcons.delete), findsNothing);
    expect(find.byType(KMoreButton), findsNothing);
    expect(find.byType(KSwitch), findsNothing);
    await tester.tap(find.text('Cập nhật'));
    await tester.pumpAndSettle();
    expect(ops.applied.single, same(review));
    expect(ops.loads, 0);
    expect(locationOf(h), SkillPaths.home);
    expect(find.text('Đã cập nhật “Nhạc chạy bộ”.'), findsOneWidget);
  });

  testWidgets('Back from the review stores nothing', (tester) async {
    final ops = FakeSkillOps();
    final h = await openSkillPage(tester, ops, review: _review());
    await tester.tap(byAnyIconButton('Quay lại'));
    await tester.pumpAndSettle();
    expect(ops.applied, isEmpty);
    expect(locationOf(h), SkillPaths.home);
  });

  testWidgets('a skill that is not listed leaves for the Skill page', (
    tester,
  ) async {
    final h = await openSkillPage(tester, FakeSkillOps(), items: const []);
    expect(locationOf(h), SkillPaths.home);
  });

  testWidgets('Hilody is told by the address, not the author', (tester) async {
    final ops = FakeSkillOps()
      ..onLoad = () async => Ok(skillPack(author: 'hilody'));
    await openSkillPage(tester, ops);
    expect(find.text('Từ Kho bạn bè'), findsOneWidget);

    const own = 'https://raw.githubusercontent.com/hilody/x/main/skills.json';
    await tester.pumpWidget(const SizedBox());
    await openSkillPage(
      tester,
      FakeSkillOps()..onLoad = () async => Ok(skillPack(repoUrl: own)),
      items: [skillItem(repoUrl: own)],
    );
    expect(find.textContaining('Từ '), findsNothing);
  });

  testWidgets('200 % text at 320 wide fits', (tester) async {
    await openSkillPage(
      tester,
      FakeSkillOps(),
      items: [
        skillItem(
          installed: skillPack(
            instructions: 'Một đoạn rất dài. ' * 40,
            tools: ['search_source', 'a_very_long_unknown_tool_name'],
          ),
          state: StoreItemState.updateAvailable,
        ),
      ],
      size: const Size(320, 700),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 1280 the keyboard reaches Cài and presses it', (
    tester,
  ) async {
    final ops = FakeSkillOps();
    await openSkillPage(tester, ops, size: const Size(1280, 900));
    final button = find.widgetWithText(FilledButton, 'Cài');
    for (var i = 0; i < 20 && ops.installs.isEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      final onButton =
          focused != null &&
          find
              .descendant(
                of: button,
                matching: find.byElementPredicate((e) => e == focused),
              )
              .evaluate()
              .isNotEmpty;
      if (onButton) await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    }
    await tester.pumpAndSettle();
    expect(ops.installs, hasLength(1));
  });
}
