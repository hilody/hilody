import '../../../text/domain/romanizer.dart';

/// Japanese transliteration display style (mockup `00-transliteration.md` §2).
/// Default: [furiganaAndRomaji].
enum JaReadingStyle {
  furiganaAndRomaji(showRuby: true, showText: true),
  furiganaOnly(showRuby: true, showText: false),
  romajiOnly(showRuby: false, showText: true),
  off(showRuby: false, showText: false);

  const JaReadingStyle({required this.showRuby, required this.showText});

  final bool showRuby;
  final bool showText;
}

/// Chinese transliteration display style (mockup `00-transliteration.md` §2).
/// Default: [pinyinUnder].
enum ZhReadingStyle {
  pinyinUnder(showRuby: false, showText: true),
  pinyinAbove(showRuby: true, showText: false),
  pinyinBoth(showRuby: true, showText: true),
  off(showRuby: false, showText: false);

  const ZhReadingStyle({required this.showRuby, required this.showText});

  final bool showRuby;
  final bool showText;
}

/// Korean transliteration display style (mockup `00-transliteration.md` §2).
/// Default: [romaja].
enum KoReadingStyle {
  romaja(showText: true),
  off(showText: false);

  const KoReadingStyle({required this.showText});

  bool get showRuby => false;
  final bool showText;
}

/// Font scale for transliteration lines and ruby text (mockup 00 §1 & §2).
/// Default: [medium].
enum ReadingSize {
  small(lineScale: 0.42),
  medium(lineScale: 0.50),
  large(lineScale: 0.60);

  const ReadingSize({required this.lineScale});

  /// Fraction of the lyrics line font size used for the reading line below it.
  final double lineScale;

  /// Fraction of the lyrics line font size used for ruby above characters
  /// (`0.84 * lineScale` per mockup 00 §1).
  double get rubyScale => lineScale * 0.84;
}

/// The AI plugin the user chose: that install of it. The id of a plugin from
/// a file or a link is what its package declares, so another package can take
/// it over after a removal; `installed_at` tells the two apart.
typedef AiPluginChoice = ({String installId, int installedAt});

/// Source preference for transliteration (mockup 00 §2, T6, T15).
/// Default: [auto].
enum ReadingSourceMode {
  /// Use plugin-supplied reading parts first; fill missing parts on device.
  auto,

  /// Always generate readings on device, even when plugin lyrics include them.
  onDeviceOnly,

  /// Send lyrics to a chosen AI plugin (disabled/"coming soon" until 12c).
  aiPlugin,
}

/// All valid style names accepted in per-track overrides (`track_reading_prefs`).
final Set<String> readingStyleNames = Set<String>.unmodifiable({
  for (final v in JaReadingStyle.values) v.name,
  for (final v in ZhReadingStyle.values) v.name,
  for (final v in KoReadingStyle.values) v.name,
});

/// Effective transliteration preferences for rendering lyrics.
class ReadingPrefs {
  const ReadingPrefs({
    this.enabled = true,
    this.jaStyle = JaReadingStyle.furiganaAndRomaji,
    this.zhStyle = ZhReadingStyle.pinyinUnder,
    this.koStyle = KoReadingStyle.romaja,
    this.size = ReadingSize.medium,
    this.source = ReadingSourceMode.auto,
    this.aiPlugin,
  });

  /// Default preferences matching mockup `00-transliteration.md` §2.
  static const defaults = ReadingPrefs();

  final bool enabled;
  final JaReadingStyle jaStyle;
  final ZhReadingStyle zhStyle;
  final KoReadingStyle koStyle;
  final ReadingSize size;
  final ReadingSourceMode source;

  /// Null = none chosen: nothing is ever sent.
  final AiPluginChoice? aiPlugin;

  /// Whether ruby annotations should be shown for [lang].
  bool showsRuby(ReadingLang lang) {
    if (!enabled) return false;
    return switch (lang) {
      ReadingLang.ja => jaStyle.showRuby,
      ReadingLang.zh => zhStyle.showRuby,
      ReadingLang.ko => koStyle.showRuby,
    };
  }

  /// Whether the romanized / pinyin line below lyrics should be shown for [lang].
  bool showsText(ReadingLang lang) {
    if (!enabled) return false;
    return switch (lang) {
      ReadingLang.ja => jaStyle.showText,
      ReadingLang.zh => zhStyle.showText,
      ReadingLang.ko => koStyle.showText,
    };
  }

