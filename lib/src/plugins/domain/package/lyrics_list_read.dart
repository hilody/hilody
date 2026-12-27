import '../../../foundation/text/unsafe_text.dart';
import 'json_read.dart';
import 'lyrics_spec.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';
import 'skin_contrast.dart';
import 'skin_warning.dart';
import 'text_clean.dart';

const int _black = 0x000000;
const int _white = 0xFFFFFF;

/// The least the words and comments, and the other colours, must read.
const double codeTextContrast = 4.5;
const double codeSideContrast = 3;

final _rightToLeft = RegExp('[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');
final _token = RegExp(r'\{(artist|fn)\}');
final _function = RegExp(r'^[\p{L}\p{M}\p{N}]{1,12}$', unicode: true);

/// The keys of a `list` skin that a scene draws nothing of.
const List<String> lyricsListKeys = [
  'past',
  'upcoming',
  'activeLine',
  'statement',
  'functions',
  'comment',
  'numbers',
  'caret',
  'pictures',
  'texture',
  'glow',
  'gap',
  'activeWord',
  'ball',
];

/// Keys that say something only about typed words.
const List<String> _typedKeys = [
  'statement',
  'functions',
  'comment',
  'numbers',
  'caret',
  'pictures',
];
const List<String> _typedColourKeys = ['artist', 'function', 'code'];

/// The colours that are checked against a ground of the skin's own.
const List<String> lyricsGroundColourKeys = [
  'text',
  'comment',
  'line',
  'pattern',
  ..._typedColourKeys,
];

/// The keys of a `list` skin without a scene. Every one is optional; a wrong
/// one gives its default with a warning.
({LyricsList list, SkinColor? primary, SkinColor? darkPrimary}) readLyricsList(
  JsonObject raw,
  SeekbarFields f,
) {
  final reveal = f.pick(
    raw,
    'reveal',
    'lyrics',
    LyricsReveal.values,
    LyricsReveal.sweep,
  );
  final typed = reveal == LyricsReveal.type;
  final bounces = reveal == LyricsReveal.bounce;
  String? ballImage;
  if (raw.containsKey('ball')) {
    if (bounces) {
      ballImage = _ball(raw['ball'], f);
    } else {
      warnCombination(f, 'lyrics.ball');
    }
  }
  final past = f.pick(
    raw,
    'past',
    'lyrics',
    LyricsOtherLines.values,
    LyricsOtherLines.dim,
  );
  final upcoming = f.pick(
    raw,
    'upcoming',
    'lyrics',
    LyricsOtherLines.values,
    typed ? LyricsOtherLines.hide : LyricsOtherLines.dim,
  );
  final activeLine = f.pick(
    raw,
    'activeLine',
    'lyrics',
    CodeActiveLine.values,
    CodeActiveLine.fill,
  );
  var gap = f.pick(raw, 'gap', 'lyrics', LyricsGap.values, LyricsGap.notes);
  if (typed && raw.containsKey('gap')) {
    warnCombination(f, 'lyrics.gap');
    gap = LyricsGap.notes;
  }
  var texture = raw.containsKey('texture') ? _texture(raw['texture'], f) : null;
  // Drawn by the rows of code.
  if (!typed &&
      (texture == CodeTexture.ruled || texture == CodeTexture.guides)) {
    warnCombination(f, 'lyrics.texture');
    texture = null;
  }
  final (light, dark, primary, darkPrimary) = _themes(
    raw,
    f,
    typed,
    activeLine,
    texture,
    bounces,
  );
  final activeWord = _activeWord(raw, f);
  if (activeWord != null) {
    for (final theme in {light, dark ?? light}) {
      _checkWord(activeWord, theme, theme == null ? primary : null, f);
    }
  }
  var keys = raw;
  if (!typed) {
    for (final key in _typedKeys) {
      if (raw.containsKey(key)) warnCombination(f, 'lyrics.$key');
    }
    keys = {
      for (final MapEntry(:key, :value) in raw.entries)
        if (!_typedKeys.contains(key)) key: value,
    };
  }
  final (caret, caretImage) = _caret(keys, f);
  return (
    list: LyricsList(
      reveal: reveal,
      past: past,
      upcoming: upcoming,
      light: light,
      dark: dark,
      statement: _statement(keys, f),
      comment: _comment(keys, f),
      functions: _functions(keys, f),
      numbers: _numbers(keys, f),
      activeLine: activeLine,
      caret: caret,
      caretImage: caretImage,
      texture: texture,
      gap: gap,
      activeWord: activeWord,
      ballImage: ballImage,
      pictures: _pictures(keys, f),
      glow: f.number(
        raw,
        'glow',
        'lyrics',
        lo: 0,
        hi: codeGlowCap,
        fallback: 0,
      ),
    ),
    primary: primary,
    darkPrimary: darkPrimary,
  );
}

