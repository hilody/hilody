import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/state/store_skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/screens/plugins/repos/repo_suggestions.dart';
import 'package:hilody/src/screens/skills/store/skill_store_page.dart';
import 'package:hilody/src/screens/skills/page/skill_page.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../plugins/support/plugin_fixtures.dart' show FakeStoreOps;
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import '../settings/support/settings_host.dart';
import 'skill_page_host.dart';

StoreSkillItem _item(
  String name, {
  StoreItemState state = StoreItemState.notInstalled,
  String? id,
  String author = 'minhtune',
}) => StoreSkillItem(
  installId: id ?? name,
  name: name,
  author: author,
  description: '',
  version: 1,
  size: 10,
  tools: const [],
  state: state,
  repoId: 1,
  repoName: 'Kho bạn bè',
  installed: state == StoreItemState.notInstalled
      ? null
      : skillItem(installed: skillPack()).installed,
);

RepoView _repo(int id, {int skills = 3, String? error}) => RepoView(
  id: id,
  name: 'Kho $id',
  url: 'https://example.com/$id.json',
  pluginCount: skills == 0 ? 2 : 0,
  skillCount: skills,
  errorKind: error,
);

final _all = [
  _item('Cũ', state: StoreItemState.updateAvailable),
  _item('Đã có', state: StoreItemState.installed),
  _item('Mới'),
];

Future<SettingsHarness> _open(
  WidgetTester tester, {
  FakeSkillOps? ops,
  List<StoreSkillItem>? items,
  List<RepoView>? repos,
  bool listed = true,
  FakeStoreOps? storeOps,
  Stream<List<SuggestedRepo>>? suggestions,
  Size size = const Size(400, 3000),
  double textScale = 1,
}) => openSkillPage(
  tester,
  ops ?? FakeSkillOps(),
  items: items ?? _all,
  repos: repos ?? [_repo(1)],
  location: SkillPaths.home,
  listed: listed,
  storeOps: storeOps,
  suggestions: suggestions,
  size: size,
  textScale: textScale,
  settle: listed,
);

