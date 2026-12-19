import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';

import '../../support/memory_settings_store.dart';

const _pluginId = 'plugin-0123456789abcdef0123456789abcdef';
const _skinId = 'skin-0123456789abcdef0123456789abcdef';
const _otherSkinId = 'skin-fedcba9876543210fedcba9876543210';

void main() {
  group('style codec', () {
    test('every built-in name round-trips', () {
      for (final s in SeekBarStyle.values) {
        final c = SeekStyleChoice.decode(s.name);
        expect(c, BuiltinSeekStyle(s));
        expect(c.wire, s.name);
      }
    });

    test('a skin value round-trips', () {
      final c = SeekStyleChoice.decode('skin:$_skinId');
      expect(c, const SkinSeekStyle(_skinId));
      expect(c.wire, 'skin:$_skinId');
    });

    test('the pre-split name waveform is bars', () {
      expect(
        SeekStyleChoice.decode('waveform'),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
    });

    test('retired plugin:<id> refs and garbage fall back to default', () {
      for (final bad in <Object?>[
        null,
        3,
        '',
        'sparkle',
        'plugin:$_pluginId',
        'plugin:',
        'plugin:x',
        'plugin:plugin-xyz',
        'plugin:$_pluginId ',
        'Plugin:$_pluginId',
        'plugin:$_skinId',
        'skin:',
        'skin:x',
        'skin:skin-xyz',
        'skin:skin-0123456789ABCDEF0123456789ABCDEF',
        'skin:skin-0123456789abcdef0123456789abcde',
        'skin:skin-0123456789abcdef0123456789abcdef0',
        'skin:$_skinId ',
        'Skin:$_skinId',
        'skin:$_pluginId',
        _pluginId,
        _skinId,
        <String>[],
      ]) {
        expect(
          () => SeekStyleChoice.decode(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
      final store = MemorySettingsStore();
      store.write(seekStyleChoiceSetting.key, 'plugin:$_pluginId');
      expect(
        readSetting(store, seekStyleChoiceSetting),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
      store.write(seekStyleChoiceSetting.key, 'skin:nope');
      expect(
        readSetting(store, seekStyleChoiceSetting),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
    });

    test('retired plugin:<id> style, fallback and before-random refs ignore on read and clean up on first write', () async {
      final store = MemorySettingsStore();
      await store.write(seekStyleChoiceSetting.key, 'plugin:$_pluginId');
      await store.write(seekFallbackChoiceSetting.key, 'plugin:$_pluginId');
      await store.write(seekSkinBeforeRandomSetting.key, 'plugin:$_pluginId');

      // Read falls back to defaults without rewriting the store yet.
      expect(
        readSetting(store, seekStyleChoiceSetting),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
      expect(
        readSetting(store, seekFallbackChoiceSetting),
        const BuiltinFallback(SeekBarFallback.flat),
      );
      expect(readSetting(store, seekSkinBeforeRandomSetting), isNull);
      expect(store.read(seekStyleChoiceSetting.key), 'plugin:$_pluginId');
      expect(store.read(seekFallbackChoiceSetting.key), 'plugin:$_pluginId');
      expect(store.read(seekSkinBeforeRandomSetting.key), 'plugin:$_pluginId');

      // First write cleans up the stale plugin:<id> refs.
      await writeSetting(
        store,
        seekStyleChoiceSetting,
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
      await writeSetting(
        store,
        seekFallbackChoiceSetting,
        const BuiltinFallback(SeekBarFallback.flat),
      );
      await writeSetting(store, seekSkinBeforeRandomSetting, null);
      expect(store.read(seekStyleChoiceSetting.key), 'bars');
      expect(store.read(seekFallbackChoiceSetting.key), 'flat');
      expect(store.read(seekSkinBeforeRandomSetting.key), isNull);
    });

    test('unknown stored style resolves to Bars and keeps raw value', () async {
      final store = MemorySettingsStore();
      await store.write(seekStyleChoiceSetting.key, 'sparkle');
      final choice = readSetting(store, seekStyleChoiceSetting);
      final resolved = resolveSeekStyle(
        choice,
        readSetting(store, seekFallbackChoiceSetting),
      );
      expect(resolved.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
      expect(resolved.main, const BuiltinSeekStyle(SeekBarStyle.bars));
      expect(resolved.unreadableSkinMain, isNull);
      expect(store.read(seekStyleChoiceSetting.key), 'sparkle');
    });

    test('values compare and hash by content', () {
      final skinId = String.fromCharCodes(_skinId.codeUnits);
      final skinStyle = SkinSeekStyle(skinId);
      const sameSkin = SkinSeekStyle(_skinId);
      const otherSkin = SkinSeekStyle(_otherSkinId);
      expect(identical(skinStyle, sameSkin), isFalse);
      expect(skinStyle, sameSkin);
      expect(skinStyle.hashCode, sameSkin.hashCode);
      expect(skinStyle, isNot(otherSkin));
      expect(skinStyle, isNot(const SkinFallback(_skinId)));

      final skinStar = SkinFallback(skinId);
      const sameSkinStar = SkinFallback(_skinId);
      const otherSkinStar = SkinFallback(_otherSkinId);
      expect(identical(skinStar, sameSkinStar), isFalse);
      expect(skinStar, sameSkinStar);
      expect(skinStar.hashCode, sameSkinStar.hashCode);
      expect(skinStar, isNot(otherSkinStar));
      expect(
        const BuiltinSeekStyle(SeekBarStyle.flat),
        isNot(const BuiltinSeekStyle(SeekBarStyle.bars)),
      );
    });
  });

  group('fallback codec', () {
    test('built-in names and skin values round-trip', () {
      for (final f in SeekBarFallback.values) {
        expect(SeekFallbackChoice.decode(f.name), BuiltinFallback(f));
      }
      final s = SeekFallbackChoice.decode('skin:$_skinId');
      expect(s, const SkinFallback(_skinId));
      expect(s.wire, 'skin:$_skinId');
    });

    test('a style name, retired plugin ref, or garbage is refused', () {
      for (final bad in <Object?>[
        'bars',
        'plugin:$_pluginId',
        'plugin:x',
        'plugin:$_skinId',
        'skin:',
        'skin:x',
        'skin:$_pluginId',
        'Skin:$_skinId',
        7,
        null,
      ]) {
        expect(
          () => SeekFallbackChoice.decode(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  test('the choice settings share the keys of the built-in ones', () {
    expect(seekStyleChoiceSetting.key, seekBarStyleSetting.key);
    expect(seekFallbackChoiceSetting.key, seekBarFallbackSetting.key);
    expect(
      seekFallbackChoiceSetting.defaultValue,
      const BuiltinFallback(SeekBarFallback.flat),
    );
  });

  test('stored skin values are never rewritten by a read', () async {
    final store = MemorySettingsStore();
    await store.write(seekStyleChoiceSetting.key, 'skin:$_skinId');
    readSetting(store, seekBarStyleSetting);
    readSetting(store, seekStyleChoiceSetting);
    expect(store.read(seekStyleChoiceSetting.key), 'skin:$_skinId');

    await store.write(seekFallbackChoiceSetting.key, 'skin:$_skinId');
    readSetting(store, seekBarFallbackSetting);
    readSetting(store, seekFallbackChoiceSetting);
    expect(store.read(seekFallbackChoiceSetting.key), 'skin:$_skinId');
  });
}