LyricsActiveWord? _activeWord(JsonObject raw, SeekbarFields f) {
  final map = lyricsObject(raw, 'activeWord', 'lyrics.activeWord', f);
  if (map == null) return null;
  final mark = f.pick(
    map,
    'mark',
    'lyrics.activeWord',
    LyricsWordMark.values,
    LyricsWordMark.none,
  );
  var markColor = f.optionalColour(map, 'markColor', 'lyrics.activeWord');
  if (markColor != null && mark == LyricsWordMark.none) {
    warnCombination(f, 'lyrics.activeWord.markColor');
    markColor = null;
  }
  return (
    color: f.optionalColour(map, 'color', 'lyrics.activeWord'),
    mark: mark,
    markColor: markColor,
  );
}

/// Warns of a colour of [word] that will not be drawn over [theme]. A theme
/// role is only known when it is drawn, and is held to the same rule there.
void _checkWord(
  LyricsActiveWord word,
  LyricsListColours? theme,
  SkinColor? primary,
  SeekbarFields f,
) {
  int? rgb(SkinColor? colour) => colour is SkinRgbColor ? colour.rgb : null;
  final color = rgb(word.color);
  final markColor = rgb(word.markColor);
  final accent = rgb(theme?.primary ?? primary);
  final pill = word.mark == LyricsWordMark.pill;
  final underline = word.mark == LyricsWordMark.underline;
  // Without a ground of the skin's own only a pill's is known.
  if (!pill && theme == null) return;
  final found = activeWordColours(
    pill: pill,
    underline: underline,
    color: color,
    markColor: markColor,
    accent: accent ?? markColor ?? theme?.text ?? _black,
    words: theme?.text ?? _black,
    grounds: theme == null
        ? const []
        : [...codeGroundSteps(theme.background), ?theme.line],
    unsung: 1,
  );
  void warn(String key) => warnLyrics(
    f,
    'lyrics.activeWord.$key',
    problem: SkinWarningProblem.lowContrast,
    fallback: SkinWarningFallback.dropped,
  );
  if (found.dropsMarkColor) warn('markColor');
  // On a pill of an accent not known yet, the letters may still read.
  if (found.dropsColor && (!pill || accent != null)) {
    warn('color');
  } else if (found.dropsColor && markColor != null && !found.dropsMarkColor) {
    warn('markColor');
  }
}

/// A key that needs another one, or does not go with one, is left out.
void warnCombination(SeekbarFields f, String path) => warnLyrics(
  f,
  path,
  problem: SkinWarningProblem.wrongCombination,
  fallback: SkinWarningFallback.dropped,
);

