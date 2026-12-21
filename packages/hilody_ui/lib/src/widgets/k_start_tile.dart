import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/form_factor.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_press_surface.dart';
import 'k_row_edges.dart';
import 'k_start_arrows.dart';

/// Touch tile sizes: title 18, "opens more" title 15, padding 12 x 6.
const double _touchTitle = 18;
const double _touchCustomTitle = 15;
const double _padX = KSpace.x3;
const double _touchPadY = KSpace.x1 + 2;

/// A start button: a title with a detail line under it ("45 phút" / "đến
/// 23:40"). Tapping it does the thing at once. Not a choice: no check mark,
/// no selected state. Lay tiles out in a [KStartTileGrid].
///
/// [opensMore] adds a trailing chevron for a further screen. Hover 8 %,
/// press 10 % (touch shells also scale to 97 %), keyboard focus draws the
/// 2 dp `primary` ring inside. [onPressed] null = disabled. Enter / Space
/// activate it; arrow keys move between tiles inside a [KStartArea].
class KStartTile extends StatelessWidget {
  const KStartTile({
    super.key,
    required this.title,
    required this.semanticLabel,
    required this.onPressed,
    this.detail,
    this.opensMore = false,
    this.autofocus = false,
    this.focusNode,
  });

  final String title;
  final String? detail;

  /// Spoken name, with the detail in words ("Bắt đầu 15 phút, dừng lúc 23:40").
  final String semanticLabel;
  final VoidCallback? onPressed;

  final bool opensMore;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final radius = KRadius.sm;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final enabled = onPressed != null;
    // Touch sizes sit between two M3 roles (18 / 15 for the title), so the
    // role is the base and the size and line height are set from tokens below.
    final titleStyle = desktop
        ? (opensMore ? text.titleSmall : text.titleMedium)
        : text.titleMedium?.copyWith(
            fontSize: opensMore ? _touchCustomTitle : _touchTitle,
            height: opensMore ? 22 / _touchCustomTitle : 24 / _touchTitle,
          );
    final padY = desktop ? KSpace.x2 : _touchPadY;
    return KStartMarker(
      child: KPressSurface(
        onPressed: onPressed,
        radius: radius,
        semanticLabel: semanticLabel,
        shortcuts: kStartArrowShortcuts(Directionality.of(context)),
        focusNode: focusNode,
        autofocus: autofocus,
        builder: (context, overlay, pressed) => Opacity(
          opacity: enabled ? 1 : 0.38,
          child: AnimatedScale(
            scale: pressed && animate && !desktop ? 0.97 : 1,
            duration: animate ? KMotion.fast : Duration.zero,
            child: Container(
              constraints: BoxConstraints(minHeight: 56),
              padding: EdgeInsetsDirectional.fromSTEB(
                _padX,
                padY,
                opensMore ? KSpace.x1 + 2 : _padX,
                padY,
              ),
              decoration: ShapeDecoration(
                color: Color.alphaBlend(
                  scheme.onSurface.withValues(alpha: overlay),
                  _startFill(context),
                ),
                shape: KShape.of(radius),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: titleStyle?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (detail != null)
                          Text(
                            detail!,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (opensMore) ...[
                    const SizedBox(width: KSpace.x1 / 2),
                    Icon(
                      KIcons.chevronRight,
                      size: KIconSize.xs,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Color _startFill(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return FormFactor.of(context) == FormFactor.desktop
      ? scheme.surfaceContainerHighest
      : scheme.surfaceContainerHigh;
}

/// A group of full-width start actions sharing the fill of [KStartTile].
class KStartRowGroup extends StatelessWidget {
  const KStartRowGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: _startFill(context),
    borderRadius: KRadius.md,
    clipBehavior: Clip.antiAlias,
    child: KRowEdgesScope(
      edges: KRowEdges.fullBleed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
