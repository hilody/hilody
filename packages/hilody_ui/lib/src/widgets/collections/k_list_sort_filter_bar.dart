import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../layout/large_text.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';
import '../k_end_wrap.dart';
import '../k_gap.dart';
import '../k_icon_button.dart';
import '../k_tonal_toggle_button.dart';
import 'k_list_sort_chip.dart';

/// Bar above every list: [leading] group on the left (count, play buttons,
/// breadcrumb), then on the right the optional [view] switch, the sort chip
/// ([sortLabel] only), the reverse button and the filter toggle (small icon
/// buttons, the same on every shell). [height] tall on both shells. No
/// scrolling of its own; the page makes it sticky if it wants.
///
/// From `kBigTextScale` the right group takes a second line when both do not
/// fit, so [height] is then a minimum and [leading] must not expand.
class KListSortFilterBar extends StatefulWidget {
  const KListSortFilterBar({
    super.key,
    required this.leading,
    required this.sortLabel,
    required this.ascending,
    required this.onSortPressed,
    this.onReverse,
    this.reverseTooltip,
    required this.filterOpen,
    required this.onFilterToggle,
    this.sortTooltip,
    required this.filterTooltip,
    this.view,
  }) : assert(
         onReverse == null || reverseTooltip != null,
         'a reverse button needs its reverseTooltip',
       );

  /// Left group; takes the room the right group leaves.
  final Widget leading;

  /// Chip text: the first criterion's name, `"Nghệ sĩ +2"` when several.
  final String sortLabel;

  /// Direction of the first criterion: picks the reverse button's arrow.
  final bool ascending;

  /// Opens the sort popover; [anchor] is the chip to attach it to
  /// (`showKSortPopover(anchor: anchor, ...)`).
  final void Function(GlobalKey anchor) onSortPressed;

  /// Reverses the whole order; null hides the reverse button.
  final VoidCallback? onReverse;
  final String? reverseTooltip;
  final bool filterOpen;
  final VoidCallback onFilterToggle;
  final String? sortTooltip;
  final String filterTooltip;

  /// The grid / list switch, left of the sort chip.
  final Widget? view;

  /// Width of a small icon button: icon plus padding 8 each side.
  static const double buttonSize = KIconSize.sm + 2 * KSpace.x2;

  /// Bar height on both shells, at 100 % text.
  static const double height = 40;

  /// Smallest bar height at [scaler]: one `labelLarge` line (14 / 20), the
  /// buttons do not scale. From `kBigTextScale` the bar can be taller (a
  /// second line, a wrapped count): measure it, do not reserve this.
  static double heightFor(TextScaler scaler) =>
      math.max(height, (scaler.scale(14) * 20 / 14).ceilToDouble());

  /// Sort chip height.
  static const double chipHeight = 32;

  @override
  State<KListSortFilterBar> createState() => _KListSortFilterBarState();
}

class _KListSortFilterBarState extends State<KListSortFilterBar> {
  final GlobalKey _chipKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final label = widget.sortLabel;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KListSortFilterBar.height),
      child: LayoutBuilder(
        // The chip is at most half of the bar (and leaves room for leading actions
        // such as the mobile play/shuffle buttons): a long label is ellipsized.
        builder: (context, bar) {
          final leadingMin = mobile ? 96.0 : 0.0;
          final buttons =
              1 +
              (widget.view == null ? 0 : 1) +
              (widget.onReverse == null ? 0 : 1);
          final big = isBigText(MediaQuery.textScalerOf(context));
          final room = bar.maxWidth - KListSortFilterBar.buttonSize * buttons;
          // At big text the controls can take a line of their own, so only
          // their own buttons come off the chip's width.
          final maxChipWidth = math.max(
            48.0,
            big
                ? room
                : math.min(bar.maxWidth / 2, room - leadingMin - KSpace.x3),
          );
          final controls = <Widget>[
            ?widget.view,
            ListSortChip(
              chipKey: _chipKey,
              label: label,
              semanticLabel: widget.sortTooltip == null
                  ? label
                  : '${widget.sortTooltip}: $label',
              tooltip: widget.sortTooltip ?? '',
              maxWidth: maxChipWidth,
              minHeight: KListSortFilterBar.chipHeight,
              onTap: () => widget.onSortPressed(_chipKey),
            ),
            if (widget.onReverse != null)
              KIconButton(
                tooltip: widget.reverseTooltip!,
                onPressed: widget.onReverse,
                icon: widget.ascending ? KIcons.sortAsc : KIcons.sortDesc,
                size: KIconSize.sm,
                padding: const EdgeInsets.all(KSpace.x2),
              ),
            KTonalToggleButton(
              tooltip: widget.filterTooltip,
              selected: widget.filterOpen,
              onPressed: widget.onFilterToggle,
              icon: KIcons.filter,
              disc: KListSortFilterBar.buttonSize,
            ),
          ];
          if (big) {
            return KEndWrap(
              spacing: KSpace.x3,
              start: widget.leading,
              end: Row(mainAxisSize: MainAxisSize.min, children: controls),
            );
          }
          return Row(
            children: [
              Expanded(child: widget.leading),
              const KGap(KSpace.x3),
              ...controls,
            ],
          );
        },
      ),
    );
  }
}
