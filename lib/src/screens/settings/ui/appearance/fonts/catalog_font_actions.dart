import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../fonts/domain/app_font.dart';
import '../../../../../fonts/domain/font_catalog.dart';
import '../../../../../fonts/state/font_downloads.dart';
import '../../../../../fonts/state/installed_catalog_fonts.dart';

final _log = Logger('catalog_font_actions');

/// Downloads [font] and tells the user how it went. The download goes on when
/// the page is closed, so the snack bar goes through a messenger taken before
/// the await. The font is not applied.
Future<void> downloadCatalogFont(
  BuildContext context,
  WidgetRef ref,
  CatalogFont font,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final result = await ref.read(fontDownloadsProvider.notifier).download(font);
  // The whole app may be gone by now; leaving only the page must still tell.
  if (!messenger.mounted) return;
  switch (result) {
    case FontDownloadResult.done:
      showAppSnackBarOn(messenger, l10n.fontsDownloaded);
    case FontDownloadResult.failed:
      showAppSnackBarOn(messenger, l10n.fontsDownloadFailed(font.label));
    case FontDownloadResult.cancelled:
    case FontDownloadResult.ignored:
      break;
  }
}

/// Deletes the downloaded [font] at once (it can be downloaded again).
void deleteCatalogFont(BuildContext context, WidgetRef ref, CatalogFont font) {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  try {
    ref.read(installedCatalogFontsProvider.notifier).delete(font.id);
  } on StateError {
    return; // in use or downloading: the row offers no delete anyway
  } on FontDeleteException catch (e) {
    _log.warning('Delete of "${font.id}" failed: $e');
    showAppSnackBarOn(messenger, l10n.fontsDeleteFailed(font.label));
    return;
  }
  showAppSnackBarOn(messenger, l10n.fontsDeleted);
}
