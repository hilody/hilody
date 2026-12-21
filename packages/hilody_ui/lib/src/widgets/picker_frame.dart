import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import 'anchored_panel_layout.dart';
import 'k_anchored_panel.dart';
import 'k_modal_surface.dart';
import 'k_sheet.dart';

/// Builds the body of a picker; [compact] is true only inside the anchored
/// panel.
typedef PickerBodyBuilder = Widget Function(
  BuildContext context, {
  bool compact,
});

/// The frame every picker opens in: a bottom sheet on the mobile shell (unless
/// [dropdown] asks for the anchored menu on both shells, or [centred] asks for
/// a centred dialog on both shells so a question modal never stacks a second
/// sheet over an open picker), a panel under [anchor] on the desktop shell, or
/// a centred dialog when the anchor is not laid out.
///
/// [panelConstraints] sizes the anchored panel; [panelIntrinsicWidth] lets its
/// width follow the content inside those limits. [insetRows] forwards row-edge
/// inset styling to the anchored panel (false for non-row bodies such as
/// sliders). [dialogMaxWidth] and [dialogMaxHeight] bound the centred dialog;
/// [sheetFixedHeight] and [sheetMaxHeightFraction] apply to the bottom sheet.
Future<T?> showPickerFrame<T>(
  BuildContext context, {
  required PickerBodyBuilder body,
  required BoxConstraints panelConstraints,
  bool panelIntrinsicWidth = false,
  bool insetRows = true,
  double dialogMaxWidth = KLayout.dialog,
  double? dialogMaxHeight,
  bool sheetFixedHeight = false,
  double sheetMaxHeightFraction = 0.85,
  GlobalKey? anchor,
  KAnchorAlign anchorAlign = KAnchorAlign.start,
  bool centred = false,
  bool dropdown = false,
  bool stacked = false,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
  ValueChanged<ModalRoute<dynamic>>? onRoutePushed,
}) {
  final rect = centred ? null : AnchoredPanelLayout.rectOf(anchor);
  final panel = dropdown && rect != null;
  if (!centred && !panel && FormFactor.of(context) == FormFactor.mobile) {
    return showKSheet<T>(
      context,
      builder: body,
      fixedHeight: sheetFixedHeight,
      maxHeightFraction: sheetMaxHeightFraction,
      stacked: stacked,
      returnFocus: returnFocus,
      busy: busy,
      onRoutePushed: onRoutePushed,
    );
  }
  if (rect == null) {
    return kShowDialogCard<T>(
      context,
      builder: body,
      maxWidth: dialogMaxWidth,
      maxHeight: dialogMaxHeight,
      returnFocus: returnFocus,
      busy: busy,
      onRoutePushed: onRoutePushed,
    );
  }
  assert(onRoutePushed == null, 'Anchored panels do not support onRoutePushed');
  return showKAnchoredPanel<T>(
    context,
    anchor: rect,
    align: anchorAlign,
    insetRows: insetRows,
    returnFocus: returnFocus,
    busy: busy,
    builder: (context) => ConstrainedBox(
      constraints: panelConstraints,
      child: panelIntrinsicWidth
          ? IntrinsicWidth(child: body(context, compact: true))
          : body(context, compact: true),
    ),
  );
}

/// Title style of a picker: `titleMedium` bold, `titleSmall` in the anchored
/// panel.
TextStyle? pickerTitleStyle(TextTheme text, {required bool compact}) =>
    (compact ? text.titleSmall : text.titleMedium)?.copyWith(
      fontWeight: FontWeight.w700,
    );

/// Caption under a picker title: `bodySmall`, `onSurfaceVariant`.
TextStyle? pickerCaptionStyle(ThemeData theme) => theme.textTheme.bodySmall
    ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
