import 'json_read.dart';
import 'lyrics_code_read.dart';
import 'lyrics_spec.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';
import 'skin_contrast.dart';
import 'skin_warning.dart';

const int _black = 0x000000;
const int _white = 0xFFFFFF;

/// How solid the rows over the scene are, and the least a scene behind them
/// can make of their ground.
const double dialogRowAlpha = 0.86;

/// The grounds the words of a dialog skin stand on: its own, and its own over
/// the darkest and the lightest scene.
List<int> dialogGrounds(int background) => [
  background,
  skinBlend(background, dialogRowAlpha, _black),
  skinBlend(background, dialogRowAlpha, _white),
];

/// The keys of a `dialog` skin. Every one is optional; a wrong one gives the
/// built-in's value with a warning.
LyricsDialog readLyricsDialog(JsonObject raw, SeekbarFields f) {
  final dark = _object(raw, 'dark', 'lyrics.dark', f) ?? const {};
  final colors =
      _object(raw, 'colors', 'lyrics.colors', f) ?? const <String, Object?>{};
  final darkColors =
      _object(dark, 'colors', 'lyrics.dark.colors', f) ?? const {};
  // A code skin lays its dark colours flat; here they are under `colors`.
  if (dark.containsKey('background')) warnLyrics(f, 'lyrics.dark.background');
  if (dark.containsKey('frame') && !raw.containsKey('frame')) {
    warnLyrics(f, 'lyrics.dark.frame');
  }
  return LyricsDialog(
    light: _colours(colors, 'lyrics.colors', f),
    dark: darkColors.isEmpty
        ? null
        : _colours({...colors, ...darkColors}, 'lyrics.dark.colors', f),
    frame: _frame(raw, dark, f),
    mark: _mark(raw, f),
    portrait: _portrait(raw, f),
    scene: _scene(raw, dark, f),
    corners: f.pick(
      raw,
      'corners',
      'lyrics',
      DialogCorners.values,
      DialogCorners.round,
    ),
  );
}

JsonObject? _object(JsonObject raw, String key, String path, SeekbarFields f) {
  if (!raw.containsKey(key)) return null;
  final value = asObject(raw[key]);
  if (value == null) {
    warnLyrics(
      f,
      path,
      problem: SkinWarningProblem.wrongType,
      expectedType: SkinExpectedType.object,
    );
  }
  return value;
}

/// The picture named at `raw.image`; null with a warning when it has none.
String? _image(JsonObject raw, String path, SeekbarFields f) {
  final found = lyricsImagePath(raw['image']);
  if (found == null) {
    warnLyrics(
      f,
      '$path.image',
      problem: raw.containsKey('image')
          ? SkinWarningProblem.invalidPath
          : SkinWarningProblem.missing,
    );
  }
  return found;
}

LyricsDialogColours? _colours(JsonObject map, String path, SeekbarFields f) {
  if (map.isEmpty) return null;
  int? hex(Object? value) => value is String && seekbarHexColor.hasMatch(value)
      ? int.parse(value.substring(1), radix: 16)
      : null;
  final background = hex(map['background']);
  if (background == null) {
    warnLyrics(
      f,
      '$path.background',
      problem: map.containsKey('background')
          ? SkinWarningProblem.invalidColor
          : SkinWarningProblem.missing,
    );
    return null;
  }
  final grounds = dialogGrounds(background);
  final asked = hex(map['text']);
  if (map.containsKey('text') && asked == null) {
    warnLyrics(f, '$path.text', problem: SkinWarningProblem.invalidColor);
  }
  bool reads(int ink, List<int> on) =>
      lowestContrast(ink, on) >= codeTextContrast;
  // On a middle grey nothing reads over every scene: the rows are then drawn
  // solid, and the words only have to read on the ground.
  final held = [_black, _white, ?asked].any((ink) => reads(ink, grounds))
      ? grounds
      : [background];
  var text = asked;
  if (asked == null || !reads(asked, held)) {
    text = lowestContrast(_black, held) >= lowestContrast(_white, held)
        ? _black
        : _white;
    if (asked != null) {
      warnLyrics(
        f,
        '$path.text',
        problem: SkinWarningProblem.lowContrast,
        fallback: SkinWarningFallback.value,
        replacement: text == _black ? '#000000' : '#ffffff',
      );
    }
  }

  SkinColor? accent(String key) {
    final colour = f.optionalColour(map, key, path);
    // A theme role is not known yet: it is measured when drawn.
    if (colour is SkinRgbColor &&
        skinContrast(colour.rgb, background) < codeSideContrast) {
      warnLyrics(f, '$path.$key', problem: SkinWarningProblem.lowContrast);
      return null;
    }
    return colour;
  }

  return (
    background: background,
    text: text!,
    primary: accent('primary'),
    secondary: accent('secondary'),
  );
}

