import 'package:material_ui/material_ui.dart';

import '../k_sheet.dart';
import 'k_folder_picker.dart';
import 'k_folder_picker_source.dart';

/// Opens the picker in [showKSheet] (a bottom sheet, a dialog from 600 dp up)
/// at a fixed height so levels do not make it jump. Returns the id of the
/// folder chosen ('' for the top level) or null when dismissed. [onChosen]
/// runs before the sheet closes: return false to keep it open (show a
/// SnackBar through the given context; the sheet has its own messenger, so it
/// shows above the sheet).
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
}) => showKSheet<String>(
  context,
  fixedHeight: true,
  builder: (sheet) => ScaffoldMessenger(
    child: Scaffold(
      backgroundColor: const Color(0x00000000),
      resizeToAvoidBottomInset: false,
      body: Builder(
        builder: (inner) {
          var busy = false;
          return KFolderPickerBody(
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
            onDismiss: () => Navigator.of(inner).pop(),
            onChosen: (level) async {
              if (busy) return;
              busy = true;
              try {
                final close = await onChosen?.call(inner, level) ?? true;
                if (close && inner.mounted) {
                  Navigator.of(inner).pop(level.id ?? '');
                }
              } finally {
                busy = false;
              }
            },
          );
        },
      ),
    ),
  ),
);
