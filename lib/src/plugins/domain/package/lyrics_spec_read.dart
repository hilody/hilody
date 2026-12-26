import 'json_read.dart';
import 'lyrics_code_read.dart';
import 'lyrics_dialog_read.dart';
import 'lyrics_spec.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';

/// Parses the `lyrics` block leniently. Null when its `kind` is not one of
/// [kinds] (made for a newer app). A wrong optional value gives its default;
/// a missing or unreadable `kind`, `rest`, `played` or `tileHeight` throws
/// `InvalidManifest('lyrics.<key>')`.
LyricsSpec? readLyricsSpec(
  Object? value, {
  required Set<LyricsSkinKind> kinds,
  SeekbarWarningCallback? onWarning,
}) {
  if (kinds.isEmpty) return null;
  final raw = asObject(value);
  if (raw == null) invalid('lyrics');
  final wire = raw['kind'];
  if (wire is! String) invalid('lyrics.kind');
  final kind = kinds.where((k) => k.name == wire).firstOrNull;
  if (kind == null) return null;
  final f = SeekbarFields(strict: false, onWarning: onWarning);
  final font = f.pick(
    raw,
    'font',
    'lyrics',
    LyricsSkinFont.values,
    LyricsSkinFont.sans,
  );
  // These have colours of their own shape, read with the rest of them.
  final colors = kind == LyricsSkinKind.code || kind == LyricsSkinKind.dialog
      ? (primary: null, secondary: null)
      : f.colors(raw, 'lyrics.colors');
  return LyricsSpec(
    kind: kind,
    font: font,
    primary: colors.primary,
    secondary: colors.secondary,
    scene: kind == LyricsSkinKind.scene ? _scene(raw, f) : null,
    code: kind == LyricsSkinKind.code ? readLyricsCode(raw, f) : null,
    dialog: kind == LyricsSkinKind.dialog ? readLyricsDialog(raw, f) : null,
  );
}

LyricsScene _scene(JsonObject raw, SeekbarFields f) {
  String image(String key) {
    final path = raw[key];
    if (path is! String || !seekbarImageAsset.hasMatch(path)) {
      invalid('lyrics.$key');
    }
    return path;
  }

  return (
    rest: image('rest'),
    played: image('played'),
    // No default: a missing or non-number height throws.
    tileHeight: f.numberIn(
      raw['tileHeight'],
      'lyrics.tileHeight',
      lyricsTileHeightRange.min,
      lyricsTileHeightRange.max,
      null,
    ),
    restTint: f.optionalColour(raw, 'restTint', 'lyrics'),
  );
}
