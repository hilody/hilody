import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';

final cloudUseMeteredDataProvider = settingNotifierProvider(
  Setting<bool>(
    'cloud.useMeteredData',
    false,
    decode: (v) => v == true,
    encode: (v) => v,
  ),
);
final cloudFullRescanIntervalProvider = settingNotifierProvider(
  Setting<String>(
    'cloud.fullRescanInterval',
    '1d',
    decode: (v) => v is String ? v : '1d',
    encode: (v) => v,
  ),
);
