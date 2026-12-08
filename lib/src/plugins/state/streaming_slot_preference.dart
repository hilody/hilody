import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/domain/setting.dart';
import '../../platform/state/settings_providers.dart';
import '../domain/install/recent_sources.dart';

/// Install ids of the streaming plugins the user used last, newest first, at
/// most [recentSourcesCap]. The first is the current source. The Free rule
/// (`streamingSlotHolders`) gives the slots to the first ones that are live
/// and have their folder, so after a Pro lapse the sources in use keep
/// working. The online module writes it when the user picks a source; the
/// plugins module only reads it. The older form, one id as a string, reads as
/// a one-element list; a bad stored value reads as empty (the oldest plugins
/// hold the slots).
final Setting<List<String>> streamingSlotPreferenceSetting =
    Setting<List<String>>(
      'plugins.streamingSlot',
      const [],
      decode: decodeRecentSources,
      encode: (v) => v,
    );

/// A [SettingNotifier] that does not notify again when the store's change
/// event re-reads a list with the same ids as the one just set.
class StreamingSlotNotifier extends SettingNotifier<List<String>> {
  StreamingSlotNotifier() : super(streamingSlotPreferenceSetting);

  @override
  bool updateShouldNotify(List<String> previous, List<String> next) {
    return !listEquals(previous, next);
  }
}

/// The writable setting: the online module's pick writes through it.
final streamingSlotPreferenceNotifierProvider =
    NotifierProvider<StreamingSlotNotifier, List<String>>(
      StreamingSlotNotifier.new,
    );

/// What the plugins module reads: the recent sources, newest first.
final streamingSlotPreferenceProvider = Provider<List<String>>(
  (ref) => ref.watch(streamingSlotPreferenceNotifierProvider),
);
