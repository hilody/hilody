import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../plugins/state/plugin_services_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/lookup/link_rule_inputs.dart';
import '../../domain/tracks/cover_rule.dart';

final _log = Logger('online.copy_link');

final linkRuleInputsProvider = Provider<LinkRuleInputs>(
  (ref) => LinkRuleInputs(
    ref.watch(pluginRowsProvider),
    ref.watch(pluginConfigStoreProvider),
    ref.watch(pluginStorageStoreProvider),
  ),
);

/// Whether the link (second of the key) of install (first) may be copied: it
/// passes the rule that decides what may be stored, so no key or setting of
/// the plugin reaches the clipboard. A read that fails answers false.
final copyableLinkProvider = FutureProvider.autoDispose
    .family<bool, (String installId, String url)>((ref, key) async {
      try {
        final rule = await ref.read(linkRuleInputsProvider).read(key.$1);
        if (rule == null) return false;
        return persistableCoverUrl(
              key.$2,
              manifestHosts: rule.manifestHosts,
              configValues: rule.configValues,
            ) !=
            null;
      } on Object catch (e) {
        // The type only: a message may hold a setting.
        _log.warning('link rule read failed: ${e.runtimeType}');
        return false;
      }
    });

/// [copyableLinkProvider] read once: false for a missing [url].
Future<bool> readLinkCopyable(
  ProviderContainer container,
  String installId,
  String? url,
) async {
  if (url == null) return false;
  final sub = container.listen(
    copyableLinkProvider((installId, url)).future,
    (_, _) {},
  );
  try {
    return await sub.read();
  } finally {
    sub.close();
  }
}
