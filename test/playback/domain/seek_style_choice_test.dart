import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';

import '../../support/memory_settings_store.dart';

const _id = 'plugin-0123456789abcdef0123456789abcdef';

void main() {
  group('style codec', () {
    test('every built-in name round-trips', () {
      for (final s in SeekBarStyle.values) {
        final c = SeekStyleChoice.decode(s.name);
        expect(c, BuiltinSeekStyle(s));
        expect(c.wire, s.name);
      }
    });

    test('a plugin value round-trips', () {
      final c = SeekStyleChoice.decode('plugin:$_id');
      expect(c, const PluginSeekStyle(_id));
      expect(c.wire, 'plugin:$_id');
    });

    test('the pre-split name waveform is bars', () {
      expect(
        SeekStyleChoice.decode('waveform'),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
    });

    test('garbage is refused, so the setting reads its default', () {
      for (final bad in <Object?>[
        null,
        3,
        '',
        'sparkle',
        'plugin:',
        'plugin:x',
        'plugin:plugin-xyz',
        'plugin:$_id ',
        'Plugin:$_id',
        _id,
        <String>[],
      ]) {
        expect(
          () => SeekStyleChoice.decode(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
      final store = MemorySettingsStore();
      store.write(seekStyleChoiceSetting.key, 'plugin:nope');
      expect(
        readSetting(store, seekStyleChoiceSetting),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
    });

    test('values compare and hash by content', () {
      final id = String.fromCharCodes(_id.codeUnits);
      final style = PluginSeekStyle(id);
      const same = PluginSeekStyle(_id);
      expect(identical(style, same), isFalse);
      expect(style, same);
      expect(style.hashCode, same.hashCode);
      expect(style, isNot(const PluginFallback(_id)));
      expect(
        const BuiltinSeekStyle(SeekBarStyle.flat),
        isNot(const BuiltinSeekStyle(SeekBarStyle.bars)),
      );
    });
  });

  group('fallback codec', () {
    test('built-in names and plugin values round-trip', () {
      for (final f in SeekBarFallback.values) {
        expect(SeekFallbackChoice.decode(f.name), BuiltinFallback(f));
      }
      final c = SeekFallbackChoice.decode('plugin:$_id');
      expect(c, const PluginFallback(_id));
      expect(c.wire, 'plugin:$_id');
    });

    test('a style name is no fallback; garbage is refused', () {
      for (final bad in <Object?>['bars', 'plugin:x', 7, null]) {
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

  test('a stored plugin value is never rewritten by a read', () async {
    final store = MemorySettingsStore();
    await store.write(seekStyleChoiceSetting.key, 'plugin:$_id');
    readSetting(store, seekBarStyleSetting);
    readSetting(store, seekStyleChoiceSetting);
    expect(store.read(seekStyleChoiceSetting.key), 'plugin:$_id');
  });
}
