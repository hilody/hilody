import 'json_read.dart';
import 'lyrics_list_read.dart';
import 'lyrics_dialog_read.dart';
import 'lyrics_spec.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';

/// Parses the `lyrics` block leniently. Null when its `kind` is not one of
/// [kinds] (made for a newer app). A wrong optional value gives its default;
/// a missing or unreadable `kind`, or `rest`, `played` or `tileHeight` of a
/// `scene`, throws `InvalidManifest('lyrics.<key>')`.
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
  switch (kind) {
    case LyricsSkinKind.list:
      return raw.containsKey('scene')
          ? _sceneSkin(raw, font, f)
          : _listSkin(raw, font, f);
    case LyricsSkinKind.chat || LyricsSkinKind.route:
      final colors = f.colors(raw, 'lyrics.colors');
      return LyricsSpec(
        kind: kind,
        font: font,
        align: kind == LyricsSkinKind.route ? _align(raw, f) : null,
        primary: colors.primary,
        secondary: colors.secondary,
      );
    case LyricsSkinKind.dialog:
      return LyricsSpec(
        kind: kind,
        font: font,
        dialog: readLyricsDialog(raw, f),
      );
  }
}

LyricsSkinAlign? _align(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('align')) return null;
  final found = LyricsSkinAlign.values
      .where((a) => a.name == raw['align'])
      .firstOrNull;
  if (found == null) warnLyrics(f, 'lyrics.align');
  return found;
}

LyricsSpec _listSkin(JsonObject raw, LyricsSkinFont font, SeekbarFields f) {
  final (:list, :primary, :darkPrimary) = readLyricsList(raw, f);
  var align = _align(raw, f);
  // Rows of code are typed from the left.
  if (list.reveal == LyricsReveal.type && align == LyricsSkinAlign.center) {
    warnCombination(f, 'lyrics.align');
    align = LyricsSkinAlign.start;
  }
  return LyricsSpec(
    kind: LyricsSkinKind.list,
    font: font,
    align: align,
    primary: primary,
    darkPrimary: darkPrimary,
    list: list,
  );
}

/// A scene draws its own rows and pictures: of the other keys only `align`,
/// `font`, `reveal: "sweep"` and `colors.primary` go with it.
LyricsSpec _sceneSkin(JsonObject raw, LyricsSkinFont font, SeekbarFields f) {
  final scene = _scene(raw['scene'], f);
  for (final key in lyricsListKeys) {
    if (raw.containsKey(key)) warnCombination(f, 'lyrics.$key');
  }
  if (raw.containsKey('reveal') && raw['reveal'] != LyricsReveal.sweep.name) {
    warnCombination(f, 'lyrics.reveal');
  }
  final (:colors, :darkColors) = lyricsColourMaps(raw, f);
  SkinColor? primary(JsonObject map, String path) {
    for (final key in lyricsGroundColourKeys) {
      if (map.containsKey(key)) warnCombination(f, '$path.$key');
    }
    if (map.containsKey('background')) {
      warnCombination(f, '$path.background');
    }
    return f.optionalColour(map, 'primary', path);
  }

  return LyricsSpec(
    kind: LyricsSkinKind.list,
    font: font,
    align: _align(raw, f),
    primary: primary(colors, 'lyrics.colors'),
    darkPrimary: primary(darkColors, 'lyrics.dark.colors'),
    scene: scene,
  );
}

LyricsScene _scene(Object? value, SeekbarFields f) {
  final raw = asObject(value);
  if (raw == null) invalid('lyrics.scene');
  String image(String key) {
    final path = raw[key];
    if (path is! String || !seekbarImageAsset.hasMatch(path)) {
      invalid('lyrics.scene.$key');
    }
    return path;
  }

  return (
    rest: image('rest'),
    played: image('played'),
    // No default: a missing or non-number height throws.
    tileHeight: f.numberIn(
      raw['tileHeight'],
      'lyrics.scene.tileHeight',
      lyricsTileHeightRange.min,
      lyricsTileHeightRange.max,
      null,
    ),
    restTint: f.optionalColour(raw, 'restTint', 'lyrics.scene'),
  );
}