  /// Whether any transliteration part is enabled for [lang].
  bool isActiveFor(ReadingLang lang) => showsRuby(lang) || showsText(lang);

  ReadingPrefs copyWith({
    bool? enabled,
    JaReadingStyle? jaStyle,
    ZhReadingStyle? zhStyle,
    KoReadingStyle? koStyle,
    ReadingSize? size,
    ReadingSourceMode? source,
    AiPluginChoice? aiPlugin,
  }) => ReadingPrefs(
    enabled: enabled ?? this.enabled,
    jaStyle: jaStyle ?? this.jaStyle,
    zhStyle: zhStyle ?? this.zhStyle,
    koStyle: koStyle ?? this.koStyle,
    size: size ?? this.size,
    source: source ?? this.source,
    aiPlugin: aiPlugin ?? this.aiPlugin,
  );

  @override
  bool operator ==(Object other) =>
      other is ReadingPrefs &&
      other.enabled == enabled &&
      other.jaStyle == jaStyle &&
      other.zhStyle == zhStyle &&
      other.koStyle == koStyle &&
      other.size == size &&
      other.source == source &&
      other.aiPlugin == aiPlugin;

  @override
  int get hashCode =>
      Object.hash(enabled, jaStyle, zhStyle, koStyle, size, source, aiPlugin);

  @override
  String toString() =>
      'ReadingPrefs(enabled: $enabled, ja: ${jaStyle.name}, '
      'zh: ${zhStyle.name}, ko: ${koStyle.name}, '
      'size: ${size.name}, source: ${source.name})';
}

/// Per-track overrides from `track_reading_prefs`; any `null` field falls back
/// to the global [ReadingPrefs].
class TrackReadingOverride {
  const TrackReadingOverride({
    this.enabled,
    this.style,
    this.source,
    this.aiPlugin,
  });

  static const empty = TrackReadingOverride();

  final bool? enabled;

  /// Raw enum name of the overridden style for the track's language (`null` =
  /// follow global).
  final String? style;

  final ReadingSourceMode? source;
  final AiPluginChoice? aiPlugin;

  bool get isEmpty =>
      enabled == null && style == null && source == null && aiPlugin == null;

  /// Applies this track override on top of [global].
  ///
  /// When [style] matches a known style of [ReadingLang.ja], [ReadingLang.zh],
  /// or [ReadingLang.ko], it overrides that language's style (and if `off` is
  /// stored, it applies to [trackLang] when given, or all languages when
  /// [trackLang] is `null`).
  ReadingPrefs applyTo(ReadingPrefs global, {ReadingLang? trackLang}) {
    var ja = global.jaStyle;
    var zh = global.zhStyle;
    var ko = global.koStyle;

    final rawStyle = style;
    if (rawStyle != null) {
      if (trackLang != null) {
        switch (trackLang) {
          case ReadingLang.ja:
            ja = _byNameOr(JaReadingStyle.values, rawStyle, ja);
          case ReadingLang.zh:
            zh = _byNameOr(ZhReadingStyle.values, rawStyle, zh);
          case ReadingLang.ko:
            ko = _byNameOr(KoReadingStyle.values, rawStyle, ko);
        }
      } else {
        ja = _byNameOr(JaReadingStyle.values, rawStyle, ja);
        zh = _byNameOr(ZhReadingStyle.values, rawStyle, zh);
        ko = _byNameOr(KoReadingStyle.values, rawStyle, ko);
      }
    }

    return ReadingPrefs(
      // Off in Settings is off for every song; a song can only opt out.
      enabled: global.enabled && (enabled ?? true),
      jaStyle: ja,
      zhStyle: zh,
      koStyle: ko,
      size: global.size,
      source: source ?? global.source,
      aiPlugin: aiPlugin ?? global.aiPlugin,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TrackReadingOverride &&
      other.enabled == enabled &&
      other.style == style &&
      other.source == source &&
      other.aiPlugin == aiPlugin;

  @override
  int get hashCode => Object.hash(enabled, style, source, aiPlugin);

  @override
  String toString() =>
      'TrackReadingOverride(enabled: $enabled, style: $style, source: $source)';
}

T _byNameOr<T extends Enum>(List<T> values, String name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}
