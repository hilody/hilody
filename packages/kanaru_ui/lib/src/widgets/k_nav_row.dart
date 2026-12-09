import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_focus_ring.dart';

/// One row of a sidebar (desktop sidebar / rail, mobile push sidebar).
///
/// Selected: `primary` 14 % tint (20 % on hover), a 3 dp `primary` bar on the
/// left edge clipped by the corner radius, `primary` [selectedIcon], label
/// `onSurface` w600. [onTap] null = disabled (dimmed, does nothing).
/// [expanded] false = rail: icon only. Keyboard focus draws the shared ring.
class KNavRow extends StatefulWidget {
  const KNavRow({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.expanded = true,
    this.leadingInset = KSpace.x3,
    this.trailing,
    this.semanticLabel,
    this.focusNode,
    this.glyph,
    this.value,
    this.active = false,
    this.held = false,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool expanded;

  /// Space before the icon; the mobile sidebar uses a smaller one.
  final double leadingInset;

  /// Optional end content (e.g. the "coming soon" text), shown when expanded.
  final Widget? trailing;

  /// Accessible name when it differs from [label] (e.g. "Albums, coming
  /// soon"). Defaults to [label], followed by [value] when there is one.
  final String? semanticLabel;

  /// Lets the owner move focus to this row (for example after a dialog it
  /// opened closes).
  final FocusNode? focusNode;

  /// Replaces the icon in the same 24 dp slot (a dotted icon whose dot hangs
  /// outside the box: it is not clipped). Colours inside it are its own.
  final Widget? glyph;

  /// Short state text at the end of the row ("23:41"). On the same line as
  /// the label when both fit, below it otherwise; never ellipsized.
  final String? value;

  /// Something is on: [value] is `primary`.
  final bool active;

  /// On but paused: [value] is `onSurfaceVariant` at 70 %. Wins over [active].
  final bool held;

  /// Width of the selection bar.
  static const double barWidth = 3;

  @override
  State<KNavRow> createState() => _KNavRowState();
}

class _KNavRowState extends State<KNavRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onTap != null;
    final selected = widget.selected && enabled;
    final iconColor = !enabled
        ? scheme.onSurface.withValues(alpha: 0.38)
        : selected
        ? scheme.primary
        : scheme.onSurfaceVariant;
    final labelColor = !enabled
        ? iconColor
        : selected
        ? scheme.onSurface
        : scheme.onSurfaceVariant;
    final valueColor = !enabled
        ? iconColor
        : widget.held
        ? scheme.onSurfaceVariant.withValues(alpha: 0.70)
        : widget.active
        ? scheme.primary
        : scheme.onSurfaceVariant;
    final textTheme = Theme.of(context).textTheme;
    final value = widget.value;
    final tint = selected
        ? scheme.primary.withValues(alpha: _hovered ? 0.20 : 0.14)
        : Colors.transparent;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected: selected,
      label:
          widget.semanticLabel ??
          (value == null ? widget.label : '${widget.label}, $value'),
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: KFocusRing(
          focused: _focused,
          radius: KRadius.xs,
          child: ClipRRect(
            borderRadius: KRadius.xs,
            // The tint sits below the Material, so the pressed splash is
            // painted over it and stays visible.
            child: AnimatedContainer(
              duration: duration,
              color: tint,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  focusNode: widget.focusNode,
                  onTap: widget.onTap,
                  onHover: (v) => setState(() => _hovered = v),
                  onFocusChange: (v) => setState(() => _focused = v),
                  // No hover / focus overlay: the spec tint (and KFocusRing)
                  // are the only hover and focus signals. Pressed keeps ink.
                  overlayColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.pressed)
                        ? null
                        : Colors.transparent,
                  ),
                  // At least 48 dp, taller with the text. The Stack is not
                  // expanded: the content is centred, the selection bar is
                  // positioned over the full height.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: KLayout.minTarget,
                    ),
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        // Vertical room so a wrapped label or a value below it
                        // does not touch the row's edges.
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: KSpace.x2,
                          ),
                          child: Row(
                            children: [
                              SizedBox(width: widget.leadingInset),
                              if (widget.glyph != null)
                                SizedBox.square(
                                  dimension: KIconSize.md,
                                  child: widget.glyph,
                                )
                              else
                                Icon(
                                  selected ? widget.selectedIcon : widget.icon,
                                  color: iconColor,
                                ),
                              if (widget.expanded) ...[
                                const SizedBox(width: KSpace.x3),
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.only(
                                      end: value != null ? KSpace.x3 : 0,
                                    ),
                                    // One line when label and value fit, the
                                    // value under the label when they do not.
                                    child: OverflowBar(
                                      alignment: MainAxisAlignment.spaceBetween,
                                      // Least gap between label and value; none
                                      // is added when the value goes below.
                                      spacing: KSpace.x2,
                                      overflowAlignment:
                                          OverflowBarAlignment.start,
                                      children: [
                                        Text(
                                          widget.label,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.labelLarge?.copyWith(
                                            color: labelColor,
                                            fontWeight: selected
                                                ? FontWeight.w600
                                                : null,
                                          ),
                                        ),
                                        if (value != null)
                                          Text(
                                            value,
                                            style: textTheme.bodySmall?.copyWith(
                                              color: valueColor,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                ?widget.trailing,
                              ],
                            ],
                          ),
                        ),
                        if (selected)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: KNavRow.barWidth,
                            child: ColoredBox(
                              key: const ValueKey('nav-row-bar'),
                              color: scheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
