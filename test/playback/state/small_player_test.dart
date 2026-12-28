import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/small_player.dart';

import '../../support/memory_settings_store.dart';

void main() {
  test('defaults, and what a stored value of another shape reads as', () async {
    final store = MemorySettingsStore();
    expect(readSetting(store, smallPlayerSetting), SmallPlayer.card);
    expect(readSetting(store, bubbleButtonsSetting), BubbleButtons.none);
    expect(readSetting(store, bubbleHideAfterSetting), 3);
    expect(readSetting(store, bubbleFadeSetting), 40);
    expect(readSetting(store, bubbleTurnSetting), isTrue);
    expect(readSetting(store, bubbleTurnTuckedSetting), isFalse);
    const start = BubblePlace(BubbleSide.right, 0.72);
    expect(readSetting(store, bubblePlaceSetting), start);

    for (final (stored, read) in [(-1, 0), (1, 2), (6, 5), (8, 7), (99, 15)]) {
      await store.write(bubbleHideAfterSetting.key, stored);
      expect(
        readSetting(store, bubbleHideAfterSetting),
        read,
        reason: '$stored',
      );
    }
    for (final (stored, read) in [(-5, 0), (44, 40), (45, 50), (200, 80)]) {
      await store.write(bubbleFadeSetting.key, stored);
      expect(readSetting(store, bubbleFadeSetting), read, reason: '$stored');
    }
    await store.write(bubblePlaceSetting.key, {'side': 'up', 'height': 0.2});
    expect(readSetting(store, bubblePlaceSetting), start);
    await store.write(bubblePlaceSetting.key, {'side': 'left', 'height': 3});
    expect(
      readSetting(store, bubblePlaceSetting),
      const BubblePlace(BubbleSide.left, 1),
    );
  });

  test('a place is written as it is read', () async {
    final store = MemorySettingsStore();
    const place = BubblePlace(BubbleSide.left, 0.25);
    await writeSetting(store, bubblePlaceSetting, place);
    expect(readSetting(store, bubblePlaceSetting), place);
  });
}
