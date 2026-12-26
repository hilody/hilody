import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/state/store_skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';
import 'package:hilody/src/plugins/domain/skills/catalog_skill_entry.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:material_ui/material_ui.dart';

import '../plugins/support/plugin_fixtures.dart' show FakeStoreOps;
import '../settings/ai/ai_skills_host.dart';
import '../settings/support/settings_host.dart';

const otherRepoUrl = 'https://example.com/skills.json';

String installIdOf(String repoUrl) => storeSkillInstallId(repoUrl, 'run');

StoreSkillPack skillPack({
  String instructions = 'Tìm bài nhanh cho {{artist}}.',
  List<String> tools = const ['search_library'],
  int version = 1,
  String author = 'minhtune',
  String repoUrl = otherRepoUrl,
}) => StoreSkillPack(
  entry: CatalogSkillEntry(
    id: 'run',
    version: version,
    name: 'Nhạc chạy bộ',
    description: 'Chọn nhạc để chạy',
    author: author,
    tools: tools,
    path: Uri.parse('https://example.com/run/SKILL.md'),
    size: 2048,
    sha256: 'a' * 64,
  ),
  repoUrl: repoUrl,
  name: 'Nhạc chạy bộ',
  description: 'Chọn nhạc để chạy',
  instructions: instructions,
  tools: tools,
);

/// The skill as the store lists it; [installed] gives the installed text.
StoreSkillItem skillItem({
  StoreSkillPack? installed,
  StoreItemState? state,
  String repoUrl = otherRepoUrl,
}) {
  final pack = installed ?? skillPack(repoUrl: repoUrl);
  final id = installIdOf(repoUrl);
  return StoreSkillItem(
    installId: id,
    name: pack.name,
    author: pack.entry.author,
    description: pack.description,
    version: pack.entry.version,
    size: pack.entry.size,
    tools: pack.tools,
    state:
        state ??
        (installed == null
            ? StoreItemState.notInstalled
            : StoreItemState.installed),
    repoId: 1,
    repoName: 'Kho bạn bè',
    installed: installed == null
        ? null
        : StoreSkill(
            skill: AiSkill(
              id: id,
              source: SkillSource.store,
              name: installed.name,
              author: installed.entry.author,
              description: installed.description,
              instructions: installed.instructions,
              tools: installed.tools,
            ),
            skillId: 'run',
            repoUrl: repoUrl,
            version: installed.entry.version,
            size: installed.entry.size,
            sha256: installed.entry.sha256,
          ),
    entry: pack.entry,
  );
}

typedef Load = Result<StoreSkillPack, StoreSkillProblem>;

class FakeSkillOps extends StoreSkillOps {
  Future<Load> Function() onLoad = () async => Ok(skillPack());
  Future<StoreSkillResult> Function() onUpdate = () async =>
      const StoreSkillDone(2);
  Future<StoreSkillResult> Function() onInstall = () async =>
      const StoreSkillDone(1);
  int loads = 0;
  final installs = <StoreSkillPack>[];
  final applied = <StoreSkillNeedsReview>[];
  final removed = <String>[];
  final switched = <bool>[];
  Future<List<(String, StoreSkillResult)>> Function() onUpdateAll = () async =>
      const [];

  /// Marks [ids] as being written.
  void writing(Set<String> ids) => state = ids;

  @override
  Future<List<(String, StoreSkillResult)>> updateAll() => onUpdateAll();

  @override
  Future<Load> load(String installId) {
    loads++;
    return onLoad();
  }

  @override
  Future<StoreSkillResult> install(StoreSkillPack pack) {
    installs.add(pack);
    return onInstall();
  }

  @override
  Future<StoreSkillResult> update(String installId) => onUpdate();

  @override
  Future<StoreSkillResult> applyReviewed(StoreSkillNeedsReview review) async {
    applied.add(review);
    return StoreSkillDone(review.pack.entry.version);
  }

  @override
  Future<bool> remove(String installId) async {
    removed.add(installId);
    return true;
  }

  @override
  Future<bool> setShowInSlash(String installId, {required bool show}) async {
    switched.add(show);
    return true;
  }
}

/// A value the test can change while the page is open.
class Held<T> extends Notifier<T> {
  Held(this.first);

  final T first;

  @override
  T build() => first;

  void set(T value) => state = value;
}

late NotifierProvider<Held<List<StoreSkillItem>>, List<StoreSkillItem>>
heldItems;
late NotifierProvider<Held<List<RepoView>>, List<RepoView>> heldRepos;

/// Opens the skill page, or [location], over fakes, in Vietnamese.
Future<SettingsHarness> openSkillPage(
  WidgetTester tester,
  FakeSkillOps ops, {
  List<StoreSkillItem>? items,
  String? lastError,
  StoreSkillNeedsReview? review,
  Size size = const Size(400, 3000),
  double textScale = 1,
  bool settle = true,
  String? location,
  List<RepoView>? repos,
  FakeStoreOps? storeOps,
  bool listed = true,
  Stream<List<SuggestedRepo>>? suggestions,
}) async {
  heldItems = NotifierProvider(() => Held(items ?? [skillItem()]));
  heldRepos = NotifierProvider(() => Held(repos ?? const []));
  final h = await pumpSettings(
    tester,
    location: '/',
    size: size,
    textScale: textScale,
    locale: const Locale('vi'),
    scaffold: true,
    overrides: [
      ...SkillDb().overrides,
      storeSkillOpsProvider.overrideWith(() => ops),
      storeSkillsProvider.overrideWith((ref) async => const []),
      storeSkillItemsProvider.overrideWith(
        (ref) => listed
            ? AsyncData(ref.watch(heldItems))
            : const AsyncLoading<List<StoreSkillItem>>(),
      ),
      storeOpsProvider.overrideWithValue(storeOps ?? FakeStoreOps()),
      repoViewsProvider.overrideWith((ref) => AsyncData(ref.watch(heldRepos))),
      suggestedReposProvider.overrideWith(
        (ref) => suggestions ?? Stream.value(const <SuggestedRepo>[]),
      ),
      installedPluginsProvider.overrideWith((ref) => Stream.value(const [])),
      pluginReposProvider.overrideWith(
        (ref) => Stream.value([
          PluginRepoRow(
            id: 1,
            url: otherRepoUrl,
            name: 'Kho bạn bè',
            lastError: lastError,
            addedAt: 1,
            addressClass: 'public',
          ),
        ]),
      ),
    ],
  );
  // `go` builds the pages above it too, as in the app.
  h.router.go(
    location ?? SkillPaths.page((items?.firstOrNull ?? skillItem()).installId),
    extra: review,
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }
  return h;
}

String locationOf(SettingsHarness h) =>
    h.router.routerDelegate.currentConfiguration.last.matchedLocation;
