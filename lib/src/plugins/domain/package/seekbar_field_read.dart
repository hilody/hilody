import 'json_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';

/// Callback notified in lenient mode for every wrong value replaced, clamped
/// or dropped. Implementations must not expect raw text values from the JSON.
typedef SeekbarWarningCallback = void Function(
  String path,
  String problem,
  String replacement,
);

/// Formats a numeric bound or replacement cleanly (`16` instead of `16.0`).
String formatSeekbarNum(num value) {
  final d = value.toDouble();
  if (d == d.truncateToDouble()) return d.toInt().toString();
  return d.toString();
}

/// Reads single values of the `seekbar` block.
///
/// Strict (install): the first wrong value stops with
/// `InvalidManifest('<path>')`. Lenient (load): a number out of range is
/// clamped, a wrong optional value gives its default, and only a value with
/// no default (`fallback` null) still throws, so the caller can drop the part
/// it belongs to. Never trusts the JSON: every type is checked.
class SeekbarFields {
  const SeekbarFields({required this.strict, this.onWarning});

  final bool strict;
  final SeekbarWarningCallback? onWarning;

  /// Records a lenient-mode warning when [onWarning] is set.
  void warn(String path, String problem, String replacement) {
    onWarning?.call(path, problem, replacement);
  }

  /// Strict: refuse every key of [raw] not in [allowed]; the path names it.
  void noUnknownKeys(JsonObject raw, Set<String> allowed, String path) {
    if (!strict) return;
    for (final key in raw.keys) {
      if (!allowed.contains(key)) invalid('$path.$key');
    }
  }

  /// [fallback] in lenient mode when there is one, else the problem.
  T refuse<T>(
    String path,
    T? fallback, {
    String problem = 'invalid value',
    String? replacement,
  }) {
    if (!strict && fallback != null) {
      warn(path, problem, replacement ?? '$fallback');
      return fallback;
    }
    invalid(path);
  }

  /// A number within [lo]..[hi] under `raw[key]`; [fallback] when absent.
  double number(
    JsonObject raw,
    String key,
    String path, {
    required double lo,
    required double hi,
    required double fallback,
  }) {
    if (!raw.containsKey(key)) return fallback;
    return numberIn(raw[key], '$path.$key', lo, hi, fallback);
  }

  /// [v] as a number within [lo]..[hi]: strict refuses a wrong type or a
  /// value out of range; lenient gives [fb] for a wrong type (throws when
  /// null) and clamps a value out of range.
  double numberIn(Object? v, String path, double lo, double hi, double? fb) {
    if (v is! num || !v.isFinite) {
      return refuse(
        path,
        fb,
        problem: 'expected number',
        replacement: fb == null ? null : formatSeekbarNum(fb),
      );
    }
    final n = v.toDouble();
    if (n >= lo && n <= hi) return n;
    if (strict) invalid(path);
    final clamped = n.clamp(lo, hi).toDouble();
    warn(
      path,
      'out of range ${formatSeekbarNum(lo)}..${formatSeekbarNum(hi)}',
      formatSeekbarNum(clamped),
    );
    return clamped;
  }

  /// An integer within [lo]..[hi] under `raw[key]`; [fallback] when absent.
  int integer(
    JsonObject raw,
    String key,
    String path, {
    required int lo,
    required int hi,
    required int fallback,
  }) {
    if (!raw.containsKey(key)) return fallback;
    final v = raw[key];
    if (v is! int) {
      return refuse(
        '$path.$key',
        fallback,
        problem: 'expected integer',
        replacement: '$fallback',
      );
    }
    if (v >= lo && v <= hi) return v;
    if (strict) invalid('$path.$key');
    final clamped = v.clamp(lo, hi);
    warn('$path.$key', 'out of range $lo..$hi', '$clamped');
    return clamped;
  }

  /// The member of [values] whose `name` is `raw[key]`; [fallback] when
  /// absent or (lenient) unknown.
  T pick<T extends Enum>(
    JsonObject raw,
    String key,
    String path,
    List<T> values,
    T fallback,
  ) {
    if (!raw.containsKey(key)) return fallback;
    final v = raw[key];
    for (final value in values) {
      if (value.name == v) return value;
    }
    return refuse(
      '$path.$key',
      fallback,
      problem: v is String ? 'unknown value' : 'expected string',
      replacement: fallback.name,
    );
  }

  /// `[a, b]` of numbers within [lo]..[hi]. Null [fallback] means required.
  List<double> pair(
    Object? v,
    String path, {
    required double lo,
    required double hi,
    List<double>? fallback,
  }) {
    if (v is! List || v.length != 2 || v.any((x) => x is! num || !x.isFinite)) {
      return refuse(
        path,
        fallback,
        problem: 'expected [a, b] numbers',
        replacement: fallback == null
            ? null
            : '[${formatSeekbarNum(fallback[0])}, ${formatSeekbarNum(fallback[1])}]',
      );
    }
    final a = (v[0] as num).toDouble();
    final b = (v[1] as num).toDouble();
    if (a >= lo && a <= hi && b >= lo && b <= hi) return [a, b];
    if (strict) invalid(path);
    final ca = a.clamp(lo, hi).toDouble();
    final cb = b.clamp(lo, hi).toDouble();
    warn(
      path,
      'out of range ${formatSeekbarNum(lo)}..${formatSeekbarNum(hi)}',
      '[${formatSeekbarNum(ca)}, ${formatSeekbarNum(cb)}]',
    );
    return [ca, cb];
  }

  /// `[min, max]` within [lo]..[hi] with min <= max. Strict refuses a
  /// reversed pair; lenient swaps it.
  List<double> range(
    Object? v,
    String path, {
    required double lo,
    required double hi,
  }) {
    final p = pair(v, path, lo: lo, hi: hi);
    if (p[0] <= p[1]) return p;
    if (strict) invalid(path);
    warn(
      path,
      'min greater than max',
      '[${formatSeekbarNum(p[1])}, ${formatSeekbarNum(p[0])}]',
    );
    return [p[1], p[0]];
  }

  /// A boolean under `raw[key]`; false when absent (or, lenient, wrong).
  bool flag(JsonObject raw, String key, String path) {
    if (!raw.containsKey(key)) return false;
    final v = raw[key];
    return v is bool
        ? v
        : refuse(
            '$path.$key',
            false,
            problem: 'expected boolean',
            replacement: 'false',
          );
  }

  /// A theme role or `#rrggbb`; null (lenient) when it is neither.
  /// [warningPath] lets callers avoid echoing untrusted map keys in warnings.
  SkinColor? colour(Object? v, String path, {String? warningPath}) {
    if (v is String) {
      for (final role in SkinRole.values) {
        if (role.name == v) return SkinRoleColor(role);
      }
      if (seekbarHexColor.hasMatch(v)) {
        return SkinRgbColor(int.parse(v.substring(1), radix: 16));
      }
    }
    if (strict) invalid(path);
    warn(warningPath ?? path, 'invalid color', 'default');
    return null;
  }

  /// Optional colour under `raw[key]`.
  SkinColor? optionalColour(JsonObject raw, String key, String path) =>
      raw.containsKey(key) ? colour(raw[key], '$path.$key') : null;
}
