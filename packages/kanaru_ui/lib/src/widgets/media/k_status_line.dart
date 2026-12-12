import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../k_press_surface.dart';

/// One row that says a short state and, optionally, offers an action:
/// `[leading] text [action]`. The whole row is one button ([onTap]); the
/// action is a tinted label inside it, not a button of its own.
///
/// A text that does not fit ends with an ellipsis; the action is never cut.
/// The row grows with the text scale (32 dp at 100 %). [onTap] null: a plain
/// line with no interaction.
class KStatusLine extends StatelessWidget {
  const KStatusLine({
    super.key,
    required this.text,
    this.leading,
    this.action,
    this.centered = false,
    this.onTap,
  });

  /// Icon or ring before the text; drawn 18 dp wide.
  final Widget? leading;
  final String text;

  /// Label of the tinted action at the end.
  final String? action;

  /// Centre the content when it is narrower than the row.
  final bool centered;
  final VoidCallback? onTap;

  static const double _leadingSize = 18;
  static const double _gap = 6;
  static const double _height = 32;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final textStyle = base.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
    );
    final actionStyle = textStyle.copyWith(color: scheme.onSecondaryContainer);
    final label = action == null ? text : '$text. $action';
    Widget row = Row(
      mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (leading != null) ...[
          SizedBox.square(dimension: _leadingSize, child: leading),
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
        if (action != null) ...[
          const SizedBox(width: _gap),
          DecoratedBox(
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
          ),
        ],
      ],
    );
    row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _height),
      child: row,
    );
    if (centered) row = Center(child: row);
    if (onTap == null) {
      return Semantics(label: label, excludeSemantics: true, child: row);
    }
    return KPressSurface(
      onPressed: onTap,
      radius: KRadius.sm,
      semanticLabel: label,
      builder: (context, overlay, pressed) =>
          Opacity(opacity: pressed ? 0.6 : 1, child: row),
    );
  }
}
