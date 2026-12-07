import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/data/install/plugin_actions.dart';
import 'package:kanaru/src/plugins/data/install/remover.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/domain/package/plugin_kind.dart';
import 'package:kanaru/src/plugins/state/install_ops.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../online/tracks/tracks_test_support.dart';

/// Only the summary of the remove dialog: the rest of the actions is unused.
class _Remover implements PluginRemover {
  @override
  Future<RemoveSummary?> removeSummary(String installId) async => RemoveSummary(
    installId: installId,
    name: 'Audius',
    kind: PluginKind.streaming,
    configValues: 0,
    customChoices: 0,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Actions implements PluginActions {
  @override
  PluginRemover get remover => _Remover();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  for (final (name, source, repo) in [
    ('repository', repoSource, true),
    ('file', const PluginSource.file('a.zip'), false),
    ('link', const PluginSource.link('https://x.example/a.zip'), false),
  ]) {
    test('a $name install says fromRepository $repo in the preview', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final rows = PluginRows(db);
      final row = await installStreaming(rows, source: source);
      final container = ProviderContainer(
        overrides: [
          pluginRowsProvider.overrideWithValue(rows),
          pluginActionsProvider.overrideWithValue(_Actions()),
        ],
      );
      addTearDown(container.dispose);

      final preview = await container
          .read(installOpsProvider)
          .removePreview(row.installId);

      expect(preview, isNotNull);
      expect(preview!.fromRepository, repo);
      expect(preview.kind, PluginKind.streaming);
    });
  }
}
