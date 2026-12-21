import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import '../icons/k_icons.dart';
import 'k_gap.dart';
import 'k_icon_button.dart';

/// Body of the bottom sheet a long [KHelpIcon] message opens in.
class KHelpSheetBody extends StatelessWidget {
  const KHelpSheetBody({super.key, required this.message, this.title});

  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.x6, KSpace.x2, KSpace.x6, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const KGap(KSpace.x2),
          ],
          Flexible(
            child: SingleChildScrollView(
              child: Text(message, style: textTheme.bodyMedium),
            ),
          ),
          const KGap(KSpace.x2),
        ],
      ),
    );
  }
}

/// The floating card of a [KHelpIcon] popover / panel: fades in (instantly
/// with animations off), [title] only for the long panel.
class KHelpPopoverCard extends StatelessWidget {
  const KHelpPopoverCard({
    super.key,
    required this.message,
    required this.maxWidth,
    this.onClose,
    this.closeLabel,
    this.title,
  });

  static const double _shadowAlpha = 0.20;
  static const Offset _shadowOffset = Offset(0, 3);
  static const double _shadowBlur = 10;
  static const double _borderAlpha = 0.6;

  final String message;
  final String? title;
  final double maxWidth;
  final VoidCallback? onClose;
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final padding = title == null
        ? const EdgeInsets.symmetric(horizontal: KSpace.x4, vertical: KSpace.x3)
        : const EdgeInsets.all(KSpace.x4);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: animate ? 0 : 1, end: 1),
      duration: animate ? KMotion.fast : Duration.zero,
      curve: KMotion.emphasized,
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: KRadius.sm,
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: _shadowAlpha),
                offset: _shadowOffset,
                blurRadius: _shadowBlur,
              ),
            ],
          ),
          child: Material(
            elevation: 0,
            color: scheme.surfaceContainerHighest,
            shape: KShape.of(
              KRadius.sm,
              continuous: true,
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: _borderAlpha),
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null || onClose != null) ...[
                      Row(
                        children: [
                          Expanded(
                            child: title == null
                                ? const SizedBox.shrink()
                                : Text(
                                    title!,
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                          if (onClose != null)
                            KIconButton(
                              icon: KIcons.close,
                              tooltip:
                                  closeLabel ??
                                  MaterialLocalizations.of(context)
                                      .closeButtonLabel,
                              onPressed: onClose,
                            ),
                        ],
                      ),
                      const KGap(KSpace.x2),
                    ],
                    Flexible(
                      child: SingleChildScrollView(
                        child: Text(message, style: textTheme.bodyMedium),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
