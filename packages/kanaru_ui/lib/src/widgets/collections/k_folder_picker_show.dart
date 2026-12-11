import 'package:material_ui/material_ui.dart';

import '../../tokens/k_layout.dart';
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
/// [showKSheet] (a bottom sheet, a dialog from 600 dp up) as tall as its
/// content, at most 85 % of the window (80 % as a dialog), with its own
/// SnackBar messenger, so a message shows above the sheet. A message there is
/// a read-only toast: touches go through it to the footer under it. Use it
/// when the picker's slots (notice, banner, list end) change while it is open;
/// [builder] runs again with the sheet's state, so it can hold a
/// [KFolderPickerBody] whose slots follow your state. Give the body
/// `tapOutsideCloses: true`.
///
/// Returns the id of the folder chosen ('' for the top level) or null when
/// dismissed. [onChosen] runs before the sheet closes: return false to keep
/// it open.
///
/// The `context` [onChosen] receives belongs to the sheet: once the sheet is
/// dismissed (drag, tap outside, Back) it may be unmounted, so check
/// `context.mounted` before using it after an `await`. A write still running
/// when the sheet is dismissed is awaited before this returns, so a write to a
/// remote place needs its own timeout, or this future (and the caller waiting
/// on it) hangs with it. An error thrown by [onChosen] is not caught here: it
/// completes the returned future with that error, and nowhere else.
Future<String?> showKFolderPickerFrame(
  BuildContext context, {
  required KFolderPickerFrameBuilder builder,
  Future<bool> Function(BuildContext context, KFolderLevel level)? onChosen,
}) async {
  final pending = _PendingWrite();
  final dialog = MediaQuery.sizeOf(context).width >= KBreakpoints.compactSheet;
  final closed = await showKSheet<String>(
    context,
    maxHeightFraction: dialog ? _dialogMaxHeight : _sheetMaxHeight,
    builder: (sheet) => ScaffoldMessenger(
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          _Frame(builder: builder, onChosen: onChosen, pending: pending),
          // The sheet is as tall as its content, so the scaffold that hosts
          // the SnackBars is laid over it instead of holding it (a scaffold
          // body fills the sheet to its maximum). It takes no touches.
          const Positioned.fill(
            child: IgnorePointer(
              child: Scaffold(
                backgroundColor: Color(0x00000000),
                resizeToAvoidBottomInset: false,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  final written = await pending.write;
  final error = pending.error;
  if (error != null) Error.throwWithStackTrace(error.$1, error.$2);
  return closed ?? written;
}

const double _sheetMaxHeight = 0.85;
const double _dialogMaxHeight = 0.8;

/// The write of the last choice: the id when the sheet was meant to close, and
/// the error [onChosen] threw (reported once, by the returned future).
class _PendingWrite {
  Future<String?>? write;
  (Object, StackTrace)? error;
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
    } on Object catch (error, stack) {
      // Nobody listens to this future before the sheet closes, so the error
      // would reach the zone as unhandled: close the sheet and let the
      // function that opened it throw it, the one place that can.
      widget.pending.error = (error, stack);
      if (mounted) Navigator.of(context).pop();
      return null;
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _choose, () => Navigator.of(context).pop());
}

/// Opens the picker in [showKFolderPickerFrame]. Returns the id of the folder chosen ('' for the top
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
