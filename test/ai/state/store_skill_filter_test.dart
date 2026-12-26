import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/state/store_skill_filter.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';

StoreSkillItem _item(
  String name, {
  String description = '',
  String author = 'an',
  List<String> tools = const [],
  StoreItemState state = StoreItemState.notInstalled,
  int repoId = 1,
  String repoName = 'Kho một',
}) => StoreSkillItem(
  installId: name,
  name: name,
  author: author,
  description: description,
  version: 1,
  size: 10,
  tools: tools,
  state: state,
  repoId: repoId,
  repoName: repoName,
  installed: state == StoreItemState.notInstalled
      ? null
      : StoreSkill(
          skill: AiSkill(
            id: name,
            source: SkillSource.store,
            name: name,
            author: author,
            description: description,
            instructions: 'x',
            tools: tools,
          ),
          skillId: name,
          repoUrl: 'https://example.com/$repoId.json',
          version: 1,
          size: 10,
          sha256: 'a' * 64,
        ),
);

RepoView _repo(int id, {int skills = 1, int newer = 0, String? error}) =>
    RepoView(
      id: id,
      name: 'Kho $id',
      url: 'https://example.com/$id.json',
      pluginCount: skills == 0 ? 2 : 0,
      skinCount: 0,
      skillCount: skills,
      newerSkillCount: newer,
      errorKind: error,
    );

final _items = [
  _item(
    'Nhạc cho buổi chạy',
    description: 'Đúng thời lượng',
    tools: ['create_playlist'],
  ),
  _item(
    'Học tiếng Anh',
    author: 'bình',
    tools: ['web_search'],
    state: StoreItemState.installed,
    repoId: 2,
    repoName: 'Kho bạn bè',
  ),
  _item('Dọn playlist', state: StoreItemState.updateAvailable),
];

ProviderContainer _container({
  List<RepoView>? repos,
  List<StoreSkillItem>? items,
}) {
  final container = ProviderContainer(
    overrides: [
      storeSkillItemsProvider.overrideWithValue(AsyncData(items ?? _items)),
      repoViewsProvider.overrideWithValue(
        AsyncData(repos ?? [_repo(1), _repo(2)]),
      ),
      skillToolChangesDataProvider.overrideWithValue(
        (name) => name == 'create_playlist',
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

StoreSkillView _view(ProviderContainer c, [StoreSkillFilter? filter]) {
  if (filter != null) c.read(storeSkillFilterProvider.notifier).set(filter);
  return c.read(storeSkillViewProvider).requireValue;
}

List<String> _names(StoreSkillView view) => [
  for (final item in [...view.updates, ...view.installed, ...view.notInstalled])
    item.name,
];

void main() {
  test('three blocks', () {
    final view = _view(_container());
    expect(view.updates.single.name, 'Dọn playlist');
    expect(view.installed.single.name, 'Học tiếng Anh');
    expect(view.notInstalled.single.name, 'Nhạc cho buổi chạy');
  });

  test('search needs no marks and reads description and repository', () {
    final c = _container();
    for (final (query, name) in [
      ('chay', 'Nhạc cho buổi chạy'),
      ('CHẠY', 'Nhạc cho buổi chạy'),
      ('thoi luong', 'Nhạc cho buổi chạy'),
      ('ban be', 'Học tiếng Anh'),
      ('binh hoc', 'Học tiếng Anh'),
    ]) {
      expect(_names(_view(c, StoreSkillFilter(query: query))), [name]);
    }
    expect(
      _view(c, const StoreSkillFilter(query: 'chay binh')).noMatch,
      isTrue,
    );
  });

  test('each Lọc group narrows the list', () {
    final c = _container();
    expect(
      _names(
        _view(c, const StoreSkillFilter(states: {SkillStateChip.installed})),
      ),
      ['Dọn playlist', 'Học tiếng Anh'],
    );
    expect(
      _names(
        _view(c, const StoreSkillFilter(states: {SkillStateChip.updatable})),
      ),
      ['Dọn playlist'],
    );
    expect(
      _names(_view(c, const StoreSkillFilter(risks: {SkillRiskChip.write}))),
      ['Nhạc cho buổi chạy'],
    );
    // A name Hilody does not have changes nothing.
    expect(
      _names(_view(c, const StoreSkillFilter(risks: {SkillRiskChip.read}))),
      ['Dọn playlist', 'Học tiếng Anh'],
    );
    expect(_names(_view(c, const StoreSkillFilter(authors: {'bình'}))), [
      'Học tiếng Anh',
    ]);
    expect(_names(_view(c, const StoreSkillFilter(repoIds: {2}))), [
      'Học tiếng Anh',
    ]);
  });

  test('offline keeps the installed skills only', () {
    final down = RepoError.network.name;
    final view = _view(
      _container(repos: [_repo(1, error: down), _repo(2, error: down)]),
    );
    expect(view.isOffline, isTrue);
    expect(view.notInstalled, isEmpty);
    expect(view.installedCount, 2);
    expect(view.installed, hasLength(1));
  });

  test('one repository down hides nothing', () {
    final view = _view(
      _container(
        repos: [_repo(1, error: RepoError.network.name), _repo(2, newer: 3)],
      ),
    );
    expect(view.isOffline, isFalse);
    expect(view.shownCount, 3);
    expect(view.needsNewerAppCount, 3);
  });

  test('a repository of plugins only is no skill repository', () {
    final view = _view(
      _container(repos: [_repo(1, skills: 0)], items: const []),
    );
    expect(view.skillRepoCount, 0);
    expect(view.totalRepoCount, 1);
    expect(view.isBare, isTrue);
  });
}
