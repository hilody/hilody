import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// [link] as a QR code: dark on white in every theme, or a camera cannot read
/// it. Without a link the white box shows [over]; with one, [over] covers it.
/// The link is in no label.
class SignInQrBox extends StatelessWidget {
  const SignInQrBox({
    super.key,
    required this.link,
    required this.label,
    this.over,
  });

  final String? link;
  final String label;
  final Widget? over;

  @override
  Widget build(BuildContext context) {
    final size = FormFactor.of(context) == FormFactor.desktop ? 224.0 : 200.0;
    return Semantics(
      image: true,
      label: label,
      child: Container(
        width: size,
        height: size,
        // The quiet zone the scanner needs.
        padding: const EdgeInsets.all(KSpace.x4),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: KRadius.md,
        ),
        child: switch (link) {
          final link? when over == null => CustomPaint(
            painter: QrPainter(link),
          ),
          // A dead code stays only as a faint shape.
          final link? => Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 0.12,
                child: CustomPaint(painter: QrPainter(link)),
              ),
              _over(),
            ],
          ),
          null => _over(),
        },
      ),
    );
  }

  // On white in a dark theme too.
  Widget _over() => Center(
    child: IconTheme.merge(
      data: const IconThemeData(color: Colors.black54, size: KIconSize.lg),
      child: over ?? const SizedBox(),
    ),
  );
}

class QrPainter extends CustomPainter {
  QrPainter(this.link);

  final String link;

  @override
  void paint(Canvas canvas, Size size) {
    final image = QrImage(QrCode(payload: QrPayload.fromString(link)));
    final count = image.moduleCount;
    final module = size.shortestSide / count;
    // Without smoothing no pale seams show between the modules.
    final dark = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!image.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(column * module, row * module, module, module),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => old.link != link;
}
