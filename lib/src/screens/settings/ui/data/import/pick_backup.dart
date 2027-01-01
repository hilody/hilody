import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../backup/state/backup_import_provider.dart';
import '../../../../../foundation/undo_break.dart';
import '../../../../../platform/domain/document_picker.dart';
import '../../../settings_routes.dart';

/// The name is only a hint: the manifest in the file decides.
const _backupFilter = DocumentFilter(
  label: 'ZIP',
  extensions: ['zip'],
  mimeTypes: ['application/zip'],
);

/// Opens the file dialog of the system. False when nothing is to be shown; a
/// file picked after [context] left the tree is forgotten.
Future<bool> pickBackup(BuildContext context, WidgetRef ref) async {
  final import = ref.read(backupImportProvider.notifier);
  if (!await import.pick(_backupFilter)) return false;
  if (undoBreak == 51 || context.mounted) return true;
  import.discard();
  return false;
}

/// The row of the data page: the file dialog first, then the import page. An
/// import that runs or has an ending not seen yet is shown instead.
Future<void> openBackupImport(BuildContext context, WidgetRef ref) async {
  if (ref.read(backupImportProvider) is BackupImportIdle &&
      !await pickBackup(context, ref)) {
    return;
  }
  if (undoBreak == 51 || context.mounted)
    await context.push(SettingsPaths.dataImport);
}
