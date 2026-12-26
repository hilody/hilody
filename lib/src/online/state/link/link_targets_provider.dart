import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/host_rules.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/link/link_pattern_match.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/link/pasted_link.dart';
import '../source/online_sources_provider.dart';
import 'link_pattern_provider.dart';

/// A page address and the install whose page it was opened from.
typedef LinkTargetsKey = ({String url, String openerId});

/// A plugin that can open a link. [ownSite]: the link's host is one the user
/// agreed to for this plugin; a caller asks before handing it a link of any
/// other site. [locked]: held back by the Free rule.
typedef LinkTarget = ({
  String installId,
  String name,
  bool ownSite,
  bool locked,
});

/// The installed streaming plugins that take [LinkTargetsKey.url]: they offer
/// `resolve` and their link pattern matches. The opener comes first, then
/// install order. Patterns run one at a time; `resolve` never runs. Nothing
/// is logged here, the address and the patterns are private.
///
/// No debounce: the caller watches a key only once its address has settled.
/// Dropping the key cuts the running match and starts no other.
final linkTargetsProvider = FutureProvider.autoDispose
    .family<List<LinkTarget>, LinkTargetsKey>((ref, key) async {
      final link = checkPastedLink(key.openerId, key.url);
      if (link == null) return const [];
      final handle = LinkMatchHandle();
      ref.onDispose(handle.cancel);
      final rows = ref.watch(pluginRowsProvider);
      final matcher = ref.watch(linkMatcherProvider);
      final installed = await ref.watch(installedPluginsProvider.future);
      if (!ref.mounted) return const [];
      final host = Uri.parse(link.normalized).host;
      final ordered = [
        ...installed.where((r) => r.installId == key.openerId),
        ...installed.where((r) => r.installId != key.openerId),
      ];
      final targets = <LinkTarget>[];
      for (final row in ordered) {
        if (row.pluginKind != PluginKind.streaming) continue;
        final manifest = rows.manifestOf(row);
        final pattern = manifest?.regexp;
        if (manifest == null || pattern == null || pattern.isEmpty) continue;
        if (!OnlineCapabilities.fromScripts(manifest.scripts.keys).resolve) {
          continue;
        }
        final matched = await matcher(pattern, link.normalized, handle: handle);
        if (!ref.mounted) return const [];
        if (!matched) continue;
        targets.add((
          installId: row.installId,
          name: row.name,
          // The plugin's own claim, reviewed by nobody: only a hint for whether
          // to ask before handing it the link.
          ownSite: _covers(manifest.hosts, host),
          locked: ref.watch(onlineSourceLockedProvider(row.installId)),
        ));
      }
      return targets;
    });

/// Whether a declared entry matches [host]. A mobile `m.x` also counts as
/// `x` and `www.x`.
bool _covers(List<String> declared, String host) {
  final names = [
    host,
    if (host.startsWith('m.')) ...[
      host.substring(2),
      'www.${host.substring(2)}',
    ],
  ];
  return declared
      .map(HostPattern.tryParse)
      .nonNulls
      .any((pattern) => names.any(pattern.matches));
}
