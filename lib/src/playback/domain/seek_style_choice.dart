import '../../platform/domain/setting.dart';
import '../../plugins/domain/package/install_id.dart';
import 'seek_bar_style.dart';

/// Stored value prefix that names an installed seek bar plugin
/// (`plugin:<installId>`) in the style, fallback and tuning settings.
const seekPluginPrefix = 'plugin:';

/// The install id in [stored] (`plugin:<installId>`), or null when [stored]
/// is not a plugin value or the id has the wrong shape.
String? seekPluginIdOf(String stored) {
  if (!stored.startsWith(seekPluginPrefix)) return null;
  final id = stored.substring(seekPluginPrefix.length);
  return isInstallIdShape(id) ? id : null;
}

/// What the user chose as the seek bar style: a built-in kind or an installed
/// seek bar plugin. Stored under `playback.seek_bar_style`.
sealed class SeekStyleChoice {
  const SeekStyleChoice();

  /// The stored wire value.
  String get wire;

  /// Decodes a stored value; throws [FormatException] for anything unknown
  /// (the setting then reads its default). The pre-split name `waveform` is
  /// [SeekBarStyle.bars]. Reading never rewrites the stored value.
  factory SeekStyleChoice.decode(Object? json) {
    if (json is String) {
      final id = seekPluginIdOf(json);
      if (id != null) return PluginSeekStyle(id);
    }
    return BuiltinSeekStyle(
      enumByName(SeekBarStyle.values, json == 'waveform' ? 'bars' : json),
    );
  }
}

final class BuiltinSeekStyle extends SeekStyleChoice {
  const BuiltinSeekStyle(this.style);

  final SeekBarStyle style;

  @override
  String get wire => style.name;

  @override
  bool operator ==(Object other) =>
      other is BuiltinSeekStyle && other.style == style;

  @override
  int get hashCode => Object.hash(BuiltinSeekStyle, style);
}

final class PluginSeekStyle extends SeekStyleChoice {
  const PluginSeekStyle(this.installId);

  final String installId;

  @override
  String get wire => '$seekPluginPrefix$installId';

  @override
  bool operator ==(Object other) =>
      other is PluginSeekStyle && other.installId == installId;

  @override
  int get hashCode => Object.hash(PluginSeekStyle, installId);
}

/// The style stood in while the chosen one has no waveform: a built-in
/// fallback or an installed seek bar plugin (flat or squiggle base only; the
/// resolver checks that). Stored under `playback.seek_bar_fallback`.
sealed class SeekFallbackChoice {
  const SeekFallbackChoice();

  String get wire;

  /// Decodes a stored value; throws [FormatException] for anything unknown.
  factory SeekFallbackChoice.decode(Object? json) {
    if (json is String) {
      final id = seekPluginIdOf(json);
      if (id != null) return PluginFallback(id);
    }
    return BuiltinFallback(enumByName(SeekBarFallback.values, json));
  }
}

final class BuiltinFallback extends SeekFallbackChoice {
  const BuiltinFallback(this.fallback);

  final SeekBarFallback fallback;

  @override
  String get wire => fallback.name;

  @override
  bool operator ==(Object other) =>
      other is BuiltinFallback && other.fallback == fallback;

  @override
  int get hashCode => Object.hash(BuiltinFallback, fallback);
}

final class PluginFallback extends SeekFallbackChoice {
  const PluginFallback(this.installId);

  final String installId;

  @override
  String get wire => '$seekPluginPrefix$installId';

  @override
  bool operator ==(Object other) =>
      other is PluginFallback && other.installId == installId;

  @override
  int get hashCode => Object.hash(PluginFallback, installId);
}

/// `playback.seek_bar_style` read as a [SeekStyleChoice] (default bars).
/// Same key as [seekBarStyleSetting], which reads built-in names only.
final Setting<SeekStyleChoice> seekStyleChoiceSetting = Setting(
  seekBarStyleSetting.key,
  const BuiltinSeekStyle(SeekBarStyle.bars),
  decode: SeekStyleChoice.decode,
  encode: (v) => v.wire,
);

/// `playback.seek_bar_fallback` read as a [SeekFallbackChoice] (default flat).
final Setting<SeekFallbackChoice> seekFallbackChoiceSetting = Setting(
  seekBarFallbackSetting.key,
  const BuiltinFallback(SeekBarFallback.flat),
  decode: SeekFallbackChoice.decode,
  encode: (v) => v.wire,
);
