import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../data/install_test_support.dart';

class _BrokenRows extends PluginRows {
  _BrokenRows(super.db);

  @override
  Future<PluginRow?> liveById(String installId) => throw StateError('broken');
}

void main() {
  test('an update that wrote but cannot read back still answers', () async {
    final h = InstallHarness();
    addTearDown(h.dispose);
    final repo = await h.addRepo({'netease': {}});
    final id = await h.installFromRepo(repo, 'netease');
    await h.setCatalog(repo, {
      'netease': {'version': 4},
    });
    h.zips['https://cdn.example.com/netease/plugin.zip'] = InstallHarness.zipOf(
      version: 4,
    );
    final container = ProviderContainer(
      overrides: [
        pluginActionsProvider.overrideWithValue(h.actions),
        pluginRowsProvider.overrideWithValue(_BrokenRows(h.db)),
      ],
    );
    addTearDown(container.dispose);

    final run = await container.read(installOpsProvider).update(id);

    expect(run.result, isA<Installed>());
    expect(run.version, isNull);
  });
}
