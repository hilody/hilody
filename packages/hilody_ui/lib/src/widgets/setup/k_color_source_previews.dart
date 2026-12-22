import 'package:material_ui/material_ui.dart';

import '../../theme/hilody_theme.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../hilody_logo.dart';
import '../k_row_edges.dart';

/// Picture of the "cover" card: the playing cover, or the Hilody logo when
/// there is none, with the colours a theme from [seed] would use.
class KColorCoverPreview extends StatelessWidget {
  const KColorCoverPreview({
    super.key,
    required this.cover,
    required this.seed,
  });

  /// A widget with a size of its own; it is scaled to fill the picture.
  final Widget? cover;
  final Color seed;

  @override
  Widget build(BuildContext context) => _Picture(
    dotsOf: seed,
    child: cover == null
        ? ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            // Above the strip the colour dots take, so they never touch.
            child: const Padding(
              padding: EdgeInsets.only(bottom: KSpace.x7),
              child: Center(child: HilodyLogo(size: KIconSize.xl)),
            ),
          )
        : FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: cover,
          ),
  );
}

/// Picture of the "wallpaper" card: a drawn landscape in the hue of [seed]
/// (gray, without the colour dots, when null) with a window on it on the
/// desktop. Not the real wallpaper: the app cannot read that.
class KColorWallpaperPreview extends StatelessWidget {
  const KColorWallpaperPreview({super.key, required this.seed});

  final Color? seed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seed = this.seed;
    final own = seed == null ? null : hilodyColorScheme(seed, Brightness.light);
    final sky = own?.primaryContainer ?? scheme.surfaceContainerHighest;
    final far = own?.primary ?? scheme.outlineVariant;
    final near = own?.onPrimaryContainer ?? scheme.outline;
    Widget hill(Alignment center, double radius, Color color) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: center,
          radius: radius,
          colors: [color, color, color.withValues(alpha: 0)],
          stops: const [0, 0.98, 1],
        ),
      ),
    );
    return _Picture(
      dotsOf: seed,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: sky),
          hill(const Alignment(0.9, 1.6), 0.9, far),
          hill(const Alignment(-0.7, 1.8), 0.9, near),
          if (!kHostIsSheet(context))
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(KSpace.x2),
                child: SizedBox(
                  width: KSpace.x10,
                  height: KSpace.x3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.8),
                      borderRadius: KRadius.xxs,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The frame both pictures share: a fixed height, rounded corners and, with
/// [dotsOf], the primary, tertiary and secondary of a theme from that seed.
class _Picture extends StatelessWidget {
  const _Picture({required this.child, required this.dotsOf});

  static const double _heightSheet = 96;
  static const double _heightPanel = 72;

  final Widget child;
  final Color? dotsOf;

  @override
  Widget build(BuildContext context) {
    final seed = dotsOf;
    final scheme = seed == null
        ? null
        : hilodyColorScheme(seed, Theme.of(context).brightness);
    return ClipRRect(
      borderRadius: KRadius.sm,
      child: SizedBox(
        height: kHostIsSheet(context) ? _heightSheet : _heightPanel,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (scheme != null)
              Align(
                alignment: AlignmentDirectional.bottomEnd,
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.x2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: KRadius.full,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(KSpace.x1),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: KSpace.x1,
                        children: [
                          for (final c in [
                            scheme.primary,
                            scheme.tertiary,
                            scheme.secondary,
                          ])
                            SizedBox.square(
                              dimension: KSpace.x3,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
