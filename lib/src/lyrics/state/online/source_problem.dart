import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_run_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/online/lyrics_source.dart';

/// Why the plugin [installId] cannot be asked now, and until when it is
/// paused. Most severe first: a manifest that no longer parses, a required
/// field without a value, a pause. Both null when it can be asked. The same
/// rule for lyrics plugins and for streaming plugins with lyrics.
(SourceProblem?, DateTime?) sourceProblemOf(Ref ref, String installId) {
  final pausedUntil = ref.watch(pluginPauseProvider(installId));
  final statusValue = ref.watch(pluginConfigStatusProvider(installId));
  final status = statusValue.value;
  final SourceProblem? problem;
  if (statusValue.hasError || (status != null && status.manifest == null)) {
    problem = SourceProblem.broken;
  } else if (status != null && status.missingRequired.isNotEmpty) {
    problem = SourceProblem.needsConfig;
  } else if (pausedUntil != null) {
    problem = SourceProblem.paused;
  } else {
    problem = null;
  }
  return (problem, pausedUntil);
}

/// [sourceProblemOf] for a widget that has no [Ref] of its own.
final sourceProblemProvider = Provider.autoDispose
    .family<(SourceProblem?, DateTime?), String>(sourceProblemOf);
