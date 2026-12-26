import '../../platform/domain/setting.dart';
import '../../plugins/domain/skins/skin_install_id.dart';
import 'lyrics_style.dart';

const _skinPrefix = 'skin:';

/// What the user chose as the lyrics style: a built-in one or an installed
/// lyrics skin. Stored under `lyrics.style`.
sealed class LyricsStyleChoice {
  const LyricsStyleChoice();

  /// The stored wire value.
  String get wire;

  /// Throws [FormatException] for anything unknown; reading never rewrites
  /// the stored value.
  factory LyricsStyleChoice.decode(Object? json) {
    if (json is String && json.startsWith(_skinPrefix)) {
      final id = json.substring(_skinPrefix.length);
      if (isSkinInstallIdShape(id)) return SkinLyricsStyle(id);
    }
    return BuiltinLyricsStyle(enumByName(LyricsStyle.values, json));
  }
}

final class BuiltinLyricsStyle extends LyricsStyleChoice {
  const BuiltinLyricsStyle(this.style);

  final LyricsStyle style;

  @override
  String get wire => style.name;

  @override
  bool operator ==(Object other) =>
      other is BuiltinLyricsStyle && other.style == style;

  @override
  int get hashCode => Object.hash(BuiltinLyricsStyle, style);
}

final class SkinLyricsStyle extends LyricsStyleChoice {
  const SkinLyricsStyle(this.installId);

  final String installId;

  @override
  String get wire => '$_skinPrefix$installId';

  @override
  bool operator ==(Object other) =>
      other is SkinLyricsStyle && other.installId == installId;

  @override
  int get hashCode => Object.hash(SkinLyricsStyle, installId);
}
