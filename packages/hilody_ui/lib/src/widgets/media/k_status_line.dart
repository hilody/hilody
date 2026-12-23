import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../k_press_dim.dart';

/// A status sentence and optional action label. By default they share a
/// single row inside the primary button. Long sentences ellipsize first.
///
/// With [secondaryAction], both actions sit below the sentence (with [compact]
/// the second one stands beside them). Place the
/// primary button behind this widget in a Stack so the secondary button gets
/// an independent hit target and spoken name.
class KStatusLine extends StatelessWidget {
  const KStatusLine({
    super.key,
    required this.text,
    this.leading,
    this.action,
    this.centered = false,
    this.compact = false,
    this.secondaryAction,
  });

  /// Icon or ring before the text; drawn 18 dp wide. An [Icon] without a size
  /// or a colour of its own takes the row's.
  final Widget? leading;
  final String text;

  /// Label of the tinted action at the end.
  final String? action;

  /// Centre the content when it is narrower than the row.
  final bool centered;

  /// With a secondary action, for a block lower than the two rows: the
  /// secondary button stands after the sentence and the action, as high as the
  /// block. Needs a bounded height.
  final bool compact;

  /// With a secondary action, the sentence sits above the actions. The
  /// enclosing primary button sits behind this row in a Stack.
  final ({String text, String label, IconData icon, VoidCallback onPressed})?
  secondaryAction;

  static double actionsHeight(BuildContext context) =>
      max(48, MediaQuery.textScalerOf(context).scale(24) + 16);

  static const double _leadingSize = 18;
  static const double _gap = 6;
  static const double _height = 32;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final textStyle = base.copyWith(
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
    );
    final secondary = secondaryAction;
    if (secondary != null) {
      final scale = MediaQuery.textScalerOf(context);
      final height = actionsHeight(context);
      final iconSize = scale.scale(_leadingSize);
      final style = textStyle.copyWith(height: 20 / 14);
      Widget face(String title, {IconData? icon}) {
        final primary = icon == null;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: primary
                ? scheme.secondaryContainer
                : centered || compact
                ? scheme.surfaceContainerHigh
                : scheme.onSurface.withValues(alpha: 0.08),
            borderRadius: KRadius.sm,
          ),
          child: SizedBox(
            height: height - 16,
            child: Padding(
              padding: EdgeInsets.only(left: primary ? 12 : 10, right: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: _gap,
                children: [
                  if (icon != null)
                    Icon(icon, size: iconSize, color: scheme.onSurfaceVariant),
                  Text(
                    title,
                    maxLines: 1,
                    softWrap: false,
                    style: primary
                        ? style.copyWith(
                            color: scheme.onSecondaryContainer,
                            fontWeight: FontWeight.w700,
                          )
                        : style,
                  ),
                ],
              ),
            ),
          ),
        );
      }

      // Only the secondary button intercepts taps or contributes semantics.
      Widget passive(Widget child) =>
          ExcludeSemantics(child: IgnorePointer(child: child));
      final sentence = passive(
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            if (leading != null)
              IconTheme.merge(
                data: IconThemeData(
                  size: iconSize,
                  color: scheme.onSurfaceVariant,
                ),
                child: leading!,
              ),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ],
        ),
      );
      final primary = action == null
          ? null
          : passive(FittedBox(fit: BoxFit.scaleDown, child: face(action!)));
      Widget hide({double? tall}) => KPressDim(
        onPressed: secondary.onPressed,
        semanticLabel: secondary.label,
        radius: KRadius.sm,
        child: SizedBox(
          height: tall,
          child: Center(
            widthFactor: 1,
            child: face(secondary.text, icon: secondary.icon),
          ),
        ),
      );
      if (compact) {
        return Row(
          spacing: 8,
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [sentence, ?primary],
              ),
            ),
            hide(tall: double.infinity),
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          sentence,
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              if (primary != null) Flexible(child: primary),
              hide(tall: height),
            ],
          ),
        ],
      );
    }
    final actionStyle = textStyle.copyWith(color: scheme.onSecondaryContainer);
    final label = action == null ? text : '$text. $action';
    final lead = leading;
    final button = action == null
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: KRadius.sm,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _height),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    action!,
                    maxLines: 1,
                    softWrap: false,
                    style: actionStyle,
                  ),
                ),
              ),
            ),
          );
    // What stands beside the action whatever the text does.
    final beside = _gap + (lead == null ? 0 : _leadingSize + _gap);
    Widget row = LayoutBuilder(
      builder: (context, box) => Row(
        mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (lead != null) ...[
            IconTheme.merge(
              data: IconThemeData(
                size: _leadingSize,
                color: scheme.onSurfaceVariant,
              ),
              child: SizedBox.square(dimension: _leadingSize, child: lead),
            ),
            const SizedBox(width: _gap),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: textStyle,
            ),
          ),
          if (button != null) ...[
            const SizedBox(width: _gap),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: max(0, box.maxWidth - beside),
              ),
              child: FittedBox(fit: BoxFit.scaleDown, child: button),
            ),
          ],
        ],
      ),
    );
    row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _height),
      child: row,
    );
    if (centered) row = Center(child: row);
    return Semantics(label: label, excludeSemantics: true, child: row);
  }
}
