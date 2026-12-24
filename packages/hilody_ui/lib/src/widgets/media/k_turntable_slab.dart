import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'turntable_geometry.dart';

const Color _light = Color(0xFF1A1B1E);
const Color _middle = Color(0xFF0F1012);
const Color _dark = Color(0xFF0A0B0C);
const Color _highlight = Color(0x1AFFFFFF);
const Color _shadow = Color(0x59000000);

/// The slab the tonearm stands on, painted once; in the coordinates of the
/// stage, under the record.
class KTurntableSlab extends StatelessWidget {
  const KTurntableSlab({super.key, required this.geometry});

  final TurntableGeometry geometry;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SlabPainter(geometry.slab),
      ),
    ),
  );
}

class _SlabPainter extends CustomPainter {
  const _SlabPainter(this.slab);

  final Rect slab;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      slab,
      Radius.circular(slab.width / 2),
    );
    canvas
      ..drawRRect(
        shape.shift(const Offset(2, 6)),
        Paint()
          ..color = _shadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, KSpace.x2),
      )
      ..drawRRect(
        shape,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_light, _middle, _dark],
          ).createShader(slab),
      )
      // The light on its upper left rim.
      ..save()
      ..clipRRect(shape)
      ..drawRRect(
        shape.shift(const Offset(1, 1)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _highlight,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SlabPainter old) => old.slab != slab;
}
