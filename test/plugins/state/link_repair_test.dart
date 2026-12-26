import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../data/install_test_support.dart' show InstallHarness;
import '../data/services_test_support.dart' show served;
import '../domain/plugin_test_support.dart';
import 'state_test_support.dart';

void main() {
  late StateHarness h;
  tearDown(() => h.dispose());

  test('a link repair that adds hosts reads the link again', () async {
    var zip = InstallHarness.zipOf();
    h = StateHarness(fetch: (_) async => served(zip));
    await h.started();
    final ops = h.container.read(installOpsProvider);
    Future<HeldPackage> held(PrepareOperation op) async =>
        ((await op.result) as Ok<HeldPackage, PrepareFailure>).value;
    final first = await held(ops.prepareLink('https://x.example.com/p.zip'));
    final id = first.installId;
    await ops.install(first.token);
    final row = (await h.container.read(pluginRowsProvider).liveById(id))!;
    await h.container
        .read(pluginFilesProvider)
        .deleteFolder(id, row.packageDir!);
    await h.settled(installedPluginsProvider);

    zip = InstallHarness.zipOf(
      version: 4,
      hosts: ['music.example.com', 'new.example.com'],
    );
    expect(await ops.repair(id), isA<InstallNeedsReview>());
    final reviewed = await held(ops.prepareUpdate(id));
    expect(reviewed.review, isA<UpdateReview>());

    // The link now serves another plugin: it is not offered as this one.
    zip = InstallHarness.zipOf(manifest: withMeta((m) => m['name'] = 'Other'));
    expect((await ops.prepareUpdate(id).result as Err).error, isA<EntryGone>());
    zip = InstallHarness.zipOf(version: 4);
    expect(await ops.install(reviewed.token), isA<Installed>());
  });
}
