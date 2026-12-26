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

/// The keys of a `code` skin. Every one is optional; a wrong one gives its
/// default with a warning.
LyricsCode readLyricsCode(JsonObject raw, SeekbarFields f) {
  final activeLine = f.pick(
    raw,
    'activeLine',
    'lyrics',
    CodeActiveLine.values,
    CodeActiveLine.band,
  );
  final texture = raw.containsKey('texture')
      ? _texture(raw['texture'], f)
      : null;
  final (light, dark) = _themes(raw, f, activeLine, texture);
  final (caret, caretImage) = _caret(raw, f);
  return LyricsCode(
    light: light,
    dark: dark,
    statement: _statement(raw, f),
    comment: _comment(raw, f),
    functions: _functions(raw, f),
    numbers: _numbers(raw, f),
    activeLine: activeLine,
    caret: caret,
    caretImage: caretImage,
    texture: texture,
    pictures: _pictures(raw, f),
    glow: f.number(raw, 'glow', 'lyrics', lo: 0, hi: codeGlowCap, fallback: 0),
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
  if (!raw.containsKey('numbers')) return true;
  if (raw['numbers'] case final bool numbers) return numbers;
  warnLyrics(
    f,
    'lyrics.numbers',
    problem: SkinWarningProblem.wrongType,
    expectedType: SkinExpectedType.boolean,
  );
  return true;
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
  if (!raw.containsKey('statement')) return codeDefaultStatement;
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
  return codeDefaultStatement;
}

CodeComment _comment(JsonObject raw, SeekbarFields f) {
  if (!raw.containsKey('comment')) return codeDefaultComment;
  final found = _template(raw['comment'], 16);
  if (found != null) {
    // Trimmed away with the ends of the template.
    return (before: found.before, after: found.after);
  }
  warnLyrics(f, 'lyrics.comment');
  return codeDefaultComment;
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

(LyricsCodeColours?, LyricsCodeColours?) _themes(
  JsonObject raw,
  SeekbarFields f,
  CodeActiveLine activeLine,
  CodeTexture? texture,
) {
  JsonObject object(String key) {
    if (!raw.containsKey(key)) return const {};
    final value = asObject(raw[key]);
    if (value == null) {
      warnLyrics(
        f,
        'lyrics.$key',
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.object,
      );
    }
    return value ?? const {};
  }

  final colors = object('colors');
  final dark = object('dark');
  LyricsCodeColours? read(JsonObject map, String path) =>
      _colours(map, path, f, activeLine, texture);
  return (
    read(colors, 'lyrics.colors'),
    dark.isEmpty ? null : read({...colors, ...dark}, 'lyrics.dark'),
  );
}

/// One theme's colours, checked against every ground each can stand on; null
/// without a ground of the skin's own.
LyricsCodeColours? _colours(
  JsonObject map,
  String path,
  SeekbarFields f,
  CodeActiveLine activeLine,
  CodeTexture? texture,
) {
  if (map.isEmpty) return null;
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
  if (background.length != stops.length) {
    warnLyrics(f, '$path.background', problem: SkinWarningProblem.invalidColor);
  }
  if (background.isEmpty) {
    if (!map.containsKey('background')) {
      warnLyrics(f, '$path.background', problem: SkinWarningProblem.missing);
    }
    return null;
  }
  var line = fixed('line');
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
    primary: side('primary'),
    secondary: side('secondary'),
    function: side('function'),
    code: side('code'),
    comment: side('comment', least: codeTextContrast),
    // A caret and a bar, not letters: the ground alone, a rule or a dot
    // passing behind them.
    accent: side('accent', on: bare()),
    line: line,
    pattern: pattern,
  );
}
