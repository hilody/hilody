import '../../platform/domain/setting.dart';
import 'seek_bar_options.dart' show enumFieldOr;

/// How the colour boxes of the seek bar page are laid on the played part:
/// one colour, a blend from start to end, or a blend by the height of each
/// bar.
enum SeekPaintMode { solid, gradient, height }

/// `#RRGGBB` or `RRGGBB` (any case, outer spaces ignored) as an opaque ARGB
/// int; null when it is anything else. Eight digits (`RRGGBBAA`) are read too
/// and the alpha byte is dropped, as every colour here is opaque.
int? parseHexColor(String text) {
  final t = text.trim();
  final digits = t.startsWith('#') ? t.substring(1) : t;
  if (!RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(digits)) {
    return null;
  }
  return 0xFF000000 | int.parse(digits.substring(0, 6), radix: 16);
}

/// `#RRGGBB` of [argb] (alpha dropped), upper case.
String formatHexColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The value of one colour box: the app's own colour for that box, or a
/// colour the user picked.
sealed class SeekBoxColour {
  const SeekBoxColour();

  /// `"app"` or `"#RRGGBB"`; anything else is [SeekBoxApp].
  factory SeekBoxColour.fromJson(Object? json) {
    if (json is String) {
      final argb = parseHexColor(json);
      if (argb != null) return SeekBoxCustom(argb);
    }
    return const SeekBoxApp();
  }

  Object toJson();
}

/// The box follows the app colour of its role (see `seekColoursOf`).
final class SeekBoxApp extends SeekBoxColour {
  const SeekBoxApp();

  @override
  Object toJson() => 'app';

  @override
  bool operator ==(Object other) => other is SeekBoxApp;

  @override
  int get hashCode => (SeekBoxApp).hashCode;
}

/// A picked colour; alpha is always opaque.
final class SeekBoxCustom extends SeekBoxColour {
  const SeekBoxCustom(int argb) : argb = 0xFF000000 | (argb & 0xFFFFFF);

  final int argb;

  @override
  Object toJson() => formatHexColor(argb);

  @override
  bool operator ==(Object other) =>
      other is SeekBoxCustom && other.argb == argb;

  @override
  int get hashCode => Object.hash(SeekBoxCustom, argb);
}

/// The Màu section of the seek bar page: the fill [mode] and one value per
/// colour box. [a] is Màu / Đầu / Thấp, [b] is Cuối / Cao; [b] is unused in
/// [SeekPaintMode.solid] but kept, so going back to a two-box mode finds it.
class SeekPaint {
  const SeekPaint({
    this.mode = SeekPaintMode.solid,
    this.a = const SeekBoxApp(),
    this.b = const SeekBoxApp(),
  });

  static const defaults = SeekPaint();

  final SeekPaintMode mode;
  final SeekBoxColour a;
  final SeekBoxColour b;

  /// False when anything differs from the defaults, a hidden [b] included
  /// (the reset button shows then).
  bool get isDefault => this == defaults;

  SeekPaint copyWith({
    SeekPaintMode? mode,
    SeekBoxColour? a,
    SeekBoxColour? b,
  }) => SeekPaint(mode: mode ?? this.mode, a: a ?? this.a, b: b ?? this.b);

  /// Each field falls back to its default alone when bad or missing; a value
  /// that is not a map throws, so the setting takes its default.
  factory SeekPaint.fromJson(Object? json) {
    if (json is! Map) throw FormatException('not a colour map: $json');
    final m = {for (final e in json.entries) e.key.toString(): e.value};
    return SeekPaint(
      mode: enumFieldOr(SeekPaintMode.values, m, 'mode', defaults.mode),
      a: SeekBoxColour.fromJson(m['a']),
      b: SeekBoxColour.fromJson(m['b']),
    );
  }

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'a': a.toJson(),
    'b': b.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is SeekPaint && other.mode == mode && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(mode, a, b);
}

/// Settings key `playback.seek_bar_paint`.
final Setting<SeekPaint> seekPaintSetting = Setting(
  'playback.seek_bar_paint',
  SeekPaint.defaults,
  decode: SeekPaint.fromJson,
  encode: (v) => v.toJson(),
);
