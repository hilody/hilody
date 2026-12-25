import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../extension/state/registry_entries.dart';
import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';

/// Active cloud kind in the Online tab, null while a streaming plugin is active.
/// Stored separately from `plugins.streamingSlot` so the Free 2-plugin rule
/// stays untouched.
///
/// The stored kind: also one this build has no source for, which stays stored
/// until the user picks another cloud source.
final cloudKindSetting = Setting<String?>(
  'online.cloudKind',
  null,
  decode: (raw) => raw is String ? raw : null,
  encode: (value) => value,
);

class CloudKindSettingNotifier extends SettingNotifier<String?> {
  CloudKindSettingNotifier() : super(cloudKindSetting);

  Future<void> select(String kind) => set(kind);

  Future<void> clear() => set(null);
}

final cloudKindSettingProvider =
    NotifierProvider<CloudKindSettingNotifier, String?>(
      CloudKindSettingNotifier.new,
    );

/// The source the Online tab shows; null while a plugin is shown, and while
/// the stored kind has no source in this build.
final activeCloudSourceProvider = Provider.autoDispose<CloudSourceEntry?>((
  ref,
) {
  final kind = ref.watch(cloudKindSettingProvider);
  if (kind == null) return null;
  return ref.watch(extensionRegistryProvider).cloudSource(kind);
});
