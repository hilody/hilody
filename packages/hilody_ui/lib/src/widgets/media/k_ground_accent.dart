import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

import 'colour_contrast.dart';
import 'page_ground.dart';

/// Smallest WCAG contrast the accent keeps on the ground.
const _minContrast = 4.5;

/// Fixed HCT tone steps tried when `primary` falls under 4.5 : 1 on the ground.
/// In light mode `primary` is T40 while `onSurfaceVariant` is T30, so T30
/// usually passes in one step on typical cover tints, with T20 as fallback if
/// mid-tween colours or rounding still drop below 4.5 : 1.
const _lightTones = [30.0, 20.0];
const _darkTones = [90.0];

/// Gives [builder] the colour for accented text on the page ground above: the
/// theme's `primary`, stepped to a darker (light theme) or lighter (dark theme)
/// HCT tone of `primary` when needed to keep 4.5 : 1 on the base and every
/// painted stop, or `onSurface` if no step reaches 4.5 : 1.
///
/// With [unsung] the colour also has to keep that ratio drawn at this opacity,
/// for text that is dimmed until it is sung.
///
/// The ground tweens its colours for 300 ms; this widget listens to them but
/// rebuilds only when the chosen colour changes. With no ground above (or one
/// that draws nothing yet) the surface is the only colour checked.
class KGroundAccent extends StatefulWidget {
  const KGroundAccent({
    super.key,
    this.seed,
    this.least = 3,
    this.veils = const [],
    this.unsung,
    required this.builder,
  });

  final double? unsung;

  /// See-through colours that may lie between the ground and the text; the
  /// accent has to read over each. Fixed for the life of the widget.
  final List<Color> veils;

  /// A colour to keep as near as it can read, instead of the theme's accent:
  /// it is moved towards `onSurface` until it reaches [least] to 1.
  final Color? seed;

  /// The contrast a [seed] is held to: 3 for marks, 4.5 for text.
  final double least;

  final Widget Function(BuildContext context, Color accent) builder;

  @override
  State<KGroundAccent> createState() => _KGroundAccentState();
}

class _KGroundAccentState extends State<KGroundAccent> {
  KPageGroundPaint? _paint;
  Color? _cachedPrimary;
  Brightness? _cachedBrightness;
  List<Color> _candidates = const [];
  Color _accent = const Color(0x00000000);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final paint = KPageGround.maybeOf(context);
    if (paint != _paint) {
      _paint?.removeListener(_onPaint);
      _paint = paint;
      paint?.addListener(_onPaint);
    }
    _accent = _resolveAccent();
  }

  @override
  void didUpdateWidget(KGroundAccent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed ||
        oldWidget.least != widget.least ||
        oldWidget.unsung != widget.unsung) {
      _accent = _resolveAccent();
    }
  }

  @override
  void dispose() {
    _paint?.removeListener(_onPaint);
    super.dispose();
  }

  void _onPaint() {
    final accent = _resolveAccent();
    if (accent != _accent) setState(() => _accent = accent);
  }

  List<Color> _accentCandidates(ColorScheme scheme) {
    if (widget.seed case final seed?) {
      return [
        for (var step = 0; step < 20; step++)
          Color.lerp(seed, scheme.onSurface, step / 20)!,
      ];
    }
    if (scheme.primary == _cachedPrimary &&
        scheme.brightness == _cachedBrightness) {
      return _candidates;
    }
    _cachedPrimary = scheme.primary;
    _cachedBrightness = scheme.brightness;
    final hct = Hct.fromInt(scheme.primary.toARGB32());
    final light = scheme.brightness == Brightness.light;
    final tones = light ? _lightTones : _darkTones;
    _candidates = [
      scheme.primary,
      for (final tone in tones)
        if (light ? tone < hct.tone : tone > hct.tone)
          Color(Hct.from(hct.hue, hct.chroma, tone).toInt()),
    ];
    return _candidates;
  }

  bool _readsEverywhere(Color color, Color surface) {
    final min = widget.seed == null ? _minContrast : widget.least;
    bool readsOn(Color ground) =>
        contrastRatio(color, ground) >= min &&
        (widget.unsung == null ||
            contrastRatio(
                  Color.alphaBlend(
                    color.withValues(alpha: widget.unsung),
                    ground,
                  ),
                  ground,
                ) >=
                min);
    bool reads(Color ground) => widget.veils.isEmpty
        ? readsOn(ground)
        : widget.veils.every((veil) => readsOn(Color.alphaBlend(veil, ground)));
    final paint = _paint;
    if (paint == null) return reads(surface);
    final base = paint.base.withValues(alpha: 1);
    if (!reads(base)) return false;
    if (!paint.drawn) return true;
    for (final stop in paint.stops) {
      final painted = Color.alphaBlend(
        stop.withValues(alpha: stop.a * paint.strength),
        base,
      );
      if (!reads(painted)) return false;
    }
    return true;
  }

  /// First candidate (primary, then stepped HCT tones) that reaches 4.5 : 1 on
  /// the base and every painted stop; `onSurface` if none does.
  Color _resolveAccent() {
    final scheme = Theme.of(context).colorScheme;
    for (final candidate in _accentCandidates(scheme)) {
      if (_readsEverywhere(candidate, scheme.surface)) return candidate;
    }
    return scheme.onSurface;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _accent);
}
