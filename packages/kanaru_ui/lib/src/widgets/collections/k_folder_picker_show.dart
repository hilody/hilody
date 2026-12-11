import 'package:material_ui/material_ui.dart';

import '../k_sheet.dart';
import 'k_folder_picker.dart';
import 'k_folder_picker_source.dart';

/// Builds what the frame of [showKFolderPickerFrame] holds. [choose] is the
/// picker's `onChosen` (one write at a time), [dismiss] its `onDismiss`.
typedef KFolderPickerFrameBuilder = Widget Function(
  BuildContext context,
  ValueChanged<KFolderLevel> choose,
  VoidCallback dismiss,
);

/// Opens a picker of your own in the sheet frame of [showKFolderPicker]: a
/// fixed-height [showKSheet] (a bottom sheet, a dialog from 600 dp up) with
/// its own SnackBar messenger, so a message shows above the sheet. Use it
/// when the picker's slots (notice, banner, list end) change while it is open;
/// [builder] runs again with the sheet's state, so it can hold a
/// [KFolderPickerBody] whose slots follow your state. Give the body
/// `tapOutsideCloses: true`.
///
/// Returns the id of the folder chosen ('' for the top level) or null when
/// dismissed. [onChosen] runs before the sheet closes: return false to keep
/// it open. A write still running when the sheet is dismissed is awaited
/// before this returns.
Future<String?> showKFolderPickerFrame(
  BuildContext context, {
  required KFolderPickerFrameBuilder builder,
  Future<bool> Function(BuildContext context, KFolderLevel level)? onChosen,
}) async {
  final pending = _PendingWrite();
  final closed = await showKSheet<String>(
    context,
    fixedHeight: true,
    builder: (sheet) => ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: const Color(0x00000000),
        resizeToAvoidBottomInset: false,
        body: _Frame(builder: builder, onChosen: onChosen, pending: pending),
      ),
    ),
  );
  final written = await pending.write;
  return closed ?? written;
}

/// The write of the last choice: the id when the sheet was meant to close.
class _PendingWrite {
  Future<String?>? write;
}

class _Frame extends StatefulWidget {
  const _Frame({
    required this.builder,
    required this.onChosen,
    required this.pending,
  });

  final KFolderPickerFrameBuilder builder;
  final Future<bool> Function(BuildContext context, KFolderLevel level)?
  onChosen;
  final _PendingWrite pending;

  @override
  State<_Frame> createState() => _FrameState();
}

class _FrameState extends State<_Frame> {
  bool _busy = false;

  void _choose(KFolderLevel level) {
    if (_busy) return;
    _busy = true;
    widget.pending.write = _write(level);
  }

  Future<String?> _write(KFolderLevel level) async {
    try {
      final close = await widget.onChosen?.call(context, level) ?? true;
      if (!close) return null;
      final id = level.id ?? '';
      if (mounted) Navigator.of(context).pop(id);
      return id;
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _choose, () => Navigator.of(context).pop());
}

/// Opens the picker in [showKFolderPickerFrame] at a fixed height so levels
/// do not make it jump. Returns the id of the folder chosen ('' for the top
/// level) or null when dismissed (drag down, tap outside, Esc, the dismiss
/// button, Back at the top). [onChosen] runs before the sheet closes: return
/// false to keep it open (show a SnackBar through the given context; the
/// sheet has its own messenger, so it shows above the sheet).
Future<String?> showKFolderPicker(
  BuildContext context, {
  required KFolderPickerSource source,
  required KFolderPickerTexts texts,
  required String Function(KFolderLevel level) primaryLabel,
  required bool Function(KFolderLevel level) primaryEnabled,
  Future<bool> Function(BuildContext context, KFolderLevel level)? onChosen,
  String? openAt,
  Widget? banner,
  Widget? footerNote,
  Widget? notice,
  Widget? listEnd,
  Listenable? reload,
}) => showKFolderPickerFrame(
  context,
  onChosen: onChosen,
  builder: (frame, choose, dismiss) => KFolderPickerBody(
    source: source,
    texts: texts,
    primaryLabel: primaryLabel,
    primaryEnabled: primaryEnabled,
    openAt: openAt,
    banner: banner,
    footerNote: footerNote,
    notice: notice,
    listEnd: listEnd,
    reload: reload,
    tapOutsideCloses: true,
    onDismiss: dismiss,
    onChosen: choose,
  ),
);
