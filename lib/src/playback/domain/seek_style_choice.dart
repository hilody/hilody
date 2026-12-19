import '../../platform/domain/setting.dart';
import '../../plugins/domain/skins/skin_install_id.dart';
import 'seek_bar_style.dart';

/// Stored value prefix that names an installed seek bar skin
/// (`skin:<installId>`) in the style, fallback and tuning settings.
const seekSkinPrefix = 'skin:';

/// The install id in [stored] (`skin:<installId>`), or null when [stored]
/// is not a skin value or the id has the wrong shape.
String? seekSkinIdOf(String stored) {
  if (!stored.startsWith(seekSkinPrefix)) return null;
  final id = stored.substring(seekSkinPrefix.length);
  return isSkinInstallIdShape(id) ? id : null;
}

/// What the user chose as the seek bar style: a built-in kind or an installed
/// seek bar skin. Stored under `playback.seek_bar_style`.
sealed class SeekStyleChoice {
  const SeekStyleChoice();

  /// The stored wire value.
  String get wire;

  /// Decodes a stored value; throws [FormatException] for anything unknown
  /// (including retired `plugin:<id>` values, so the setting reads its default
  /// and cleans up on the next write). The pre-split name `waveform` is
  /// [SeekBarStyle.bars]. Reading never rewrites the stored value.
  factory SeekStyleChoice.decode(Object? json) {
    if (json is String) {
      final skinId = seekSkinIdOf(json);
      if (skinId != null) return SkinSeekStyle(skinId);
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
/// fallback or an installed seek bar skin (flat, squiggle or strands base
/// only; the resolver checks that). Stored under `playback.seek_bar_fallback`.
sealed class SeekFallbackChoice {
  const SeekFallbackChoice();

  String get wire;

  /// Decodes a stored value; throws [FormatException] for anything unknown
  /// (including retired `plugin:<id>` values, which fall back to the default).
  factory SeekFallbackChoice.decode(Object? json) {
    if (json is String) {
      final skinId = seekSkinIdOf(json);
      if (skinId != null) return SkinFallback(skinId);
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
/// seek bar style for each queue entry.
final Setting<bool> seekSkinRandomSetting = Setting<bool>(
  'playback.seek_skin_random',
  false,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Settings key `playback.seek_skin_random_builtins`, default off: include
/// built-in seek bar styles in the random-per-song pool alongside readable
/// installed skins.
final Setting<bool> seekSkinRandomBuiltinsSetting = Setting<bool>(
  'playback.seek_skin_random_builtins',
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