/// The object at `raw[key]`; null when absent or, with a warning, not one.
JsonObject? lyricsObject(
  JsonObject raw,
  String key,
  String path,
  SeekbarFields f,
) {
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

/// `colors` and `dark.colors` of [raw].
({JsonObject colors, JsonObject darkColors}) lyricsColourMaps(
  JsonObject raw,
  SeekbarFields f,
) {
  final dark = lyricsObject(raw, 'dark', 'lyrics.dark', f) ?? const {};
  // The colours of the dark theme are under `colors`, as in a dialog skin.
  if (dark.containsKey('background')) warnLyrics(f, 'lyrics.dark.background');
  return (
    colors: lyricsObject(raw, 'colors', 'lyrics.colors', f) ?? const {},
    darkColors:
        lyricsObject(dark, 'colors', 'lyrics.dark.colors', f) ?? const {},
  );
}

void warnLyrics(
  SeekbarFields f,
  String path, {
  SkinWarningProblem problem = SkinWarningProblem.unknownValue,
  SkinWarningFallback fallback = SkinWarningFallback.defaultValue,
  SkinExpectedType? expectedType,
  Object? replacement,
}) => f.warn(
  SkinWarning(
    path: path,
    problem: problem,
    fallback: fallback,
    expectedType: expectedType,
    replacement: replacement,
  ),
);

CodeTexture? _texture(Object? value, SeekbarFields f) {
  final found = CodeTexture.values.where((t) => t.name == value).firstOrNull;
  if (found == null) warnLyrics(f, 'lyrics.texture');
  return found;
}

bool _numbers(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('numbers')) return false;
  if (raw['numbers'] case final bool numbers) return numbers;
  warnLyrics(
    f,
    'lyrics.numbers',
    problem: SkinWarningProblem.wrongType,
    expectedType: SkinExpectedType.boolean,
  );
  return false;
}

/// A template of at most [cap] runes holding `{text}` once, without the
/// characters that hide or turn text around; null when it is not one.
({String before, String after})? _template(Object? value, int cap) {
  if (value is! String) return null;
  final text = cleanText(value);
  // Half a character cannot be laid out.
  if (text.runes.length > cap ||
      _rightToLeft.hasMatch(text) ||
      hasUnpairedSurrogate(text)) {
    return null;
  }
  final parts = text.split('{text}');
  return parts.length == 2 ? (before: parts[0], after: parts[1]) : null;
}

CodeStatement _statement(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('statement')) return codeNoStatement;
  final found = _template(raw['statement'], 48);
  if (found != null && found.before.runes.length <= 32) {
    final (:before, :after) = found;
    final names = [for (final m in _token.allMatches('$before\n$after')) m[1]];
    // Apart, so that what stands around the words cannot make a name.
    final braces = '$before\n$after'.replaceAll(_token, '');
    if (!braces.contains('{') &&
        !braces.contains('}') &&
        names.where((n) => n == 'artist').length <= 1 &&
        names.where((n) => n == 'fn').length <= 2) {
      final quoted =
          before.isNotEmpty && '"\'“'.contains(before[before.length - 1]);
      final close = quoted && after.isNotEmpty && '"\'”'.contains(after[0])
          ? after[0]
          : '';
      return (
        head: quoted ? before.substring(0, before.length - 1) : before,
        open: quoted ? before[before.length - 1] : '',
        close: close,
        tail: after.substring(close.length),
      );
    }
  }
  warnLyrics(f, 'lyrics.statement');
  return codeNoStatement;
}

CodeComment _comment(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('comment')) return codeNoComment;
  final found = _template(raw['comment'], 16);
  if (found != null) {
    // Trimmed away with the ends of the template.
    return (before: found.before, after: found.after);
  }
  warnLyrics(f, 'lyrics.comment');
  return codeNoComment;
}

List<String> _functions(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('functions')) return const [];
  final value = raw['functions'];
  if (value is! List) {
    warnLyrics(f, 'lyrics.functions');
    return const [];
  }
  final names = [
    for (final name in value)
      if (name is String &&
          _function.hasMatch(name) &&
          !_rightToLeft.hasMatch(name))
        name,
  ];
  if (names.length != value.length || names.length > 16 || names.isEmpty) {
    warnLyrics(f, 'lyrics.functions');
  }
  return List.unmodifiable(names.take(16));
}

