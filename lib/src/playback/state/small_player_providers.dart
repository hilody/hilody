import '../../platform/state/settings_providers.dart';
import '../domain/small_player.dart';

final smallPlayerProvider = settingNotifierProvider(smallPlayerSetting);
final bubbleButtonsProvider = settingNotifierProvider(bubbleButtonsSetting);
final bubbleHideAfterProvider = settingNotifierProvider(bubbleHideAfterSetting);
final bubbleFadeProvider = settingNotifierProvider(bubbleFadeSetting);
final bubblePlaceProvider = settingNotifierProvider(bubblePlaceSetting);
