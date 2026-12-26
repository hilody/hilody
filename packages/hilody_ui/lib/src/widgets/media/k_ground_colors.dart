import 'package:material_ui/material_ui.dart';

import 'page_ground.dart';

/// Gives [builder] what [resolve] makes of the colours the page ground above
/// paints: its stops over its base and the points halfway between neighbours,
/// or the surface when nothing is painted. Rebuilds only when the result
/// changes, so a tween of the ground does not build what stays the same.
class KGroundColors<T> extends StatefulWidget {
  const KGroundColors({
    super.key,
    required this.resolve,
    required this.builder,
  });

  final T Function(List<Color> grounds) resolve;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<KGroundColors<T>> createState() => _KGroundColorsState<T>();
}

class _KGroundColorsState<T> extends State<KGroundColors<T>> {
  KPageGroundPaint? _paint;
  late T _value;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final paint = KPageGround.maybeOf(context);
    if (paint == _paint) return;
    _paint?.removeListener(_onPaint);
    _paint = paint;
    paint?.addListener(_onPaint);
  }

  @override
  void dispose() {
    _paint?.removeListener(_onPaint);
    super.dispose();
  }

  void _onPaint() {
    if (widget.resolve(_grounds()) != _value) setState(() {});
  }

  List<Color> _grounds() {
    final paint = _paint;
    if (paint == null) return [Theme.of(context).colorScheme.surface];
    final base = paint.base.withValues(alpha: 1);
    if (!paint.drawn) return [base];
    Color painted(Color stop) =>
        Color.alphaBlend(stop.withValues(alpha: stop.a * paint.strength), base);
    final stops = paint.stops;
    return [
      for (var i = 0; i < stops.length; i++) ...[
        painted(stops[i]),
        if (i > 0) painted(Color.lerp(stops[i - 1], stops[i], 0.5)!),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _value = widget.resolve(_grounds()));
}
