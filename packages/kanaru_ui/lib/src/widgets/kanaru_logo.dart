import 'package:material_ui/material_ui.dart';

/// The Hilody app icon (dark squircle, two white stems, coral play triangle)
/// in fixed colours, so it is never theme-tinted (a tinted one-colour glyph
/// looked poor). Mirrors the scalable app icon
/// `packaging/linux/icons/hicolor/scalable/apps/io.github.hilody.hilody.svg`
/// (viewBox 128); change both together (`packaging/branding/README.md`).
class KanaruLogo extends StatelessWidget {
  const KanaruLogo({super.key, required this.size, this.semanticLabel});

  /// Side of the square. Pass a token (`KIconSize`, `KSpace`).
  final double size;

  /// Announced to screen readers; the logo is decorative (excluded) when null.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final logo = SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: KanaruLogoPainter()),
    );
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: logo)
        : Semantics(label: label, image: true, child: logo);
  }
}

/// Fixed logo colours (`packaging/branding/README.md`).
@visibleForTesting
abstract final class KanaruLogoColors {
  static const background = Color(0xFF1B1F2A);
  static const stem = Color(0xFFFFFFFF);
  static const play = Color(0xFFFFB4A2);
}

/// Side of the icon's source viewBox.
const _viewBox = 128.0;

/// Squircle background for a [size] square.
@visibleForTesting
Path kanaruLogoBackground(double size) => _scaled(
  Path()..addRRect(
    RRect.fromLTRBR(0, 0, _viewBox, _viewBox, const Radius.circular(30)),
  ),
  size,
);

/// The two white stems for a [size] square.
@visibleForTesting
Path kanaruLogoStems(double size) {
  const corner = Radius.circular(8);
  return _scaled(
    Path()
      ..addRRect(RRect.fromLTRBR(26, 28, 42, 100, corner))
      ..addRRect(RRect.fromLTRBR(86, 28, 102, 100, corner)),
    size,
  );
}

/// Rounded play triangle between the stems for a [size] square.
@visibleForTesting
Path kanaruLogoPlay(double size) {
  const leftCorner = Radius.circular(4.5);
  return _scaled(
    Path()
      ..moveTo(51, 47.5)
      ..arcToPoint(const Offset(57.8, 43.6), radius: leftCorner)
      ..lineTo(78.8, 59.8)
      ..arcToPoint(const Offset(78.8, 68.2), radius: const Radius.circular(5.2))
      ..lineTo(57.8, 84.4)
      ..arcToPoint(const Offset(51, 80.5), radius: leftCorner)
      ..close(),
    size,
  );
}

Path _scaled(Path path, double size) {
  final scale = size / _viewBox;
  return path.transform(
    (Matrix4.identity()..scaleByDouble(scale, scale, 1, 1)).storage,
  );
}

/// Paints the icon scaled to the shortest side. Paths and paints are built
/// once in viewBox space and reused; each paint only scales the canvas.
@visibleForTesting
class KanaruLogoPainter extends CustomPainter {
  const KanaruLogoPainter();

  static final _background = kanaruLogoBackground(_viewBox);
  static final _stems = kanaruLogoStems(_viewBox);
  static final _play = kanaruLogoPlay(_viewBox);
  static final _backgroundPaint = Paint()..color = KanaruLogoColors.background;
  static final _stemPaint = Paint()..color = KanaruLogoColors.stem;
  static final _playPaint = Paint()..color = KanaruLogoColors.play;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / _viewBox;
    canvas
      ..save()
      ..scale(scale)
      ..drawPath(_background, _backgroundPaint)
      ..drawPath(_stems, _stemPaint)
      ..drawPath(_play, _playPaint)
      ..restore();
  }

  @override
  bool shouldRepaint(KanaruLogoPainter oldDelegate) => false;
}
