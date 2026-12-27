import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/registry_entries.dart'
    show CloudFolderRemoveTexts;

/// Asks the user to confirm removing a cloud folder from the library.
///
/// Explains that songs in the folder leave the library while liked songs and
/// songs in playlists remain in the library, history keeps song titles, and
/// files on the server stay untouched and browsable in Online.
Future<bool> confirmRemoveCloudFolder(
  BuildContext context, {
  required String folderName,
  required String accountName,
  CloudFolderRemoveTexts? texts,
}) {
  final l10n = AppLocalizations.of(context);
  return confirmAction(
    context,
    title: l10n.cloudFolderRemoveTitle(folderName),
    message: texts?.body ?? l10n.cloudFolderRemoveBody,
    details: Text(texts?.detail ?? l10n.cloudFolderRemoveDetail(accountName)),
    destructive: true,
    cancelLabel: l10n.scanSetupSheetCancel,
    confirmLabel: texts?.confirm ?? l10n.cloudFolderRemoveConfirm,
  );
}