void main() {
  testWidgets('three blocks and the foot', (tester) async {
    await _open(tester);
    for (final text in [
      'Cập nhật (1)',
      'Cập nhật tất cả (1)',
      'Đã cài (1)',
      'Chưa cài (1)',
      'Skill chỉ là lời dặn cho AI, không chạy mã. '
          'Mọi thay đổi vẫn theo quyền của cuộc trò chuyện.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Chỉ đọc'), findsNWidgets(3));
  });

  testWidgets('loading shows empty rows', (tester) async {
    await _open(tester, listed: false);
    expect(find.byType(KSkeletonLine), findsNWidgets(14));
    expect(find.bySemanticsLabel('Đang tải skill'), findsOneWidget);
  });

  testWidgets('offline: a band and the installed skills only', (tester) async {
    await _open(tester, repos: [_repo(1, error: RepoError.network.name)]);
    expect(find.text('Không có mạng. Chỉ hiện skill đã cài.'), findsOneWidget);
    expect(find.text('Đã có'), findsOneWidget);
    expect(find.text('Mới'), findsNothing);
  });

  testWidgets('one repository down: a band, the list stays', (tester) async {
    await _open(
      tester,
      repos: [
        _repo(1),
        _repo(2, error: RepoError.network.name),
      ],
    );
    expect(find.byType(KInlineNotice), findsOneWidget);
    expect(find.text('Mới'), findsOneWidget);
  });

  for (final (name, repos, title) in [
    ('no repository', const <RepoView>[], 'Chưa có repository nào'),
    (
      'repositories without a skill',
      [_repo(1, skills: 0)],
      'Chưa có repository nào có skill',
    ),
  ]) {
    testWidgets(name, (tester) async {
      await _open(tester, repos: repos, items: const []);
      expect(find.text(title), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Thêm repository'),
        findsOneWidget,
      );
    });
  }

  testWidgets('an empty store suggests only the Hilody skill repository, which '
      'a tap adds', (tester) async {
    final lists = StreamController<List<SuggestedRepo>>();
    addTearDown(lists.close);
    final ops = FakeStoreOps();
    await _open(
      tester,
      repos: const [],
      items: const [],
      storeOps: ops,
      suggestions: lists.stream,
    );
    lists.add(builtInSuggestedRepos);
    await tester.pumpAndSettle();
    expect(find.byType(RepoSuggestionRow), findsOneWidget);
    expect(find.textContaining('hoặc thêm gợi ý dưới đây'), findsOneWidget);

    // The list from the network holds the same entry: still one row.
    lists.add([...builtInSuggestedRepos]);
    await tester.pumpAndSettle();
    expect(find.byType(RepoSuggestionRow), findsOneWidget);

    await tester.tap(find.text('Hilody skill'));
    await tester.pumpAndSettle();
    expect(ops.added, [builtInSuggestedRepos.last.url]);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SkillStorePage)),
    );
    container.read(heldRepos.notifier).set([_repo(1)]);
    container.read(heldItems.notifier).set([_item('Mới')]);
    await tester.pumpAndSettle();
    expect(find.text('Mới'), findsOneWidget);
    expect(find.byType(RepoSuggestionRow), findsNothing);
  });

  testWidgets('a search that finds nothing can be cleared', (tester) async {
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Không có skill khớp.'), findsOneWidget);
    await tester.tap(find.text('Xoá bộ lọc'));
    await tester.pumpAndSettle();
    expect(find.text('Mới'), findsOneWidget);
  });

  testWidgets('a running row spins in place of its button', (tester) async {
    final ops = FakeSkillOps();
    await _open(tester, ops: ops);
    ops.writing({'Cũ'});
    await tester.pump();
    expect(find.bySemanticsLabel('Đang cập nhật…'), findsWidgets);
    expect(byAnyIconButton('Cập nhật Cũ'), findsNothing);
  });

  testWidgets('⬇ opens the page and installs nothing', (tester) async {
    final ops = FakeSkillOps();
    final h = await _open(tester, ops: ops);
    await tester.tap(byAnyIconButton('Cài Mới'));
    await tester.pumpAndSettle();
    expect(locationOf(h), SkillPaths.page('Mới'));
    expect(ops.installs, isEmpty);
  });

  testWidgets('⬆ updates in place; a failure marks the row', (tester) async {
    final ops = FakeSkillOps()
      ..onUpdate = () async =>
          const StoreSkillFailed(StoreSkillProblem.storage);
    final h = await _open(tester, ops: ops);
    await tester.tap(byAnyIconButton('Cập nhật Cũ'));
    await tester.pumpAndSettle();
    expect(locationOf(h), SkillPaths.home);
    expect(find.text('Không cập nhật được: không lưu được'), findsOneWidget);
    expect(byAnyIconButton('Cập nhật Cũ'), findsOneWidget);
  });

  testWidgets('update all says the three counts', (tester) async {
    final ops = FakeSkillOps();
    final item = skillItem(installed: skillPack());
    ops.onUpdateAll = () async => [
      ('a', const StoreSkillDone(2)),
      (
        item.installId,
        StoreSkillNeedsReview(
          pack: skillPack(version: 2),
          fromVersion: 1,
          changes: (tools: const [], variables: const [], instructions: true),
        ),
      ),
      ('Cũ', const StoreSkillFailed(StoreSkillProblem.network)),
      ('b', const StoreSkillFailed(StoreSkillProblem.alreadyNewest)),
    ];
    final h = await _open(tester, ops: ops);
    await tester.tap(find.text('Cập nhật tất cả (1)'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Đã cập nhật 1 skill · 1 bản cần xem trước khi cập nhật · '
        '1 skill lỗi',
      ),
      findsOneWidget,
    );
    expect(find.text('Không cập nhật được: lỗi mạng'), findsOneWidget);
    expect(ops.applied, isEmpty);
    expect(locationOf(h), SkillPaths.home);
  });

  testWidgets('a list that cannot be read is said', (tester) async {
    final ops = FakeSkillOps()
      ..onUpdateAll = () async => throw StateError('no database');
    await _open(tester, ops: ops);
    await tester.tap(find.text('Cập nhật tất cả (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Không đọc được danh sách skill.'), findsOneWidget);
  });

  testWidgets('a reviewed update comes back to the store', (tester) async {
    final item = skillItem(
      installed: skillPack(),
      state: StoreItemState.updateAvailable,
    );
    final ops = FakeSkillOps()
      ..onUpdate = () async => StoreSkillNeedsReview(
        pack: skillPack(version: 2),
        fromVersion: 1,
        changes: (tools: const [], variables: const [], instructions: true),
      );
    final h = await _open(tester, ops: ops, items: [item]);
    await tester.tap(byAnyIconButton('Cập nhật Nhạc chạy bộ'));
    await tester.pumpAndSettle();
    expect(find.byType(SkillPage), findsOneWidget);
    expect(ops.applied, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Cập nhật'));
    await tester.pumpAndSettle();
    expect(ops.applied, hasLength(1));
    expect(locationOf(h), SkillPaths.home);
  });

  testWidgets('🗑 asks before removing', (tester) async {
    final ops = FakeSkillOps();
    await _open(tester, ops: ops);
    await tester.tap(byAnyIconButton('Gỡ Đã có'));
    await tester.pumpAndSettle();
    expect(ops.removed, isEmpty);
    await tester.tap(find.text('Gỡ'));
    await tester.pumpAndSettle();
    expect(ops.removed, ['Đã có']);
  });

  testWidgets('500 skills build only what shows', (tester) async {
    await _open(
      tester,
      items: [for (var i = 0; i < 500; i++) _item('Skill $i')],
      size: const Size(400, 800),
    );
    expect(find.text('Chưa cài (500)'), findsOneWidget);
    expect(find.byType(SetupRowFrame).evaluate().length, lessThan(30));
  });

  testWidgets('long words at 200 % on 320', (tester) async {
    await loadAppFont();
    await _open(
      tester,
      items: [
        _item(
          'Nghe trọn album theo thứ tự năm phát hành của một nghệ sĩ',
          author: 'Hội những người nghe trọn album từ đầu tới cuối',
          state: StoreItemState.updateAvailable,
        ),
      ],
      size: const Size(320, 3000),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
