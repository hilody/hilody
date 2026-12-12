import '../../platform/state/settings_providers.dart';
import '../domain/playback_settings.dart';

/// Read side of the playback settings. Widgets only watch these; every change
/// goes through a player controller command, which is the single writer.
/// Exception: the ones from [previousButtonProvider] on are plain preferences
/// the Settings page writes itself; the player reads them from the store when
/// it needs them.
final shuffleSettingProvider = settingNotifierProvider(shuffleSetting);
final repeatSettingProvider = settingNotifierProvider(repeatSetting);
final volumeSettingProvider = settingNotifierProvider(volumeSetting);
final volumeBeforeMuteSettingProvider = settingNotifierProvider(
  volumeBeforeMuteSetting,
);

final previousButtonProvider = settingNotifierProvider(previousButtonSetting);
final listenRuleProvider = settingNotifierProvider(listenRuleSetting);
final historyEnabledProvider = settingNotifierProvider(historyEnabledSetting);

final replayGainModeProvider = settingNotifierProvider(replayGainModeSetting);
final replayGainPreampProvider = settingNotifierProvider(
  replayGainPreampSetting,
);
final replayGainPreventClippingProvider = settingNotifierProvider(
  replayGainPreventClippingSetting,
);

final speedProvider = settingNotifierProvider(speedSetting);
final fadeInMsProvider = settingNotifierProvider(fadeInMsSetting);
final fadeOutMsProvider = settingNotifierProvider(fadeOutMsSetting);
