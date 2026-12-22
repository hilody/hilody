import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

void main() {
  group('ReadingPrefs defaults (mockup 00 §2)', () {
    test('matches mockup defaults for all controls', () {
      const d = ReadingPrefs.defaults;
      expect(d.enabled, isTrue);
      expect(d.jaStyle, JaReadingStyle.furiganaAndRomaji);
      expect(d.zhStyle, ZhReadingStyle.pinyinUnder);
      expect(d.koStyle, KoReadingStyle.romaja);
      expect(d.size, ReadingSize.medium);
      expect(d.source, ReadingSourceMode.auto);
    });

    test('ReadingSize ratios match mockup 00 §1', () {
      expect(ReadingSize.small.lineScale, 0.42);
      expect(ReadingSize.medium.lineScale, 0.50);
      expect(ReadingSize.large.lineScale, 0.60);
      expect(ReadingSize.medium.rubyScale, closeTo(0.42, 1e-9));
    });

    test('showsRuby and showsText respect enabled flag and language style', () {
      const d = ReadingPrefs.defaults;
      expect(d.showsRuby(ReadingLang.ja), isTrue);
      expect(d.showsText(ReadingLang.ja), isTrue);
      expect(d.showsRuby(ReadingLang.zh), isFalse);
      expect(d.showsText(ReadingLang.zh), isTrue);
      expect(d.showsRuby(ReadingLang.ko), isFalse);
      expect(d.showsText(ReadingLang.ko), isTrue);

      final disabled = d.copyWith(enabled: false);
      for (final lang in ReadingLang.values) {
        expect(disabled.isActiveFor(lang), isFalse);
      }

      final zhAbove = d.copyWith(zhStyle: ZhReadingStyle.pinyinAbove);
      expect(zhAbove.showsRuby(ReadingLang.zh), isTrue);
      expect(zhAbove.showsText(ReadingLang.zh), isFalse);

      final jaOff = d.copyWith(jaStyle: JaReadingStyle.off);
      expect(jaOff.isActiveFor(ReadingLang.ja), isFalse);
    });
  });

  group('TrackReadingOverride', () {
    test('null fields inherit global settings', () {
      const global = ReadingPrefs.defaults;
      expect(TrackReadingOverride.empty.isEmpty, isTrue);
      expect(TrackReadingOverride.empty.applyTo(global), equals(global));
    });

    test('overrides enabled, language style, and source independently', () {
      const global = ReadingPrefs.defaults;
      const override = TrackReadingOverride(
        enabled: false,
        style: 'romajiOnly',
        source: ReadingSourceMode.onDeviceOnly,
      );
      final resolved = override.applyTo(global, trackLang: ReadingLang.ja);

      expect(resolved.enabled, isFalse);
      expect(resolved.jaStyle, JaReadingStyle.romajiOnly);
      expect(resolved.zhStyle, global.zhStyle);
      expect(resolved.koStyle, global.koStyle);
      expect(resolved.source, ReadingSourceMode.onDeviceOnly);
      expect(resolved.size, global.size);
    });

    test('off for every song wins over a song switched on', () {
      const override = TrackReadingOverride(enabled: true);
      final off = ReadingPrefs.defaults.copyWith(enabled: false);
      expect(override.applyTo(off, trackLang: ReadingLang.ja).enabled, isFalse);
    });

    test('off override targets only trackLang when provided', () {
      const global = ReadingPrefs.defaults;
      const override = TrackReadingOverride(style: 'off');
      final resolved = override.applyTo(global, trackLang: ReadingLang.zh);

      expect(resolved.zhStyle, ZhReadingStyle.off);
      expect(resolved.jaStyle, global.jaStyle);
      expect(resolved.koStyle, global.koStyle);
    });
  });
}