String? lyricsImagePath(Object? value) =>
    value is String && seekbarImageAsset.hasMatch(value) ? value : null;

(CodeCaretShape, String?) _caret(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('caret')) return (CodeCaretShape.bar, null);
  final value = raw['caret'];
  if (asObject(value) case final caret?) {
    if (lyricsImagePath(caret['image']) case final path?) {
      return (CodeCaretShape.bar, path);
    }
  }
  final shape = CodeCaretShape.values.where((s) => s.name == value).firstOrNull;
  if (shape == null) warnLyrics(f, 'lyrics.caret');
  return (shape ?? CodeCaretShape.bar, null);
}

List<String> _pictures(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('pictures')) return const [];
  final value = raw['pictures'];
  if (value is! List) {
    warnLyrics(f, 'lyrics.pictures');
    return const [];
  }
  final paths = [for (final path in value) ?lyricsImagePath(path)];
  if (paths.length != value.length || paths.length > codePictureCap) {
    warnLyrics(f, 'lyrics.pictures', problem: SkinWarningProblem.invalidPath);
  }
  return List.unmodifiable(paths.take(codePictureCap));
}

/// The picture of `ball`; null is the dot.
String? _ball(Object? value, SeekbarFields f) {
  if (value == 'dot') return null;
  final path = lyricsImagePath(asObject(value)?['image']);
  if (path == null) warnLyrics(f, 'lyrics.ball');
  return path;
}

/// Both themes, and `primary` of each, which may stand without a ground.
(LyricsListColours?, LyricsListColours?, SkinColor?, SkinColor?) _themes(
  JsonObject raw,
  SeekbarFields f,
  bool typed,
  CodeActiveLine activeLine,
  CodeTexture? texture,
  bool bounces,
) {
  var (:colors, :darkColors) = lyricsColourMaps(raw, f);
  JsonObject kept(JsonObject map, String path) {
    if (typed) return map;
    for (final key in _typedColourKeys) {
      if (map.containsKey(key)) warnCombination(f, '$path.$key');
    }
    return {
      for (final MapEntry(:key, :value) in map.entries)
        if (!_typedColourKeys.contains(key)) key: value,
    };
  }

  colors = kept(colors, 'lyrics.colors');
  darkColors = kept(darkColors, 'lyrics.dark.colors');
  bool needsGround(JsonObject map) =>
      lyricsGroundColourKeys.any(map.containsKey);
  LyricsListColours? read(JsonObject map, String path) =>
      _colours(map, path, f, activeLine, texture, bounces);

  final grounded = colors.containsKey('background');
  final light = grounded ? read(colors, 'lyrics.colors') : null;
  if (!grounded && needsGround(colors)) {
    warnLyrics(
      f,
      'lyrics.colors.background',
      problem: SkinWarningProblem.missing,
    );
  }
  LyricsListColours? dark;
  final merged = {...colors, ...darkColors};
  if (darkColors.isNotEmpty) {
    if (merged.containsKey('background')) {
      dark = read(merged, 'lyrics.dark.colors');
    } else if (needsGround(darkColors) && !needsGround(colors)) {
      warnLyrics(
        f,
        'lyrics.dark.colors.background',
        problem: SkinWarningProblem.missing,
      );
    }
  }
  return (
    light,
    dark,
    light != null
        ? light.primary
        : f.optionalColour(colors, 'primary', 'lyrics.colors'),
    !darkColors.containsKey('primary')
        ? null
        : dark != null
        ? dark.primary
        : f.optionalColour(darkColors, 'primary', 'lyrics.dark.colors'),
  );
}

