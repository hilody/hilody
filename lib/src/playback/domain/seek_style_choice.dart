import '../../platform/domain/setting.dart';
import '../../plugins/domain/package/install_id.dart';
import '../../plugins/domain/skins/skin_install_id.dart';
import 'seek_bar_style.dart';

/// Stored value prefix that names an installed seek bar plugin
/// (`plugin:<installId>`) in the style, fallback and tuning settings.
const seekPluginPrefix = 'plugin:';

/// Stored value prefix that names an installed seek bar skin
/// (`skin:<installId>`) in the style, fallback and tuning settings.
const seekSkinPrefix = 'skin:';

/// The install id in [stored] (`plugin:<installId>`), or null when [stored]
/// is not a plugin value or the id has the wrong shape.
String? seekPluginIdOf(String stored) {
  if (!stored.startsWith(seekPluginPrefix)) return null;
  final id = stored.substring(seekPluginPrefix.length);
  return isInstallIdShape(id) ? id : null;
}

/// The install id in [stored] (`skin:<installId>`), or null when [stored]
/// is not a skin value or the id has the wrong shape.
String? seekSkinIdOf(String stored) {
  if (!stored.startsWith(seekSkinPrefix)) return null;
  final id = stored.substring(seekSkinPrefix.length);
  return isSkinInstallIdShape(id) ? id : null;
}

/// What the user chose as the seek bar style: a built-in kind, an installed
/// seek bar plugin, or an installed seek bar skin. Stored under
/// `playback.seek_bar_style`.
sealed class SeekStyleChoice {
  const SeekStyleChoice();

  /// The stored wire value.
  String get wire;

  /// Decodes a stored value; throws [FormatException] for anything unknown
  /// (the setting then reads its default). The pre-split name `waveform` is
  /// [SeekBarStyle.bars]. Reading never rewrites the stored value.
  factory SeekStyleChoice.decode(Object? json) {
    if (json is String) {
      final skinId = seekSkinIdOf(json);
      if (skinId != null) return SkinSeekStyle(skinId);
      final pluginId = seekPluginIdOf(json);
      if (pluginId != null) return PluginSeekStyle(pluginId);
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

final class SkinSeekStyle extends SeekStyleChoice {
  const SkinSeekStyle(this.installId);

  final String installId;

  @override
  String get wire => '$seekSkinPrefix$installId';

  @override
  bool operator ==(Object other) =>
      other is SkinSeekStyle && other.installId == installId;

  @override
  int get hashCode => Object.hash(SkinSeekStyle, installId);
}

/// The style stood in while the chosen one has no waveform: a built-in
/// fallback, an installed seek bar plugin, or an installed seek bar skin
/// (flat, squiggle or strands base only; the resolver checks that). Stored
/// under `playback.seek_bar_fallback`.
sealed class SeekFallbackChoice {
  const SeekFallbackChoice();

  String get wire;

  /// Decodes a stored value; throws [FormatException] for anything unknown.
  factory SeekFallbackChoice.decode(Object? json) {
    if (json is String) {
      final skinId = seekSkinIdOf(json);
      if (skinId != null) return SkinFallback(skinId);
      final pluginId = seekPluginIdOf(json);
      if (pluginId != null) return PluginFallback(pluginId);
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

final class SkinFallback extends SeekFallbackChoice {
  const SkinFallback(this.installId);

  final String installId;

  @override
  String get wire => '$seekSkinPrefix$installId';

  @override
  bool operator ==(Object other) =>
      other is SkinFallback && other.installId == installId;

  @override
  int get hashCode => Object.hash(SkinFallback, installId);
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

/// Settings key `playback.seek_skin_random`, default off: pick a random
/// installed readable seek bar skin for each queue entry.
final Setting<bool> seekSkinRandomSetting = Setting<bool>(
  'playback.seek_skin_random',
  false,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Settings key `playback.seek_skin_before_random`: the [SeekStyleChoice] held
/// before random-per-song was turned on, restored when random turns off (or
/// shown while fewer than 2 readable skins are available). Null when unset;
/// unknown or malformed stored values fall back to null.
final Setting<SeekStyleChoice?> seekSkinBeforeRandomSetting =
    Setting<SeekStyleChoice?>(
      'playback.seek_skin_before_random',
      null,
      decode: (json) => json == null ? null : SeekStyleChoice.decode(json),
      encode: (v) => v?.wire,
    );
