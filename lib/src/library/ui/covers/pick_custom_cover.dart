import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/covers/cover_draft.dart';
import '../../state/covers/cover_texts.dart';
import '../../state/custom_cover_providers.dart';
import 'cover_dialog.dart';

/// Opens the "Ảnh bìa" dialog for the item [itemKey] of [kind] in save mode:
/// Lưu changes the cover everywhere and shows an undo snack bar.
///
/// Resolves to true only when the dialog closed itself after Lưu saved. Huỷ,
/// outside tap, Esc and Back give false. It is the dialog route's result, not
/// the save job's: the job may outlive the dialog, but the dialog only closes
/// with true once its own save succeeded.
Future<bool> pickCustomCover(
  BuildContext context,
  CustomCoverKind kind,
  String itemKey, {
  bool stacked = false,
}) async {
  final result = await _open(
    context,
    kind,
    itemKey,
    formMode: false,
    draft: null,
    stacked: stacked,
  );
  return result == true;
}

/// Opens the dialog in form mode (Sửa playlist): Chọn returns the
/// [CoverDraft] and writes nothing; null when cancelled or unchanged. The
/// caller owns the draft's temp files from then on. Pass the earlier [draft]
/// to reopen on it.
Future<CoverDraft?> pickCoverForForm(
  BuildContext context,
  CustomCoverKind kind,
  String itemKey, {
  CoverDraft? draft,
}) async {
  final result = await _open(
    context,
    kind,
    itemKey,
    formMode: true,
    draft: draft,
    stacked: false,
  );
  return result is CoverDraft ? result : null;
}

/// Route result: a [CoverDraft] (form mode), true (saved) or null.
Future<Object?> _open(
  BuildContext context,
  CustomCoverKind kind,
  String itemKey, {
  required bool formMode,
  required CoverDraft? draft,
  required bool stacked,
}) {
  // Taken now: the dialog and its save job outlive this context.
  final messenger = ScaffoldMessenger.of(context);
  final texts = CoverTexts.of(AppLocalizations.of(context));
  Widget dialog(BuildContext context) => CoverDialog(
    kind: kind,
    itemKey: itemKey,
    messenger: messenger,
    texts: texts,
    formMode: formMode,
    draft: draft,
  );
  return showKSheet<Object?>(
    context,
    maxWidth: KLayout.dialogWide,
    desktopMaxHeight: 760,
    // The footer stays put when the preview or the suggestions change.
    keepHeight: true,
    useRootNavigator: true,
    stacked: stacked,
    builder: (_) => Builder(builder: dialog),
  );
}
