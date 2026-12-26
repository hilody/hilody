import 'skin_warning.dart';
import 'json_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';

/// Callback notified in lenient mode for every wrong value replaced, clamped
/// or dropped. Warnings never echo raw string text from the JSON.
typedef SeekbarWarningCallback = void Function(SkinWarning warning);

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
  void warn(SkinWarning warning) {
    onWarning?.call(warning);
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
    required SkinWarning Function() warning,
  }) {
    if (!strict && fallback != null) {
      if (onWarning != null) warn(warning());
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
        warning: () => SkinWarning(
          path: path,
          problem: SkinWarningProblem.wrongType,
          expectedType: SkinExpectedType.number,
          fallback: SkinWarningFallback.value,
          replacement: fb,
        ),
      );
    }
    final n = v.toDouble();
    if (n >= lo && n <= hi) return n;
    if (strict) invalid(path);
    final clamped = n.clamp(lo, hi).toDouble();
    warn(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.outOfRange,
        min: lo,
        max: hi,
        fallback: SkinWarningFallback.value,
        replacement: clamped,
      ),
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
        warning: () => SkinWarning(
          path: '$path.$key',
          problem: SkinWarningProblem.wrongType,
          expectedType: SkinExpectedType.integer,
          fallback: SkinWarningFallback.value,
          replacement: fallback,
        ),
      );
    }
    if (v >= lo && v <= hi) return v;
    if (strict) invalid('$path.$key');
    final clamped = v.clamp(lo, hi);
    warn(
      SkinWarning(
        path: '$path.$key',
        problem: SkinWarningProblem.outOfRange,
        min: lo,
        max: hi,
        fallback: SkinWarningFallback.value,
        replacement: clamped,
      ),
    );
    return clamped;
  }

  /// The member of [values] whose wire name ([wireName], defaulting to `name`)
  /// is `raw[key]`; [fallback] when absent or (lenient) unknown.
  T pick<T extends Enum>(
    JsonObject raw,
    String key,
    String path,
    List<T> values,
    T fallback, {
    String Function(T)? wireName,
  }) {
    if (!raw.containsKey(key)) return fallback;
    final v = raw[key];
    String wireOf(T value) => wireName == null ? value.name : wireName(value);
    for (final value in values) {
      if (wireOf(value) == v) return value;
    }
    return refuse(
      '$path.$key',
      fallback,
      warning: () => v is String
          ? SkinWarning(
              path: '$path.$key',
              problem: SkinWarningProblem.unknownValue,
              fallback: SkinWarningFallback.value,
              replacement: wireOf(fallback),
            )
          : SkinWarning(
              path: '$path.$key',
              problem: SkinWarningProblem.wrongType,
              expectedType: SkinExpectedType.string,
              fallback: SkinWarningFallback.value,
              replacement: wireOf(fallback),
            ),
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
        warning: () => SkinWarning(
          path: path,
          problem: SkinWarningProblem.wrongType,
          expectedType: SkinExpectedType.numberPair,
          fallback: SkinWarningFallback.value,
          replacement: fallback == null
              ? null
              : List<double>.unmodifiable(fallback),
        ),
      );
    }
    final a = (v[0] as num).toDouble();
    final b = (v[1] as num).toDouble();
    if (a >= lo && a <= hi && b >= lo && b <= hi) return [a, b];
    if (strict) invalid(path);
    final ca = a.clamp(lo, hi).toDouble();
    final cb = b.clamp(lo, hi).toDouble();
    warn(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.outOfRange,
        min: lo,
        max: hi,
        fallback: SkinWarningFallback.value,
        replacement: List<double>.unmodifiable([ca, cb]),
      ),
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
    final swapped = [p[1], p[0]];
    warn(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.reversedRange,
        fallback: SkinWarningFallback.value,
        replacement: List<double>.unmodifiable(swapped),
      ),
    );
    return swapped;
  }

  /// `[amount, seconds]` under `raw[key]`; null when absent. Strict refuses a
  /// wrong type or a value out of range; lenient drops a wrong type and clamps
  /// each number to its own range, so zero or negative seconds never get
  /// through.
  SeekbarMotion? motion(
    JsonObject raw,
    String key,
    String path, {
    required ({double min, double max}) amount,
    required ({double min, double max}) seconds,
  }) {
    if (!raw.containsKey(key)) return null;
    final at = '$path.$key';
    final v = raw[key];
    if (v is! List || v.length != 2 || v.any((x) => x is! num || !x.isFinite)) {
      if (strict) invalid(at);
      warn(
        SkinWarning(
          path: at,
          problem: SkinWarningProblem.wrongType,
          expectedType: SkinExpectedType.numberPair,
          fallback: SkinWarningFallback.defaultValue,
        ),
      );
      return null;
    }
    // One warning a value: `numberIn` names the range it was held to.
    return (
      amount: numberIn(v[0], at, amount.min, amount.max, null),
      seconds: numberIn(v[1], at, seconds.min, seconds.max, null),
    );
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
            warning: () => SkinWarning(
              path: '$path.$key',
              problem: SkinWarningProblem.wrongType,
              expectedType: SkinExpectedType.boolean,
              fallback: SkinWarningFallback.value,
              replacement: false,
            ),
          );
  }

  /// `colors {primary, secondary}` of [block]; [path] names the `colors` key.
  ({SkinColor? primary, SkinColor? secondary}) colors(
    JsonObject block,
    String path,
  ) {
    const none = (primary: null, secondary: null);
    if (!block.containsKey('colors')) return none;
    final raw = asObject(block['colors']);
    if (raw == null) {
      return refuse(
        path,
        none,
        warning: () => SkinWarning(
          path: path,
          problem: SkinWarningProblem.wrongType,
          expectedType: SkinExpectedType.object,
          fallback: SkinWarningFallback.defaultValue,
        ),
      );
    }
    noUnknownKeys(raw, const {'primary', 'secondary'}, path);
    return (
      primary: optionalColour(raw, 'primary', path),
      secondary: optionalColour(raw, 'secondary', path),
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
    warn(
      SkinWarning(
        path: warningPath ?? path,
        problem: SkinWarningProblem.invalidColor,
        fallback: SkinWarningFallback.defaultValue,
      ),
    );
    return null;
  }

  /// Optional colour under `raw[key]`.
  SkinColor? optionalColour(JsonObject raw, String key, String path) =>
      raw.containsKey(key) ? colour(raw[key], '$path.$key') : null;
}