DialogFrame? _frame(JsonObject raw, JsonObject dark, SeekbarFields f) {
  final frame = _object(raw, 'frame', 'lyrics.frame', f);
  if (frame == null) return null;
  final image = _image(frame, 'lyrics.frame', f);
  if (image == null) return null;
  final darkFrame = _object(dark, 'frame', 'lyrics.dark.frame', f);
  final slice = f.number(
    frame,
    'slice',
    'lyrics.frame',
    lo: dialogSliceRange.min,
    hi: dialogSliceRange.max,
    fallback: 18,
  );
  return (
    image: image,
    darkImage: darkFrame == null
        ? null
        : _image(darkFrame, 'lyrics.dark.frame', f),
    slice: slice,
    inset: f.number(frame, 'inset', 'lyrics.frame', lo: 0, hi: 16, fallback: 9),
    edge: f.pick(
      frame,
      'edge',
      'lyrics.frame',
      DialogFrameEdge.values,
      DialogFrameEdge.stretch,
    ),
  );
}

DialogMarkSpec? _mark(JsonObject raw, SeekbarFields f) {
  final mark = _object(raw, 'mark', 'lyrics.mark', f);
  if (mark == null) return null;
  final image = _image(mark, 'lyrics.mark', f);
  if (image == null) return null;
  return (
    image: image,
    bob: f.motion(
      mark,
      'bob',
      'lyrics.mark',
      amount: seekbarBobRange,
      seconds: seekbarBobSecondsRange,
    ),
    spin: f.flag(mark, 'spin', 'lyrics.mark'),
  );
}

DialogPortraitSpec _portrait(JsonObject raw, SeekbarFields f) {
  const path = 'lyrics.portrait';
  final portrait = _object(raw, 'portrait', path, f);
  if (portrait == null) return dialogDefaultPortrait;
  // The app chooses whose picture it is.
  if (portrait.containsKey('image')) warnLyrics(f, '$path.image');
  var cells = f.integer(
    portrait,
    'cells',
    path,
    lo: 0,
    hi: dialogCellsRange.max,
    fallback: dialogDefaultPortrait.cells,
  );
  if (cells > 0 && cells < dialogCellsRange.min) {
    f.warn(
      SkinWarning(
        path: '$path.cells',
        problem: SkinWarningProblem.outOfRange,
        min: dialogCellsRange.min,
        max: dialogCellsRange.max,
        fallback: SkinWarningFallback.value,
        replacement: dialogCellsRange.min,
      ),
    );
    cells = dialogCellsRange.min;
  }
  return (
    place: f.pick(
      portrait,
      'place',
      path,
      DialogPlace.values,
      dialogDefaultPortrait.place,
    ),
    shape: f.pick(
      portrait,
      'shape',
      path,
      DialogShape.values,
      dialogDefaultPortrait.shape,
    ),
    cells: cells,
    duotone: _duotone(portrait, f),
    hard: f.flag(portrait, 'hard', path),
  );
}

(int, int)? _duotone(JsonObject portrait, SeekbarFields f) {
  if (!portrait.containsKey('duotone')) return null;
  final value = portrait['duotone'];
  if (value is List && value.length == 2) {
    final colours = [
      for (final c in value)
        if (c is String && seekbarHexColor.hasMatch(c))
          int.parse(c.substring(1), radix: 16),
    ];
    if (colours.length == 2) return (colours[0], colours[1]);
  }
  warnLyrics(
    f,
    'lyrics.portrait.duotone',
    problem: SkinWarningProblem.invalidColor,
  );
  return null;
}

List<DialogLayer> _scene(JsonObject raw, JsonObject dark, SeekbarFields f) {
  List<Object?> list(JsonObject map, String path) {
    if (!map.containsKey('scene')) return const [];
    final value = map['scene'];
    if (value is List) return value;
    warnLyrics(f, path);
    return const [];
  }

  final layers = list(raw, 'lyrics.scene');
  final darkLayers = list(dark, 'lyrics.dark.scene');
  if (layers.length > dialogLayerCap) {
    warnLyrics(
      f,
      'lyrics.scene',
      problem: SkinWarningProblem.outOfRange,
      fallback: SkinWarningFallback.dropped,
    );
  }
  final read = <DialogLayer>[];
  for (var i = 0; i < layers.length && i < dialogLayerCap; i++) {
    final layer = asObject(layers[i]);
    if (layer == null) {
      warnLyrics(
        f,
        'lyrics.scene',
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.object,
      );
      continue;
    }
    final image = _image(layer, 'lyrics.scene', f);
    if (image == null) continue;
    final other = i < darkLayers.length ? asObject(darkLayers[i]) : null;
    if (i < darkLayers.length && other == null) {
      warnLyrics(
        f,
        'lyrics.dark.scene',
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.object,
      );
    }
    read.add((
      image: image,
      darkImage: other == null ? null : _image(other, 'lyrics.dark.scene', f),
      drift: f.number(
        layer,
        'drift',
        'lyrics.scene',
        lo: dialogDriftRange.min,
        hi: dialogDriftRange.max,
        fallback: 0,
      ),
      pixelated: f.flag(layer, 'pixelated', 'lyrics.scene'),
    ));
  }
  return List.unmodifiable(read);
}
