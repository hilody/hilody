import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';

const _validCloudKinds = {'subsonic', 'webdav'};

/// Active cloud kind in the Online tab (`subsonic`, `webdav`, or `null` when
/// a streaming plugin is active). Stored separately from `plugins.streamingSlot`
/// so the Free 2-plugin rule stays untouched.
final cloudKindSetting = Setting<String?>(
  'online.cloudKind',
  null,
  decode: (raw) => raw is String && _validCloudKinds.contains(raw) ? raw : null,
  encode: (value) => value,
);

class CloudKindSettingNotifier extends SettingNotifier<String?> {
  CloudKindSettingNotifier() : super(cloudKindSetting);

  Future<void> select(String kind) =>
      set(_validCloudKinds.contains(kind) ? kind : null);

  Future<void> clear() => set(null);
}

final cloudKindSettingProvider =
    NotifierProvider<CloudKindSettingNotifier, String?>(
      CloudKindSettingNotifier.new,
    );
