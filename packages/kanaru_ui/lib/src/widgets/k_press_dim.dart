import 'package:material_ui/material_ui.dart';

import 'k_press_surface.dart';

/// A block without a face of its own that is one button: it dims to 60 %
/// while held down, and has no fill and no scale. Enter and Space activate
/// it, and the keyboard ring shows around it. Null [onPressed] leaves it
/// inert. What [child] holds is not read: [semanticLabel] names the button.
class KPressDim extends StatelessWidget {
  const KPressDim({
    super.key,
    required this.onPressed,
    required this.radius,
    required this.semanticLabel,
    this.semanticHint,
    required this.child,
  });

  final VoidCallback? onPressed;
  final BorderRadius radius;
  final String semanticLabel;

  /// What a screen reader says the tap does.
  final String? semanticHint;
  final Widget child;

  static const double _pressedOpacity = 0.6;

  @override
  Widget build(BuildContext context) => KPressSurface(
    onPressed: onPressed,
    radius: radius,
    semanticLabel: semanticLabel,
    semanticHint: semanticHint,
    builder: (context, overlay, pressed) =>
        Opacity(opacity: pressed ? _pressedOpacity : 1, child: child),
  );
}