/// One theme's colours, checked against every ground each can stand on; null
/// without a ground of the skin's own.
LyricsListColours? _colours(
  JsonObject map,
  String path,
  SeekbarFields f,
  CodeActiveLine activeLine,
  CodeTexture? texture,
  bool bounces,
) {
  int? hex(Object? value) => value is String && seekbarHexColor.hasMatch(value)
      ? int.parse(value.substring(1), radix: 16)
      : null;
  // A theme role is not known yet, so it cannot be checked.
  int? fixed(String key) {
    if (!map.containsKey(key)) return null;
    final colour = hex(map[key]);
    if (colour == null) {
      warnLyrics(f, '$path.$key', problem: SkinWarningProblem.invalidColor);
    }
    return colour;
  }

  final stops = switch (map['background']) {
    final List<Object?> list => list,
    final Object one => [one],
    null => const <Object?>[],
  };
  var background = [for (final stop in stops.take(3)) ?hex(stop)];
  // An empty list declares no ground at all.
  if (stops.isEmpty || background.length != stops.length) {
    warnLyrics(f, '$path.background', problem: SkinWarningProblem.invalidColor);
  }
  if (background.isEmpty) return null;
  var line = fixed('line');
  // Nothing marks the line then, so no words stand on its colour.
  if (activeLine == CodeActiveLine.none) line = null;
  var pattern = fixed('pattern');
  final asked = fixed('text');

  List<int> bare() => codeGroundSteps(background);
  List<int> patterned() => codeTexturedGrounds(bare(), texture, pattern);
  List<int> grounds() => [...bare(), ?line, ...patterned()];

  /// The words' colour that reads on every ground, or null.
  int? readable() {
    final all = grounds();
    if (asked != null && lowestContrast(asked, all) >= codeTextContrast) {
      return asked;
    }
    final other = lowestContrast(_black, all) >= lowestContrast(_white, all)
        ? _black
        : _white;
    return lowestContrast(other, all) >= codeTextContrast ? other : null;
  }

  // Too much light and dark at once: give up grounds until words can read.
  var text = readable();
  if (text == null && background.length > 1) {
    background = [background.first];
    warnLyrics(
      f,
      '$path.background',
      problem: SkinWarningProblem.lowContrast,
      fallback: SkinWarningFallback.dropped,
    );
    text = readable();
  }
  for (final key in const ['line', 'pattern']) {
    if (text != null) break;
    if ((key == 'line' ? line : pattern) == null) continue;
    if (key == 'line') {
      line = null;
    } else {
      pattern = null;
    }
    warnLyrics(
      f,
      '$path.$key',
      problem: SkinWarningProblem.lowContrast,
      fallback: SkinWarningFallback.dropped,
    );
    text = readable();
  }
  // One ground always takes black or white.
  final words = text!;
  if (asked != null && asked != words) {
    warnLyrics(
      f,
      '$path.text',
      problem: SkinWarningProblem.lowContrast,
      fallback: SkinWarningFallback.value,
      replacement: words == _black ? '#000000' : '#ffffff',
    );
  }

  // Under a marker only the words stand on the line's colour.
  final beside = [
    ...bare(),
    if (activeLine != CodeActiveLine.marker) ?line,
    ...patterned(),
  ];
  SkinColor? side(
    String key, {
    double least = codeSideContrast,
    List<int>? on,
  }) {
    final colour = f.optionalColour(map, key, path);
    if (colour is SkinRgbColor &&
        lowestContrast(colour.rgb, on ?? beside) < least) {
      warnLyrics(f, '$path.$key', problem: SkinWarningProblem.lowContrast);
      return null;
    }
    return colour;
  }

  return (
    background: List.unmodifiable(background),
    text: words,
    artist: side('artist'),
    function: side('function'),
    code: side('code'),
    comment: side('comment', least: codeTextContrast),
    // A caret and a bar, not letters: the ground alone, a rule or a dot
    // passing behind them. A bouncing ball also crosses the sung line's colour.
    primary: side('primary', on: [...bare(), if (bounces) ?line]),
    line: line,
    pattern: pattern,
  );
}
