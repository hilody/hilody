import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/link_opener.dart';

final _log = Logger('library.song_info');

/// Puts [url] on the clipboard and says so; a refusal is said too. The link
/// itself is never logged.
Future<void> copySongInfoLink(BuildContext context, String url) async {
  final l10n = AppLocalizations.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: url));
  } on Object catch (e) {
    _log.warning('copying the link failed: ${e.runtimeType}');
    if (context.mounted) showAppSnackBar(context, l10n.libraryMenuCopyFailed);
    return;
  }
  if (!context.mounted) return;
  showAppSnackBar(context, l10n.onlineMenuLinkCopied);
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
