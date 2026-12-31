import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/store_skill_rows.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/ai/state/store_skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/services_test_support.dart';
import '../../plugins/fixtures/catalog_support.dart';
import '../../support/test_app_paths.dart';
import '../support/stand_in_chat_core.dart';

// Address literals: the address guard then looks nothing up on the network.
const _repoA = 'https://93.184.216.34/x.json';
const _repoB = 'https://93.184.216.35/x.json';

final _fixtureSkins = (jsonDecode(
  File('test/plugins/fixtures/skins/skins.json').readAsStringSync(),
) as Map<String, Object?>)['skins'];

/// One skill a fake repository lists.
class _Skill {
  _Skill(
    this.id, {
    this.version = 1,
    this.tools = const ['search_library'],
    this.body = 'Do it.',
    this.dir = 'v',
  });

  final String id;
  final int version;
  final List<String> tools;
  final String body;

  /// Where the file is; a new one is a moved file.
  final String dir;

  Uint8List get bytes => Uint8List.fromList(
    utf8.encode(
      [
        '---',
        'name: $id',
        'description: About $id',
        'allowed-tools: ${tools.join(' ')}',
        '---',
        '',
        body,
        '',
      ].join('\n'),
    ),
  );

  Map<String, Object?> get json => {
    'id': id,
    'schema': 1,
    'version': version,
    // A file without a display name is shown by its slug, capitalised.
    'name': '${id[0].toUpperCase()}${id.substring(1)}',
    'description': 'About $id',
    'tools': tools,
    'path': '$dir/$id/SKILL.md',
    'size': bytes.length,
    'sha256': '${sha256.convert(bytes)}',
  };
}

/// The repositories as the network serves them, apart from what the app has
/// stored of them.
class _Web {
  _Web() {
    fetcher = FakeFetcher((uri) async {
      await hold?.future;
      final repo = '${uri.origin}/x.json';
      if (uri.path == '/x.json') {
        final catalog = catalogs[repo];
        return catalog == null
            ? failed(FetchFailureKind.network)
            : served(catalog, url: uri);
      }
      final failure = failures['$uri'];
      if (failure != null) return Err(failure);
      final file = files['$uri'];
      return file == null
          ? const Err(FetchFailure(FetchFailureKind.badStatus, status: 404))
          : served(file, url: uri);
    });
  }

  late final FakeFetcher fetcher;
  final catalogs = <String, Uint8List>{};
  final files = <String, Uint8List>{};
  final failures = <String, FetchFailure>{};
  Completer<void>? hold;

  int get downloads =>
      fetcher.calls.where((c) => c.policy == NetPolicy.skill).length;
  int get refreshes =>
      fetcher.calls.where((c) => c.policy == NetPolicy.repo).length;

  static String url(String repo, _Skill s) =>
      '${Uri.parse(repo).origin}/${s.dir}/${s.id}/SKILL.md';
}

TestAppPaths _tempPaths() {
  final dir = tempDir();
  addTearDown(() => dir.deleteSync(recursive: true));
  return TestAppPaths.under(dir);
}

class _World {
  _World() {
    db = openTestDb();
    addTearDown(db.close);
    container = ProviderContainer.test(
      overrides: [
        chatCoreProvider.overrideWithValue(StandInChatCore()),
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(_tempPaths()),
        pluginFetcherProvider.overrideWithValue(web.fetcher),
      ],
    );
    container.listen(storeSkillOpsProvider, (_, _) {});
  }

  final web = _Web();
  late final AppDatabase db;
  late final ProviderContainer container;
  final _ids = <String, int>{};

  StoreSkillOps get ops => container.read(storeSkillOpsProvider.notifier);
  StoreSkillRows get rows => container.read(storeSkillRowsProvider);

  /// What the network serves from now on.
  void publish(List<_Skill> skills, {String repo = _repoA}) {
    web.catalogs[repo] = jsonBytes({
      // A mixed repository: a plugin and skins beside the skills.
      ...catalogJson([entryJson()]),
      'skins': _fixtureSkins,
      'skills': [for (final s in skills) s.json],
    });
    for (final s in skills) {
      web.files[_Web.url(repo, s)] = s.bytes;
    }
  }

  /// Publishes and has the app store that catalog, as a refresh would.
  Future<void> list(List<_Skill> skills, {String repo = _repoA}) async {
    publish(skills, repo: repo);
    final repos = container.read(pluginRepoRowsProvider);
    final id = _ids[repo];
    final text = utf8.decode(web.catalogs[repo]!);
    if (id == null) {
      _ids[repo] = (await repos.add(
        url: repo,
        name: repo,
        catalogJson: text,
        addressKind: AddressKind.public,
        now: 0,
      )).$2!;
    } else {
      await repos.saveCatalog(
        id,
        name: repo,
        catalogJson: text,
        addressKind: AddressKind.public,
        now: 0,
      );
    }
  }

  Future<StoreSkillPack> pack(String id, {String repo = _repoA}) async =>
      switch (await ops.load(storeSkillInstallId(repo, id))) {
        Ok(:final value) => value,
        Err(:final error) => fail('$error'),
      };

