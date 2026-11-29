import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/domain/setting.dart';
import '../../platform/state/settings_providers.dart';

/// Install id of the streaming plugin the user used last; null = none. It
/// holds the Free slot (`streamingSlotHolder`) when it is live and its folder
/// is there, so after a Pro lapse the source in use keeps working. The online
/// module writes it when the user picks a source; the plugins module only
/// reads it. A bad stored value reads as null (the oldest plugin holds).
final Setting<String?> streamingSlotPreferenceSetting = Setting<String?>(
  'plugins.streamingSlot',
  null,
  decode: (json) {
    if (json == null || json is String) return json as String?;
    throw FormatException('not a string: $json');
  },
  encode: (v) => v,
);

/// The writable setting: the online module's pick writes through it.
final streamingSlotPreferenceNotifierProvider = settingNotifierProvider(
  streamingSlotPreferenceSetting,
);

/// What the plugins module reads.
final streamingSlotPreferenceProvider = Provider<String?>(
  (ref) => ref.watch(streamingSlotPreferenceNotifierProvider),
);
