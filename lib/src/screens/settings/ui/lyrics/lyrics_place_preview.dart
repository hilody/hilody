import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/domain/lyrics_display_prefs.dart';

/// A drawing of the phone's Now Playing with the lyrics (in `primary`) where
/// [place] puts them.
class LyricsPlacePreview extends StatelessWidget {
  const LyricsPlacePreview({
    super.key,
    required this.place,
    this.bleed = false,
    this.arc = false,
    this.disc = false,
    this.turntable = false,
  });

  /// The large record from the top with its arm.
  final bool turntable;

  /// The record behind the album cover in the square's place.
  final bool disc;

  /// The full-width cover with a round lower edge (with [bleed]).
  final bool arc;

  /// The cover across the whole width, from the top.
  final bool bleed;

  final LyricsNowPlayingPlace place;

  static const double height = 188;

  static const double _cover = 84;

  Widget _roundEdge(Widget cover) =>
      arc ? ClipPath(clipper: const _ArcEdge(), child: cover) : cover;

  /// The record behind, the album cover in front of its right half.
  Widget _disc(ColorScheme scheme) => SizedBox.square(
    dimension: _cover,
    child: Stack(
      children: [
        Positioned(
          left: 0,
          top: _cover * 0.09,
          child: _record(scheme, _cover * 0.82),
        ),
        Positioned(
          left: _cover * 0.345,
          top: _cover * 0.18,
          width: _cover * 0.64,
          height: _cover * 0.64,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: KRadius.xs,
            ),
          ),
        ),
      ],
    ),
  );

  /// The record running off the left edge, the arm from the top right.
  Widget _turntable(ColorScheme scheme) {
    const height = _cover + KSpace.x2;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRect(
        child: ColoredBox(
          color: scheme.primary.withValues(alpha: 0.25),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -height * 0.45,
                top: 0,
                child: _record(scheme, height * 1.4),
              ),
              const Positioned.fill(child: CustomPaint(painter: _Arm())),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fade = NowPlayingBleed.fadeStops(NowPlayingBleed.fade);
    final ink = scheme.onSurface.withValues(alpha: 0.22);
    Widget bar(double height, [Color? color]) => Container(
      height: height,
      decoration: BoxDecoration(color: color ?? ink, borderRadius: KRadius.xs),
    );
    Widget part(double width, double height, [Color? color]) =>
        FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: width,
          child: bar(height, color),
        );
    Widget dot() => Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
    );
    const gap = SizedBox(height: 5);
    return SizedBox(
      height: height,
      width: double.infinity,
      // The card of the deck runs to the lower edge.
      child: ClipRect(
        child: Column(
          children: [
            if (turntable)
              _turntable(scheme)
            else if (disc)
              _disc(scheme)
            else
              _roundEdge(
                Container(
                  width: bleed ? double.infinity : _cover,
                  height: bleed ? _cover + KSpace.x2 : _cover,
                  decoration: BoxDecoration(
                    color: bleed && !arc
                        ? null
                        : scheme.primary.withValues(alpha: 0.55),
                    borderRadius: bleed ? null : KRadius.sm,
                    // Its lower part fades into the page, as the picture does.
                    gradient: !bleed || arc
                        ? null
                        : LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              scheme.primary.withValues(alpha: 0.55),
                              for (final s in fade)
                                scheme.primary.withValues(
                                  alpha: 0.55 * (1 - s.coverage),
                                ),
                            ],
                            stops: [0, for (final s in fade) s.stop],
                          ),
                  ),
                  // The lyrics side of the cover: the sung line among its lines.
                  child: place != LyricsNowPlayingPlace.cover
                      ? null
                      : Padding(
                          padding: const EdgeInsets.all(KSpace.x3),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 6,
                            children: [
                              bar(5),
                              bar(7, scheme.primary),
                              bar(5),
                              bar(5),
                            ],
                          ),
                        ),
                ),
              ),
            gap,
            if (place == LyricsNowPlayingPlace.under) ...[
              part(1, 5, scheme.primary),
              gap,
              Align(
                child: FractionallySizedBox(
                  widthFactor: 0.72,
                  child: bar(5, scheme.primary),
                ),
              ),
              gap,
            ],
            part(0.7, 7, scheme.onSurface.withValues(alpha: 0.55)),
            gap,
            part(0.6, 5),
            if (place == LyricsNowPlayingPlace.title) ...[
              gap,
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: 0.8,
                  child: Container(
                    height: 14,
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                        start: BorderSide(color: scheme.primary, width: 2),
                      ),
                    ),
                    child: bar(5, scheme.onSurface.withValues(alpha: 0.55)),
                  ),
                ),
              ),
            ],
            gap,
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                dot(),
                const SizedBox(width: KSpace.x2),
                dot(),
              ],
            ),
            gap,
            part(1, 12),
            if (place == LyricsNowPlayingPlace.card) ...[
              gap,
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: KRadius.sm,
                  ),
                  child: Column(
                    children: [
                      part(0.8, 4),
                      const SizedBox(height: KSpace.x1),
                      part(0.95, 4, scheme.primary),
                      const SizedBox(height: KSpace.x1),
                      part(0.8, 4),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A small record: black with its label.
Widget _record(ColorScheme scheme, double side) => Container(
  width: side,
  height: side,
  alignment: Alignment.center,
  decoration: const BoxDecoration(
    color: Color(0xFF09090A),
    shape: BoxShape.circle,
  ),
  child: FractionallySizedBox(
    widthFactor: 0.42,
    heightFactor: 0.42,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.55),
        shape: BoxShape.circle,
      ),
    ),
  ),
);

/// The round lower edge, squeezed to the box of the drawing.
class _ArcEdge extends CustomClipper<Path> {
  const _ArcEdge();

  @override
  Path getClip(Size size) {
    final geometry = ArcGeometry(width: size.width);
    return geometry.coverClip().transform(
      Matrix4.diagonal3Values(1, size.height / geometry.coverHeight, 1).storage,
    );
  }

  @override
  bool shouldReclip(_ArcEdge old) => false;
}

/// The arm of the small turntable: a line from the top right to the record.
class _Arm extends CustomPainter {
  const _Arm();

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width - 14, 10);
    final head = Offset(size.width * 0.62, size.height * 0.72);
    canvas
      ..drawCircle(pivot, 6, Paint()..color = const Color(0xFF303135))
      ..drawLine(
        pivot,
        head,
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFBDC0C3),
      )
      ..drawCircle(head, 4, Paint()..color = const Color(0xFF1F2023));
  }

  @override
  bool shouldRepaint(_Arm old) => false;
}
