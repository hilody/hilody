import 'package:material_ui/material_ui.dart';

import '../tokens/k_space.dart';
import 'k_busy_modal_scope.dart';
import 'k_sheet_extent.dart';

/// The grip at the top of every mobile bottom sheet: a 32 x 4 pill, `outline`
/// at 60 %, 14 dp under the sheet top, in a [height] band (24 dp) that content
/// starts under. Replaces the M3 drag handle, whose fixed 48 dp box put the
/// pill about 20 dp too low. Dragging works over the whole sheet; the grip
/// offers dismiss and, on long sheets, expand or collapse.
/// Internal to hilody_ui (not exported).
class KSheetGrip extends StatelessWidget {
  const KSheetGrip({super.key, this.dismissible = true});

  /// Pill size (width, height) and gap above it.
  static const double pillWidth = KSpace.x7;
  static const double pillHeight = KSpace.x1;
  static const double pillTop = 14;

  /// Opacity of the `outline` colour.
  static const double pillAlpha = 0.6;

  /// Height of the band the grip takes: content starts right under it.
  static const double height = KSpace.x6;

  /// False when the sheet cannot be dragged away: no dismiss action.
  final bool dismissible;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline
        .withValues(alpha: pillAlpha);
    final band = SizedBox(
      height: height,
      width: double.infinity,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: pillTop),
          child: SizedBox(
            width: pillWidth,
            height: pillHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(pillHeight / 2),
              ),
            ),
          ),
        ),
      ),
    );
    // A sheet that cannot be dragged away or is busy has no dismiss action.
    if (!dismissible || KBusyModalScope.of(context)) {
      return ExcludeSemantics(child: band);
    }
    final extent = KSheetExtentScope.of(context);
    Widget actions(bool? expanded) => Semantics(
      onExpand: expanded == false ? () => extent!.snap(context, true) : null,
      onCollapse: expanded == true ? () => extent!.snap(context, false) : null,
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      container: true,
      button: true,
      onTap: () => ModalRoute.of(context)?.navigator?.maybePop(),
      child: band,
    );
    if (extent == null) return actions(null);
    return ValueListenableBuilder<bool?>(
      valueListenable: extent.expanded,
      builder: (_, expanded, _) => actions(expanded),
    );
  }
}
