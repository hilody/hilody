import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../theme/k_row_colors.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_focus_ring.dart';
import 'k_inset_shape.dart';
import 'k_row_edges.dart';
import 'k_row_fade.dart';
import 'k_start_arrows.dart';
import 'selection_action_row_content.dart';

/// Body of a `SelectionRow.action`: a button that does something at once,
/// never a choice (no mark, no selected state). Arrow keys move focus between
/// start buttons of a `KStartArea`.
/// Touch shells: a standard flat 56 dp row (no card) with the detail under the
/// title; in a bottom sheet its tint is full width with square corners and the
/// row reaches both sheet edges (the call site does not pad it; its content
/// sits on the 16 dp axis). The running card keeps a tonal fill, radius 12,
/// inside a 16 dp gutter. Desktop: the dense 40 / 36 row with the detail on
/// the same line, right. With [dense] true, that 40 / 36 dropdown geometry
/// (detail on the same line to the right, `bodyMedium`, `onSurfaceVariant`
/// icon, `KRadius.md` shape, no outer gutter) applies on every form factor.
/// `opensMore` (a button that opens a further screen instead of starting
/// something) is an outlined button on both shells: inset from the edges (16
/// touch, 8 desktop), radius 12, `outlineVariant` outline, bold `onSurface`
/// title, 56 / 48 dp high.
/// Built only by `SelectionRow`.
class SelectionActionRow extends StatefulWidget {
  const SelectionActionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.disabledReason,
    required this.enabled,
    required this.dense,
    required this.opensMore,
    required this.running,
    required this.autofocus,
    required this.hint,
    required this.onTap,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final String? disabledReason;
  final bool enabled;
  final bool dense;
  final bool opensMore;
  final bool running;
  final bool autofocus;
  final String? hint;
  final VoidCallback? onTap;

  @override
  State<SelectionActionRow> createState() => _SelectionActionRowState();
}

class _SelectionActionRowState extends State<SelectionActionRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final compact = widget.dense || desktop;
    final reason = widget.disabledReason;
    final active = widget.enabled && reason == null && widget.onTap != null;
    final edges = KRowEdgesScope.maybeOf(context);
    final outlined = widget.opensMore;
    final radius = outlined
        ? KRadius.sm
        : widget.dense
        ? edges.corners(KRadius.md)
        : desktop
        ? KRadius.xs
        : (widget.running ? KRadius.sm : edges.corners(KRadius.sm));
    final bleed =
        !desktop &&
        !widget.running &&
        !outlined &&
        edges == KRowEdges.fullBleed;
    // Dense geometry of KLayout: 40 hit area, 36 visible shape, centred.
    final band = compact && !outlined
        ? (KLayout.dropdownRowHeight - KLayout.dropdownRowVisible) / 2
        : 0.0;
    final brightness = Theme.of(context).brightness;
    final onCard = widget.running ? scheme.onPrimaryContainer : null;
    final fill = widget.running ? scheme.primaryContainer : null;
    final titleStyle = (compact ? text.bodyMedium : text.titleMedium)?.copyWith(
      fontWeight: widget.opensMore || widget.running
          ? FontWeight.w700
          : (widget.dense ? null : FontWeight.w500),
      color: active ? onCard : KRowColors.disabledTitle(scheme, brightness),
    );
    final detailStyle = (widget.dense ? text.bodyMedium : text.bodySmall)
        ?.copyWith(
          color: active
              ? onCard ?? scheme.onSurfaceVariant
              : KRowColors.disabledSubtitle(scheme, brightness),
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final Widget? detail = reason != null ? Text(reason) : widget.subtitle;
    final titleWidget = DefaultTextStyle.merge(
      style: titleStyle,
      child: widget.title,
    );
    final detailWidget = detail == null
        ? null
        : DefaultTextStyle.merge(
            style: detailStyle,
            textAlign: compact ? TextAlign.end : null,
            child: detail,
          );
    final minHeight = compact
        ? (widget.running || outlined ? 48.0 : KLayout.dropdownRowHeight)
        : 56.0;
    return MergeSemantics(
      child: Semantics(
        container: true,
        button: true,
        enabled: active,
        focusable: active,
        focused: active ? _focused : null,
        hint: widget.hint,
        // A row in a bottom sheet spans the whole sheet width, so the call
        // site leaves it out of its side padding; dense dropdown rows sit
        // inside a menu that supplies its own padding; everywhere else the
        // row keeps the 16 dp gutter itself.
        child: Padding(
          padding: EdgeInsets.only(
            left: bleed || widget.dense
                ? 0
                : (outlined && desktop ? KSpace.x2 : KSpace.x4),
            right: bleed || widget.dense
                ? 0
                : (outlined && desktop ? KSpace.x2 : KSpace.x4),
            top: outlined ? (compact ? KSpace.x1 + 2 : KSpace.x2) : 0,
          ),
          child: Stack(
            children: [
              Positioned.fill(
                top: band,
                bottom: band,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: fill,
                    shape: outlined
                        ? RoundedRectangleBorder(
                            borderRadius: radius,
                            side: BorderSide(
                              color: scheme.outlineVariant.withValues(
                                alpha: active ? 1 : 0.5,
                              ),
                            ),
                          )
                        : KShape.of(radius),
                  ),
                ),
              ),
              Positioned.fill(
                top: band,
                bottom: band,
                child: IgnorePointer(
                  child: KFocusRing(
                    focused: _focused,
                    radius: radius,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              KStartMarker(
                child: Shortcuts(
                  shortcuts: kStartArrowShortcuts(Directionality.of(context)),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      customBorder: KInsetShape(KShape.of(radius), band),
                      hoverColor: scheme.onSurface.withValues(alpha: 0.08),
                      // Keyboard focus is the ring around the visible shape.
                      focusColor: const Color(0x00000000),
                      highlightColor: scheme.onSurface.withValues(alpha: 0.10),
                      autofocus: widget.autofocus,
                      canRequestFocus: active,
                      onFocusChange: (v) => setState(() => _focused = v),
                      onTap: active ? widget.onTap : null,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minHeight),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? KSpace.x3 : KSpace.x4,
                            vertical: compact ? KSpace.x2 : KSpace.x1 + 2,
                          ),
                          child: ActionRowContent(
                            leading: widget.leading == null
                                ? null
                                : KRowFade(
                                    off: !active,
                                    child: widget.leading!,
                                  ),
                            title: widget.dense && detailWidget != null
                                ? Row(
                                    children: [
                                      Expanded(child: titleWidget),
                                      const SizedBox(width: KSpace.x3),
                                      detailWidget,
                                    ],
                                  )
                                : titleWidget,
                            detail: widget.dense ? null : detailWidget,
                            desktop: compact,
                            running: widget.running,
                            color: !active
                                ? KRowColors.disabledIcon(scheme, brightness)
                                : onCard ??
                                      (widget.dense
                                          ? scheme.onSurfaceVariant
                                          : null),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
