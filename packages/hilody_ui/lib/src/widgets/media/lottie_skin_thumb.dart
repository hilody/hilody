import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart';

/// How long [KLottieThumb.decode] waits for the parser. It only unsticks a
/// caller: the parser itself cannot be stopped, so the bytes must have passed
/// the plugin rules (size, depth, node count, shape whitelist, layer graph)
/// before they get here.
const Duration lottieDecodeTimeBox = Duration(seconds: 2);

/// Drawables kept per composition: one per resolved colour set. A cover theme
/// that changes colours at each song would otherwise grow the list.
const int _maxDrawables = 4;

/// What clones of one thumb share: the parsed composition and the drawables
/// built for it, one per set of resolved colours.
class _LottieShared {
  _LottieShared(this.composition);

  final LottieComposition composition;
  final Map<String, LottieDrawable> _drawables = {};
  int builds = 0;

  LottieDrawable drawableFor(Map<String, Color> colours) {
    final key = [
      for (final e in colours.entries) '${e.key}=${e.value.toARGB32()}',
    ].join('|');
    final kept = _drawables.remove(key);
    if (kept != null) {
      // Most recently used goes last.
      return _drawables[key] = kept;
    }
    if (_drawables.length >= _maxDrawables) {
      _drawables.remove(_drawables.keys.first);
    }
    builds++;
    return _drawables[key] = LottieDrawable(
      composition,
      delegates: LottieDelegates(
        values: [
          for (final e in colours.entries) ...[
            ValueDelegate.color(['**', e.key, '**'], value: e.value),
            ValueDelegate.strokeColor(['**', e.key, '**'], value: e.value),
          ],
        ],
      ),
    );
  }
}

/// A seek bar thumb drawn from a Lottie animation, the vector twin of
/// [KSpriteThumb]. Groups named in [recolor] take the colours the host
/// resolves for them (a theme role or a fixed colour, see
/// [resolveSkinColours]); the rest of the file keeps its own colours.
///
/// Every `lottie` import of the app is in this package: the app hands bytes to
/// [decode] and the parsed composition stays inside. Bytes must already have
/// passed the plugin's Lottie rules; this class never loads a network or asset
/// source.
class KLottieThumb implements KSkinThumb {
  KLottieThumb._(
    this._shared, {
    required this.size,
    required this.anchor,
    required this.recolor,
    required this.pausedFrame,
    this.bob,
    this.sway,
    this.bounce,
    this.pulse = 0,
    this.grow = (1, 1),
  });

  final _LottieShared _shared;

  // The drawable of the last paint and the colours it was made for, so a
  // frame with the same colours allocates no key.
  Map<String, Color>? _lastInput;
  LottieDrawable? _lastDrawable;

  @override
  final Size size;
  @override
  final Offset anchor;
  @override
  final Map<String, KSkinColor> recolor;
  @override
  final KSkinMotion? bob;
  @override
  final KSkinMotion? sway;
  @override
  final KSkinMotion? bounce;
  @override
  final double pulse;
  @override
  final (double, double) grow;

  /// Frame shown while paused; null keeps the frame the animation stopped on.
  final int? pausedFrame;

  /// Parses [bytes] (Lottie JSON). Throws [TimeoutException] when the parser
  /// takes longer than [timeout]; returns null when the parser fails. Size,
  /// anchor, recolor and paused frame are set with [configured].
  static Future<KLottieThumb?> decode(
    Uint8List bytes, {
    Duration timeout = lottieDecodeTimeBox,
    @visibleForTesting Future<LottieComposition> Function(Uint8List)? parse,
  }) async {
    try {
      final composition = await (parse ?? LottieComposition.fromBytes)(bytes)
          .timeout(timeout);
      return KLottieThumb._(
        _LottieShared(composition),
        size: const Size(32, 32),
        anchor: const Offset(0.5, 0.5),
        recolor: const {},
        pausedFrame: null,
      );
    } on TimeoutException {
      rethrow;
    } on Object {
      // A parser error: the host draws the skin without a thumb.
      return null;
    }
  }

  /// This animation with the thumb settings of the plugin. Shares the parsed
  /// composition and drawables with the original.
  KLottieThumb configured({
    required Size size,
    Offset anchor = const Offset(0.5, 0.5),
    Map<String, KSkinColor> recolor = const {},
    int? pausedFrame,
    KSkinMotion? bob,
    KSkinMotion? sway,
    KSkinMotion? bounce,
    double pulse = 0,
    (double, double) grow = (1, 1),
  }) => KLottieThumb._(
    _shared,
    size: size,
    anchor: anchor,
    recolor: Map.unmodifiable(recolor),
    pausedFrame: pausedFrame,
    bob: bob,
    sway: sway,
    bounce: bounce,
    pulse: pulse,
    grow: grow,
  );

  /// Number of frames of one loop (`op - ip`). The package ends a
  /// composition 0.01 before `op`, which is added back here.
  int get frameCount =>
      (_shared.composition.durationFrames + 0.01).round().clamp(1, 1 << 20);

  /// Layers of the parsed composition.
  @visibleForTesting
  int get layerCount => _shared.composition.layers.length;

  /// How many drawables were built for this animation (one per colour set).
  @visibleForTesting
  int get drawableBuilds => _shared.builds;

  @override
  KSkinColor? get tint => null;

  @override
  bool get animated => frameCount > 1;

  /// Frame drawn at [time]: reduced motion shows frame 0; while playing the
  /// loop runs at the file's frame rate; paused shows [pausedFrame], or with
  /// `"freeze"` (null) the frame of the time the clock stopped at.
  int frameAt({
    required double time,
    required bool playing,
    required bool motion,
  }) {
    if (!motion) return 0;
    final paused = pausedFrame;
    if (!playing && paused != null) return paused.clamp(0, frameCount - 1);
    final fr = _shared.composition.frameRate;
    return (time * fr).floor() % frameCount;
  }

  @override
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  }) {
    var drawable = _lastDrawable;
    if (drawable == null || !mapEquals(_lastInput, recolorColours)) {
      final colours = <String, Color>{
        for (final name in recolor.keys.toList()..sort())
          if (recolorColours[name] != null) name: recolorColours[name]!,
      };
      drawable = _lastDrawable = _shared.drawableFor(colours);
      _lastInput = Map.of(recolorColours);
    }
    final frame = frameAt(time: time, playing: playing, motion: motion);
    final span = _shared.composition.durationFrames;
    drawable.setProgress(span <= 0 ? 0 : (frame / span).clamp(0.0, 1.0));
    drawable.draw(canvas, dst, fit: BoxFit.contain);
  }
}
