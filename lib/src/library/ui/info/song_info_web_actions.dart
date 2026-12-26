import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/link_opener.dart';

final _log = Logger('library.song_info');

/// Puts [url] on the clipboard and says so; a refusal is said too.
Future<void> copySongInfoLink(BuildContext context, String url) {
  final l10n = AppLocalizations.of(context);
  return copyText(
    context,
    url,
    done: l10n.onlineMenuLinkCopied,
    failed: l10n.libraryMenuCopyFailed,
  );
}

/// Hands [url] to the system. Opening can take seconds: when the page closed
/// meanwhile nothing is said; otherwise a failure is.
Future<void> openSongInfoLink(
  BuildContext context,
  LinkOpener opener,
  String url,
) async {
  final l10n = AppLocalizations.of(context);
  final uri = Uri.tryParse(url);
  var opened = false;
  if (uri != null) {
    try {
      opened = await opener.open(uri);
    } on Object catch (e) {
      _log.warning('opening the link failed: ${e.runtimeType}');
    }
  }
  if (opened || !context.mounted) return;
  showAppSnackBar(context, l10n.libraryInfoOpenLinkFailed);
}
