import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_actions_provider.dart';
import '../../domain/source/source_list.dart';
import 'online_source_prefs_provider.dart';
import 'online_sources_view.dart';

/// The streaming plugins as the sources list (see [buildSourcesView]).
final onlineSourcesProvider = Provider<AsyncValue<OnlineSourcesView>>(
  (ref) => buildSourcesView(ref.watch, ref.watch(onlineSourcePrefsProvider)),
);

/// The source shown as current; null while loading or with none usable.
final currentOnlineSourceProvider = Provider<String?>(
  (ref) => ref.watch(onlineSourcesProvider.select((v) => v.value?.currentId)),
);

/// True only when the list and the activity are known and [installId] is
/// locked; false while either loads or failed, so a pending read never sends
/// the user away.
final onlineSourceLockedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  installId,
) {
  final activityKnown = ref.watch(
    pluginActivityProvider.select((a) => a.hasValue),
  );
  if (!activityKnown) return false;
  return ref.watch(
    onlineSourcesProvider.select(
      (v) => v.value?.lockedIds.contains(installId) ?? false,
    ),
  );
});
