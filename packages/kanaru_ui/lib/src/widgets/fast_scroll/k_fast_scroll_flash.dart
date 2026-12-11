import 'package:material_ui/material_ui.dart';

import '../../theme/k_row_colors.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import 'k_fast_scroll_target.dart';

/// Tints the row a jump landed on once, then calls [onDone]. Meant to sit
/// *under* the list (rows are translucent), so the row's cover and text keep
/// their colours while its background takes the selected-row tint and fades.
/// The tint follows the row while the list moves ([repaint]). Mobile: flat,
/// full width.
/// Desktop: rounded, inset from both edges. Reduced motion: shown still for
/// the same time, then off.
class KFastScrollFlash extends StatefulWidget {
  const KFastScrollFlash({
    super.key,
    required this.rect,
    required this.repaint,
    required this.rounded,
    required this.onDone,
  });

  /// Rect of the row (grid: the cell) in this widget's own coordinates; null hides it.
  final KFastScrollRect? Function() rect;
  final Listenable repaint;
  final bool rounded;
  final VoidCallback onDone;

  @override
  State<KFastScrollFlash> createState() => _KFastScrollFlashState();
}

class _KFastScrollFlashState extends State<KFastScrollFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: KMotion.jumpFlash,
  );

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });
    _anim.forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: CustomPaint(
        painter: _FlashPainter(
          anim: _anim,
          repaint: widget.repaint,
          rect: widget.rect,
          rounded: widget.rounded,
          still: instant,
          color: KRowColors.selected(
            Theme.of(context).colorScheme,
            Theme.of(context).brightness,
          ),
        ),
      ),
    );
  }
}

class _FlashPainter extends CustomPainter {
  _FlashPainter({
    required this.anim,
    required Listenable repaint,
    required this.rect,
    required this.rounded,
    required this.still,
    required this.color,
  }) : super(repaint: Listenable.merge([anim, repaint]));

  final Animation<double> anim;
  final KFastScrollRect? Function() rect;
  final bool rounded;
  final bool still;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect();
    if (r == null) return;
    final fade = still ? 1.0 : 1 - KMotion.jumpFlashCurve.transform(anim.value);
    final paint = Paint()..color = color.withValues(alpha: fade);
    final inset = rounded ? KSpace.x2 : 0.0;
    // A grid cell is painted as is; a list row spans the view.
    final box = r.left != null && r.width != null
        ? Rect.fromLTWH(r.left!, r.top, r.width!, r.height)
        : Rect.fromLTWH(inset, r.top, size.width - 2 * inset, r.height);
    if (rounded) {
      canvas.drawRRect(KRadius.xs.toRRect(box), paint);
    } else {
      canvas.drawRect(box, paint);
    }
  }

  @override
  bool shouldRepaint(_FlashPainter old) =>
      old.color != color ||
      old.rounded != rounded ||
      old.still != still ||
      old.rect != rect;
}
