import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import 'code_skin.dart';

/// Finds the ground of a skin (tests read its painter).
const Key codeGroundKey = ValueKey('code-ground');

/// [child] on the ground of a code skin, painted once in a layer of its own,
/// with the theme's colours turned into the skin's so that what the app writes
/// over it reads. [child] as it is without colours of the skin's.
class CodeGround extends StatelessWidget {
  const CodeGround({
    super.key,
    required this.drawing,
    this.corners = BorderRadius.zero,
    required this.child,
  });

  final CodeDrawing drawing;

  /// Cut off the ground, not off [child].
  final BorderRadius corners;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = drawing.palette(theme.colorScheme);
    if (skin == null) return child;
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          surface: skin.grounds.first,
          onSurface: skin.text,
          onSurfaceVariant: skin.comment,
        ),
        textTheme: theme.textTheme.apply(
          bodyColor: skin.text,
          displayColor: skin.text,
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: corners,
              child: RepaintBoundary(
                child: CustomPaint(
                  key: codeGroundKey,
                  painter: CodeGroundPainter(
                    grounds: skin.grounds,
                    texture: drawing.code.texture,
                    pattern: skin.pattern,
                  ),
                ),
              ),
            ),
          ),
          KPageGround.covered(child: child),
        ],
      ),
    );
  }
}

/// The ground and what of its texture stands still; `ruled` and `guides` move
/// with the rows and are drawn there.
class CodeGroundPainter extends CustomPainter {
  const CodeGroundPainter({
    required this.grounds,
    required this.texture,
    required this.pattern,
  });

  /// Top to bottom.
  final List<Color> grounds;
  final CodeTexture? texture;
  final Color? pattern;

  /// Paints so far (tests read it).
  @visibleForTesting
  static int paints = 0;

  static const double _scanStep = 3;
  static const double _dotStep = 28;
  static const double _dotRadius = 3;

  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    if (size.isEmpty) return;
    final area = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(area)
      ..drawRect(
        area,
        grounds.length == 1
            ? (Paint()..color = grounds.single)
            : (Paint()
                ..shader = ui.Gradient.linear(
                  area.topCenter,
                  area.bottomCenter,
                  grounds,
                  [
                    for (var i = 0; i < grounds.length; i++)
                      i / (grounds.length - 1),
                  ],
                )),
      );
    if (pattern case final colour?) {
      final paint = Paint()..color = colour;
      switch (texture) {
        case CodeTexture.halo:
          // An oval of 90 % by 46 % of the area, low on the right.
          canvas
            ..translate(size.width * .88, size.height * .62)
            ..scale(size.width * .9, size.height * .46)
            ..drawCircle(
              Offset.zero,
              1,
              Paint()
                ..shader = ui.Gradient.radial(Offset.zero, 1, [
                  colour.withValues(
                    alpha: codeTextureDensity(CodeTexture.halo),
                  ),
                  colour.withValues(alpha: 0),
                ]),
            );
        case CodeTexture.scanlines:
          for (var y = 0.0; y < size.height; y += _scanStep) {
            canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), paint);
          }
        case CodeTexture.dots:
          // In the middle of each tile, so none is cut at an edge.
          for (var y = _dotStep / 2; y < size.height; y += _dotStep) {
            for (var x = _dotStep / 2; x < size.width; x += _dotStep) {
              canvas.drawCircle(Offset(x, y), _dotRadius, paint);
            }
          }
        case CodeTexture.ruled || CodeTexture.guides || null:
          break;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CodeGroundPainter old) =>
      !listEquals(old.grounds, grounds) ||
      old.texture != texture ||
      old.pattern != pattern;
}

/// The indent guide beside the words of a statement broken over rows. It
/// takes no room of its own.
class CodeGuidePainter extends CustomPainter {
  const CodeGuidePainter({required this.x, required this.colour});

  final double x;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(x, 0, 1, size.height),
    Paint()..color = colour,
  );

  @override
  bool shouldRepaint(CodeGuidePainter old) =>
      old.x != x || old.colour != colour;
}

/// The lines of ruled paper through a row, every [step] from its top, and the
/// margin rule at [margin].
class CodeRuledPainter extends CustomPainter {
  const CodeRuledPainter({
    required this.step,
    required this.lines,
    required this.margin,
    required this.marginColour,
  });

  final double step;
  final Color lines;

  /// Null without line numbers to set apart.
  final double? margin;
  final Color marginColour;

  @override
  void paint(Canvas canvas, Size size) {
    // shortcut: each row rules itself; one that is not whole steps tall, as
    // with readings above its words, breaks the rhythm at its edge; rule from
    // the list's top if it shows.
    for (var y = step; y <= size.height + .5; y += step) {
      canvas.drawRect(
        Rect.fromLTWH(0, y - 1, size.width, 1),
        Paint()..color = lines,
      );
    }
    if (margin case final x?) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, 1, size.height),
        Paint()..color = marginColour,
      );
    }
  }

  @override
  bool shouldRepaint(CodeRuledPainter old) =>
      old.step != step ||
      old.lines != lines ||
      old.margin != margin ||
      old.marginColour != marginColour;
}
