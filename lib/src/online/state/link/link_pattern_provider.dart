import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/link/link_pattern_match.dart';

/// The matcher the link pipeline uses; tests replace it.
final linkMatcherProvider = Provider<LinkMatcher>((ref) => matchLinkPattern);

/// The link pattern (`metadata.regexp`) of the streaming plugin [installId];
/// null when it is missing, not streaming, unreadable or has none. Watching
/// it restarts a pipeline when a plugin update changes the pattern.
final linkPatternProvider = Provider.autoDispose.family<String?, String>((
  ref,
  installId,
) {
  final row = ref.watch(installedPluginProvider(installId)).value;
  if (row == null || row.kind != PluginKind.streaming.wire) return null;
  final pattern = ref.watch(pluginRowsProvider).manifestOf(row)?.regexp;
  return pattern == null || pattern.isEmpty ? null : pattern;
});
