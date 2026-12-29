import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/streaming_slot_preference.dart';
import '../../domain/source/source_list.dart';
import 'online_sources_provider.dart';

/// The installed sources that can play, in the order to try them (see
/// [playingSourceRows]). A removed plugin is not in the list at all.
final playingSourcesProvider = Provider<AsyncValue<List<SourceRowData>>>((ref) {
  final view = ref.watch(onlineSourcesProvider);
  final installed = ref.watch(installedPluginsProvider).value ?? const [];
  final recent = ref.watch(streamingSlotPreferenceProvider);
  return view.whenData(
    (v) => playingSourceRows(
      v.rows,
      installOrder: [for (final row in installed) row.installId],
      recent: recent,
    ),
  );
});
