import '../../platform/state/settings_providers.dart';
import '../domain/small_player.dart';

final smallPlayerProvider = settingNotifierProvider(smallPlayerSetting);
final bubbleButtonsProvider = settingNotifierProvider(bubbleButtonsSetting);
final bubbleHideAfterProvider = settingNotifierProvider(bubbleHideAfterSetting);
final bubbleFadeProvider = settingNotifierProvider(bubbleFadeSetting);
final bubbleTurnProvider = settingNotifierProvider(bubbleTurnSetting);
final bubbleTurnTuckedProvider = settingNotifierProvider(
  bubbleTurnTuckedSetting,
);
final bubblePlaceProvider = settingNotifierProvider(bubblePlaceSetting);
