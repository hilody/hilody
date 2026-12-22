import 'package:material_ui/material_ui.dart';

import '../picker_frame.dart';

/// Opens a [KColorSourcePicker] in the picker frame: a bottom sheet on the
/// mobile shell, a panel under [anchor] on the desktop one (a centred dialog
/// when the anchor is not laid out). Completes when it closes; every change is
/// applied at once through the callbacks of the picker [builder] returns. Pass
/// its `compact` to [KColorSourcePicker.compact].
Future<void> showKColorSourcePicker(
  BuildContext context, {
  required Widget Function(BuildContext context, {required bool compact})
  builder,
  GlobalKey? anchor,
}) => showPickerFrame<void>(
  context,
  anchor: anchor,
  insetRows: false,
  panelConstraints: const BoxConstraints.tightFor(width: _panelWidth),
  dialogMaxWidth: _panelWidth,
  body: (context, {bool compact = false}) => builder(context, compact: compact),
);

const double _panelWidth = 400;
