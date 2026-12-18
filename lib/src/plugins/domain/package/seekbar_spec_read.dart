import '../skins/skin_warning.dart';
import 'json_read.dart';
import 'package_problem.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_part_read.dart';
import 'seekbar_spec.dart';
import 'seekbar_track_read.dart';

const _topKeys = {'track', 'colors', 'baseline', 'glow', 'thumb', 'emitter'};

/// Parses the `seekbar` block, the one reader of the wire format.
///
/// [strict] (install): the first wrong value stops with
/// `InvalidManifest('seekbar.<path>')`; an unknown key at any level is wrong
/// too. Not strict (load):
/// never throws; unknown keys are ignored, numbers are clamped, a thumb or
/// emitter that cannot be read is dropped, an unreadable track becomes a flat
/// one. When [onWarning] is given in lenient mode, every wrong value reports
/// its key path, problem, and replacement without echoing raw text values.
SeekbarSpec readSeekbarSpec(
  Object? value, {
  required bool strict,
  SeekbarWarningCallback? onWarning,
}) {
  final f = SeekbarFields(strict: strict, onWarning: onWarning);
  final raw = asObject(value);
  if (raw == null) {
    if (strict) invalid('seekbar');
    f.warn(
      SkinWarning(
        path: 'seekbar',
        problem: value == null
            ? SkinWarningProblem.missing
            : SkinWarningProblem.wrongType,
        expectedType: value == null ? null : SkinExpectedType.object,
        fallback: SkinWarningFallback.value,
        replacement: 'flat',
      ),
    );
    return const SeekbarSpec(track: defaultSeekbarTrack);
  }
  f.noUnknownKeys(raw, _topKeys, 'seekbar');
  if (strict && !raw.containsKey('track')) invalid('seekbar.track');
  final track = readSeekbarTrack(raw['track'], f);
  final colors = _colors(raw, f);
  final baseline = f.number(
    raw,
    'baseline',
    'seekbar',
    lo: seekbarBaselineRange.min,
    hi: seekbarBaselineRange.max,
    fallback: seekbarDefaultBaseline,
  );
  final glow = f.number(
    raw,
    'glow',
    'seekbar',
    lo: seekbarGlowRange.min,
    hi: seekbarGlowRange.max,
    fallback: seekbarGlowRange.min,
  );
  return SeekbarSpec(
    track: track,
    primary: colors.primary,
    secondary: colors.secondary,
    baseline: baseline,
    glow: glow,
    thumb: _part(raw, 'thumb', f, readSeekbarThumb),
    emitter: _part(raw, 'emitter', f, readSeekbarEmitter),
  );
}

/// An optional part: strict passes its problem on, lenient drops the part
/// and reports a single warning instead of partial warnings for its fields.
T? _part<T>(
  JsonObject raw,
  String key,
  SeekbarFields f,
  T Function(Object?, SeekbarFields) read,
) {
  if (!raw.containsKey(key)) return null;
  if (f.strict || f.onWarning == null) {
    try {
      return read(raw[key], f);
    } on PackageProblemError {
      if (f.strict) rethrow;
      return null;
    }
  }
  final buffered = <SkinWarning>[];
  final child = SeekbarFields(strict: false, onWarning: buffered.add);
  try {
    final result = read(raw[key], child);
    for (final warning in buffered) {
      f.warn(warning);
    }
    return result;
  } on PackageProblemError catch (e) {
    final path = e.problem.detail.isNotEmpty
        ? e.problem.detail
        : 'seekbar.$key';
    f.warn(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.droppedPart,
        part: key,
        fallback: SkinWarningFallback.dropped,
      ),
    );
    return null;
  }
}

({SkinColor? primary, SkinColor? secondary}) _colors(
  JsonObject block,
  SeekbarFields f,
) {
  const none = (primary: null, secondary: null);
  if (!block.containsKey('colors')) return none;
  final raw = asObject(block['colors']);
  if (raw == null) {
    return f.refuse(
      'seekbar.colors',
      none,
      warning: () => const SkinWarning(
        path: 'seekbar.colors',
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.object,
        fallback: SkinWarningFallback.defaultValue,
      ),
    );
  }
  f.noUnknownKeys(raw, const {'primary', 'secondary'}, 'seekbar.colors');
  return (
    primary: f.optionalColour(raw, 'primary', 'seekbar.colors'),
    secondary: f.optionalColour(raw, 'secondary', 'seekbar.colors'),
  );
}
