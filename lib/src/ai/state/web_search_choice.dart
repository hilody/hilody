import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/tables.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/state/plugin_store_providers.dart';
import 'ai_settings_providers.dart';

/// The installed web plugins and the id the user picked (`ai.web_plugin`),
/// read at this moment.
Future<({List<PluginRow> installed, String? stored})> readWebPlugins(
  Ref ref,
) async {
  final stored = ref.read(aiWebPluginProvider);
  final live = await ref.read(pluginRowsProvider).live();
  return (
    installed: [
      for (final row in live)
        if (row.kind == PluginKind.web.wire) row,
    ],
    stored: stored,
  );
}
