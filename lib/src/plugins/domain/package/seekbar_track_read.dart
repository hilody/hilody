import 'skin_warning.dart';
import 'json_read.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';

const _waveKeys = {'kind', 'density', 'color', 'rest'};
const _squigKeys = {'kind', 'amplitude', 'wavelength', 'motion', 'thumb'};
const _strandsKeys = {
  'kind',
  'count',
  'amplitude',
  'motion',
  'thumb',
  'pinch',
  'color',
};
const _flatKeys = {'kind', 'thickness', 'thumb', 'color', 'stroke'};

const _sceneKeys = {'kind', 'rest', 'played', 'tileWidth', 'restTint'};

const _path = 'seekbar.track';

/// What a track falls back to when lenient loading cannot read it.
const defaultSeekbarTrack = FlatTrack();

/// Reads `seekbar.track`. Strict: `kind` is required and a key of another
/// kind is refused (`seekbar.track.amplitude` on `bars`). Lenient: a track
/// that cannot be read is [defaultSeekbarTrack].
SeekbarTrack readSeekbarTrack(Object? value, SeekbarFields f) {
  final raw = asObject(value);
  if (raw == null) {
    return f.refuse(
      _path,
      defaultSeekbarTrack,
      warning: () => SkinWarning(
        path: _path,
        problem: value == null
            ? SkinWarningProblem.missing
            : SkinWarningProblem.wrongType,
        expectedType: value == null ? null : SkinExpectedType.object,
        fallback: SkinWarningFallback.value,
        replacement: 'flat',
      ),
    );
  }
  final kind = raw['kind'];
  final wave = WaveKind.values.where((k) => k.name == kind).firstOrNull;
  if (wave != null) {
    f.noUnknownKeys(raw, _waveKeys, _path);
    return WaveTrack(
      kind: wave,
      density: f.pick(
        raw,
        'density',
        _path,
        WaveDensity.values,
        WaveDensity.mid,
      ),
      color: f.pick(raw, 'color', _path, WaveColor.values, WaveColor.solid),
      rest: f.pick(
        raw,
        'rest',
        _path,
        WaveRest.values,
        WaveRest.dim,
        wireName: (v) => v.skinWire,
      ),
    );
  }
  switch (kind) {
    case 'squig':
      f.noUnknownKeys(raw, _squigKeys, _path);
      return SquigTrack(
        amplitude: f.pick(
          raw,
          'amplitude',
          _path,
          SquiggleAmplitude.values,
          SquiggleAmplitude.mid,
        ),
        wavelength: f.pick(
          raw,
          'wavelength',
          _path,
          SquiggleWavelength.values,
          SquiggleWavelength.mid,
        ),
        motion: f.pick(
          raw,
          'motion',
          _path,
          SquiggleMotion.values,
          SquiggleMotion.drift,
        ),
        thumb: f.pick(raw, 'thumb', _path, SeekThumb.values, SeekThumb.bar),
      );
    case 'strands':
      f.noUnknownKeys(raw, _strandsKeys, _path);
      return StrandsTrack(
        count: f.integer(raw, 'count', _path, lo: 2, hi: 4, fallback: 4),
        amplitude: f.pick(
          raw,
          'amplitude',
          _path,
          SquiggleAmplitude.values,
          SquiggleAmplitude.mid,
        ),
        motion: f.pick(
          raw,
          'motion',
          _path,
          SquiggleMotion.values,
          SquiggleMotion.music,
        ),
        thumb: f.pick(raw, 'thumb', _path, SeekThumb.values, SeekThumb.bar),
        pinch: f.flag(raw, 'pinch', _path),
        color: f.pick(
          raw,
          'color',
          _path,
          StrandsColor.values,
          StrandsColor.solid,
        ),
      );
    case 'scene':
      f.noUnknownKeys(raw, _sceneKeys, _path);
      return _scene(raw, f);
    case 'flat':
      f.noUnknownKeys(raw, _flatKeys, _path);
      return FlatTrack(
        thickness: f.pick(
          raw,
          'thickness',
          _path,
          FlatThickness.values,
          FlatThickness.mid,
        ),
        thumb: f.pick(raw, 'thumb', _path, SeekThumb.values, SeekThumb.bar),
        color: f.pick(raw, 'color', _path, FlatColor.values, FlatColor.solid),
        stroke: f.pick(
          raw,
          'stroke',
          _path,
          FlatStroke.values,
          FlatStroke.solid,
        ),
      );
  }
  return f.refuse(
    '$_path.kind',
    defaultSeekbarTrack,
    warning: () => kind is String
        ? const SkinWarning(
            path: '$_path.kind',
            problem: SkinWarningProblem.unknownValue,
            fallback: SkinWarningFallback.value,
            replacement: 'flat',
          )
        : const SkinWarning(
            path: '$_path.kind',
            problem: SkinWarningProblem.wrongType,
            expectedType: SkinExpectedType.string,
            fallback: SkinWarningFallback.value,
            replacement: 'flat',
          ),
  );
}

/// A scene cannot be drawn without all of `rest`, `played` and `tileWidth`, so
/// the first of them that is missing or wrong drops the whole track.
SeekbarTrack _scene(JsonObject raw, SeekbarFields f) {
  SeekbarTrack flat(
    String key,
    SkinWarningProblem problem, [
    SkinExpectedType? expected,
  ]) => f.refuse(
    '$_path.$key',
    defaultSeekbarTrack,
    warning: () => SkinWarning(
      path: '$_path.$key',
      problem: problem,
      expectedType: expected,
      fallback: SkinWarningFallback.value,
      replacement: 'flat',
    ),
  );

  for (final key in const ['rest', 'played']) {
    final v = raw[key];
    if (v is String && seekbarImageAsset.hasMatch(v)) continue;
    if (!raw.containsKey(key)) return flat(key, SkinWarningProblem.missing);
    return v is String
        ? flat(key, SkinWarningProblem.invalidPath)
        : flat(key, SkinWarningProblem.wrongType, SkinExpectedType.string);
  }
  final width = raw['tileWidth'];
  if (!raw.containsKey('tileWidth')) {
    return flat('tileWidth', SkinWarningProblem.missing);
  }
  if (width is! num || !width.isFinite) {
    return flat(
      'tileWidth',
      SkinWarningProblem.wrongType,
      SkinExpectedType.number,
    );
  }
  return SceneTrack(
    rest: raw['rest']! as String,
    played: raw['played']! as String,
    tileWidth: f.numberIn(
      width,
      '$_path.tileWidth',
      seekbarSceneTileWidthRange.min,
      seekbarSceneTileWidthRange.max,
      width.toDouble(),
    ),
    restTint: f.optionalColour(raw, 'restTint', _path),
  );
}