  Future<String> install(_Skill skill, {String repo = _repoA}) async {
    await list([skill], repo: repo);
    expect(
      await ops.install(await pack(skill.id, repo: repo)),
      isA<StoreSkillDone>(),
    );
    return storeSkillInstallId(repo, skill.id);
  }
}

String _id(String skillId) => storeSkillInstallId(_repoA, skillId);

Matcher _failed(StoreSkillProblem problem) =>
    isA<StoreSkillFailed>().having((f) => f.problem, 'problem', problem);

Matcher _done(int version) =>
    isA<StoreSkillDone>().having((d) => d.version, 'version', version);

void main() {
  test('list, download, install, update and remove', () async {
    final w = _World();
    // Added and refreshed by the app's own services; only the network is fake.
    w.publish([_Skill('run')]);
    final services = w.container.read(pluginServicesProvider);
    expect(await services.repos.add(_repoA), isA<RepoAdded>());
    final repo = (await w.container.read(pluginRepoRowsProvider).all()).single;
    final catalog = services.catalogs.catalogOf(repo)!;
    expect(catalog.entries, hasLength(1));
    expect(catalog.skins, isNotEmpty);
    expect(catalog.skills, hasLength(1));
    Future<List<StoreSkillItem>> items() async {
      await w.container.read(storeSkillsProvider.future);
      await w.container.read(pluginReposProvider.future);
      return w.container.read(storeSkillItemsProvider).requireValue;
    }

    w.container.listen(storeSkillItemsProvider, (_, _) {});
    expect((await items()).single.state, StoreItemState.notInstalled);

    final pack = await w.pack('run');
    expect(await w.ops.install(pack), _done(1));
    expect(w.web.downloads, 1);
    expect((await w.rows.byId(_id('run')))!.skill.instructions, 'Do it.');
    expect((await items()).single.state, StoreItemState.installed);

    w.publish([_Skill('run', version: 2, body: 'Do it well.')]);
    await services.refresher.refresh(repo.id);
    await pumpEventQueue();
    final listed = (await items()).single;
    expect(listed.state, StoreItemState.updateAvailable);
    expect(listed.version, 1);

    expect(await w.ops.update(_id('run')), _done(2));
    expect((await items()).single.state, StoreItemState.installed);
    expect(await w.ops.update(_id('run')), _failed(.alreadyNewest));
    expect(w.web.downloads, 2);

    expect(await w.ops.remove(_id('run')), isTrue);
    expect((await items()).single.state, StoreItemState.notInstalled);
    expect(w.container.read(storeSkillOpsProvider), isEmpty);
  });

  test(
    'a new tool, or new words of a skill that edits, is shown first',
    () async {
      for (final (first, next) in [
        (
          _Skill('run'),
          _Skill(
            'run',
            version: 2,
            tools: ['search_library', 'get_track_info'],
          ),
        ),
        (
          _Skill('run', tools: ['create_playlist']),
          _Skill('run', version: 2, tools: ['create_playlist'], body: 'New.'),
        ),
      ]) {
        final w = _World();
        final id = await w.install(first);
        await w.list([next]);
        final review = await w.ops.update(id) as StoreSkillNeedsReview;
        expect(review.fromVersion, 1);
        expect((await w.rows.byId(id))!.version, 1);

        // A still newer one does not replace what the user saw.
        await w.list([_Skill('run', version: 3, body: 'Other.')]);
        expect(await w.ops.applyReviewed(review), _done(2));
        expect(w.web.downloads, 2);
        expect(
          (await w.rows.byId(id))!.skill.instructions,
          review.pack.instructions,
        );
      }
    },
  );

  test('a skill removed while being asked about stays removed', () async {
    final w = _World();
    final id = await w.install(_Skill('run'));
    await w.list([
      _Skill('run', version: 2, tools: ['search_library', 'get_track_info']),
    ]);
    final review = await w.ops.update(id) as StoreSkillNeedsReview;
    await w.ops.remove(id);
    expect(await w.ops.applyReviewed(review), _failed(.gone));
    expect(await w.rows.all(), isEmpty);
  });

  test('each download failure has its problem', () async {
    final w = _World();
    final skill = _Skill('run');
    await w.list([skill]);
    FetchFailure status(int code) =>
        FetchFailure(FetchFailureKind.badStatus, status: code);
    for (final (failure, problem) in <(FetchFailure, StoreSkillProblem)>[
      (const FetchFailure(FetchFailureKind.network), .network),
      (const FetchFailure(FetchFailureKind.timeout), .network),
      (const FetchFailure(FetchFailureKind.cancelled), .network),
      (status(429), .network),
      (status(503), .network),
      (status(404), .notFound),
      (status(410), .notFound),
      (status(403), .refused),
      (const FetchFailure(FetchFailureKind.blockedAddress), .refused),
      (const FetchFailure(FetchFailureKind.invalidUrl), .refused),
      (const FetchFailure(FetchFailureKind.tooLarge), .changed),
    ]) {
      w.web.failures[_Web.url(_repoA, skill)] = failure;
      final result = await w.ops.load(_id('run'));
      expect(
        (result as Err<StoreSkillPack, StoreSkillProblem>).error,
        problem,
        reason: '$failure',
      );
    }
    w.web.failures.clear();
    w.web.fetcher.answer = (_) => throw StateError('broken');
    final broken = await w.ops.load(_id('run'));
    expect(
      (broken as Err<StoreSkillPack, StoreSkillProblem>).error,
      StoreSkillProblem.storage,
    );
  });

  test('an old catalog is read again once', () async {
    for (final next in [
      _Skill('run', version: 2, body: 'Changed.'),
      _Skill('run', version: 2, dir: 'moved'),
    ]) {
      final w = _World();
      final old = _Skill('run');
      await w.list([old]);
      w.web.files.clear();
      w.publish([next]);
      expect((await w.pack('run')).entry.version, 2);
      expect(w.web.downloads, 2);
      expect(w.web.refreshes, 1);
    }

    // Still wrong after the refresh: two downloads, no third.
    final w = _World();
    await w.list([_Skill('run')]);
    w.web.files.clear();
    final again = await w.ops.load(_id('run'));
    expect(
      (again as Err<StoreSkillPack, StoreSkillProblem>).error,
      StoreSkillProblem.notFound,
    );
    expect(w.web.downloads, 2);

    // The refresh fails: the first answer stands.
    w.web.catalogs.clear();
    final offline = await w.ops.load(_id('run'));
    expect(
      (offline as Err<StoreSkillPack, StoreSkillProblem>).error,
      StoreSkillProblem.notFound,
    );
    expect(w.web.downloads, 3);
  });

  test('update all goes on past a failed skill', () async {
    final w = _World();
    final names = ['a', 'b', 'c'];
    await w.list([for (final n in names) _Skill(n)]);
    for (final n in names) {
      await w.ops.install(await w.pack(n));
    }
    final next = [for (final n in names) _Skill(n, version: 2)];
    await w.list(next);
    // The write of the middle one throws.
    await w.db.customStatement(
      'CREATE TRIGGER no_b BEFORE UPDATE ON ai_store_skills '
      "WHEN old.skill_id = 'b' BEGIN SELECT RAISE(ABORT, 'no'); END",
    );
    final results = await w.ops.updateAll();
    expect([for (final r in results) r.$1], [_id('a'), _id('b'), _id('c')]);
    expect(results[0].$2, _done(2));
    expect(results[1].$2, _failed(.storage));
    expect(results[2].$2, _done(2));
  });

  test('presses share a run, a removal does not wait for one', () async {
    final w = _World();
    final id = await w.install(_Skill('run'));
    final installed = await w.pack('run');
    await w.list([_Skill('run', version: 2)]);
    expect(await w.ops.install(installed), _done(1));

    final before = w.web.downloads;
    w.web.hold = Completer();
    final first = w.ops.update(id);
    final second = w.ops.update(id);
    expect(w.container.read(storeSkillOpsProvider), {id});
    await pumpEventQueue();
    // Another kind of job does not get the running update.
    expect(await w.ops.install(installed), _done(1));
    expect(await w.ops.remove(id), isTrue);
    w.web.hold!.complete();
    expect(await first, _failed(.gone));
    expect(await second, _failed(.gone));
    expect(w.web.downloads, before + 1);
    expect(await w.rows.all(), isEmpty);
    expect(w.container.read(storeSkillOpsProvider), isEmpty);
  });

  test('two repositories with one id are two skills', () async {
    final w = _World();
    await w.list([_Skill('run')]);
    await w.list([_Skill('run', body: 'Other.')], repo: _repoB);
    await w.ops.install(await w.pack('run', repo: _repoB));
    w.container.listen(storeSkillItemsProvider, (_, _) {});
    await w.container.read(storeSkillsProvider.future);
    await w.container.read(pluginReposProvider.future);
    final items = w.container.read(storeSkillItemsProvider).requireValue;
    expect(
      {for (final i in items) i.installId: i.state},
      {
        storeSkillInstallId(_repoB, 'run'): StoreItemState.installed,
        _id('run'): StoreItemState.notInstalled,
      },
    );
  });

  test('the list follows a write at once and fails at once', () async {
    final w = _World();
    final id = await w.install(_Skill('run'));
    w.container.listen(storeSkillsProvider, (_, _) {});
    expect(await w.container.read(storeSkillsProvider.future), hasLength(1));
    await w.ops.remove(id);
    expect(await w.container.read(storeSkillsProvider.future), isEmpty);

    await w.db.customStatement('DROP TABLE ai_store_skills');
    w.container.invalidate(storeSkillsProvider);
    await expectLater(
      // A retried read would still be pending: Riverpod waits about 38 s.
      w.container
          .read(storeSkillsProvider.future)
          .timeout(const Duration(seconds: 5)),
      throwsA(allOf(isA<Exception>(), isNot(isA<TimeoutException>()))),
    );
    await expectLater(w.ops.updateAll(), throwsA(isA<Exception>()));
    expect(await w.ops.remove(id), isFalse);
  });
}
