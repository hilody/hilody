import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import 'anchored_panel_layout.dart';
import 'k_anchored_panel.dart';
import 'k_modal_surface.dart';
import 'k_sheet.dart';

/// Builds the body of a picker; [compact] is true only inside the anchored
/// desktop panel.
typedef PickerBodyBuilder = Widget Function(
  BuildContext context, {
  bool compact,
});

/// The frame every picker opens in: a bottom sheet on the mobile shell (unless
/// [dropdown] asks for the panel on both shells), a panel under [anchor] on the
/// desktop shell, a centred dialog when [centred] or when the anchor is not
/// laid out. [panelConstraints] sizes the anchored panel; [panelIntrinsicWidth]
/// lets its width follow the content inside those limits.
Future<T?> showPickerFrame<T>(
  BuildContext context, {
  required PickerBodyBuilder body,
  required BoxConstraints panelConstraints,
  bool panelIntrinsicWidth = false,
  GlobalKey? anchor,
  KAnchorAlign anchorAlign = KAnchorAlign.start,
  bool centred = false,
  bool dropdown = false,
}) {
  final box = centred ? null : anchor?.currentContext?.findRenderObject();
  final rect = box is RenderBox && box.attached
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  final panel = dropdown && rect != null;
  if (!centred && !panel && FormFactor.of(context) == FormFactor.mobile) {
    return showKSheet<T>(context, builder: body);
  }
  if (rect == null) {
    return kShowDialogCard<T>(context, builder: body, maxWidth: KLayout.dialog);
  }
  return showKAnchoredPanel<T>(
    context,
    anchor: rect,
    align: anchorAlign,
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
