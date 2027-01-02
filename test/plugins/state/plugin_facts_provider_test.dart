import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/plugin_review_provider.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/facts/package_changes.dart';
import 'package:hilody/src/plugins/domain/facts/package_facts.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/update_diff.dart';
import 'package:hilody/src/plugins/domain/package/plugin_package.dart';
import 'package:hilody/src/plugins/state/plugin_facts_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../data/store_test_support.dart';
import 'state_test_support.dart';

const _update = UpdateReview(
  UpdateDiff(versionOrder: VersionOrder.newer, kindChange: KindChange.none),
);

void main() {
  late StateHarness h;
  final id = testInstallId();
  setUp(() async {
    h = StateHarness();
    await h.started();
  });
  tearDown(() => h.dispose());

  final old = packageOf(null, {'src/extra.js': "fetch('https://a.com')"});
  final next = packageOf(null, {
    'src/extra.js': "fetch('https://a.com'); emit(1); f('https://new.com')",
  });

  Future<void> install(PluginPackage package) async {
    final dir = await h.container.read(pluginFilesProvider).write(id, package);
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          id,
          draftOf(package, dir),
          const PluginSource.link('https://x.example.com/a.zip'),
        );
  }

  HeldPackage heldPackage(PackageReview review) => HeldPackage(
    token: 't',
    package: next,
    installId: id,
    source: const FileHeldSource('demo.zip'),
    review: review,
    snapshot: null,
  );

  Future<PackageFactsView?> held(PackageReview review) {
    final provider = heldFactsProvider(heldPackage(review));
    h.addListener(h.container.listen(provider, (_, _) {}));
    return h.container.read(provider.future);
  }

  test('a fresh install has facts and nothing to compare', () async {
    final view = (await held(const InstallReview()))!;
    expect(view.facts.hosts.keys, containsAll(['a.com', 'new.com']));
    expect(view.sha256, next.sha256);
    expect(view.changes, isNull);
  });

  test('an update is compared with the installed package', () async {
    await install(old);
    final changes = (await held(_update))!.changes!;
    expect(changes.files, {'src/extra.js': FileChange.changed});
    expect(changes.newHosts, ['new.com']);
    expect(changes.newApis, [PluginApi.emit]);
  });

  test('an update still has its facts when the old folder is gone', () async {
    await install(old);
    Directory('${h.dir.path}/plugins/$id').deleteSync(recursive: true);
    final view = (await held(_update))!;
    expect(view.facts.hosts, contains('new.com'));
    expect(view.changes, isNull);
  });

  test(
    'the review of an update is about the new and the old package',
    () async {
      await install(old);
      final provider = heldReviewSubjectProvider(heldPackage(_update));
      h.addListener(h.container.listen(provider, (_, _) {}));
      final subject = (await h.container.read(provider.future))!;
      expect(subject.installId, id);
      expect(subject.name, next.manifest.name);
      expect(subject.version, next.manifest.version);
      expect(subject.sha256, next.sha256);
      expect(subject.package.scripts, next.scripts);
      expect(subject.installed!.scripts, old.scripts);
      expect(subject.changes!.newHosts, ['new.com']);
    },
  );

  test('the review of an installed plugin reads its folder', () async {
    await install(old);
    final row = (await h.container.read(pluginRowsProvider).liveById(id))!;
    final provider = installedReviewSubjectProvider(row);
    h.addListener(h.container.listen(provider, (_, _) {}));
    final subject = (await h.container.read(provider.future))!;
    expect(subject.sha256, old.sha256);
    expect(subject.package.scripts, old.scripts);
    expect(subject.installed, isNull);
    expect(subject.changes, isNull);
  });

  test('an installed plugin is read from its folder; null when gone', () async {
    await install(old);
    final row = (await h.container.read(pluginRowsProvider).liveById(id))!;
    final provider = installedFactsProvider(row);
    final sub = h.container.listen(provider, (_, _) {});
    final view = (await h.container.read(provider.future))!;
    expect(view.facts.hosts, contains('a.com'));
    expect(view.sha256, old.sha256);
    sub.close();

    await h.container
        .read(pluginFilesProvider)
        .deleteFolder(id, row.packageDir!);
    h.container.invalidate(provider);
    h.addListener(h.container.listen(provider, (_, _) {}));
    expect(await h.container.read(provider.future), isNull);
  });
}
