import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../domain/cloud/cloud_account_prefs.dart';

final cloudAccountsSetting = Setting<CloudAccountPrefs>(
  'cloud.accounts',
  const CloudAccountPrefs(),
  decode: CloudAccountPrefs.decode,
  encode: (v) => v.toJson(),
);

final cloudAccountPrefsProvider =
    NotifierProvider<CloudAccountPrefsNotifier, CloudAccountPrefs>(
      CloudAccountPrefsNotifier.new,
    );

class CloudAccountPrefsNotifier extends SettingNotifier<CloudAccountPrefs>
    implements AccountEvents {
  CloudAccountPrefsNotifier() : super(cloudAccountsSetting);
  int get _now => DateTime.now().millisecondsSinceEpoch;
  @override
  Future<void> select(String kind, String uid) =>
      set(state.select(kind, uid, _now));
  @override
  Future<void> touch(String uid) => set(state.touch(uid, _now));
  @override
  Future<void> prune(Set<String> live) => set(state.prune(live));
}
