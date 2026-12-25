import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/web_view.dart';
import 'web_page_dialog.dart';

/// What the page of one screen asks the user: its dialogs and its downloads.
class WebPageQuestions {
  WebPageQuestions(this._context, {required this.closing});

  final BuildContext _context;

  /// The screen is going or gone: nothing more is shown.
  final bool Function() closing;

  var _dialogs = 0;
  var _blocked = false;

  /// A page firing many downloads asks once.
  var _askingDownload = false;

  /// The user said no: later downloads of this page are dropped.
  var _declined = false;

  /// The page moved to another address, or the user loaded it again.
  void allowDownloads() => _declined = false;

  Future<WebDialogAnswer> ask(WebDialog dialog) async {
    const refused = (confirmed: false, value: null);
    if (closing() || _blocked) return refused;
    _dialogs++;
    final result = await showKDialog<WebPageDialogResult>(
      _context,
      // The third one on: the first two are ordinary use.
      builder: (_) => WebPageDialog(dialog: dialog, canBlock: _dialogs > 2),
    );
    if (result == null) return refused;
    if (result.block) _blocked = true;
    return result.answer;
  }

  /// Whether the user wants [url] opened in the browser.
  Future<bool> download(Uri url) async {
    if (closing() || _askingDownload || _declined) return false;
    _askingDownload = true;
    final l10n = AppLocalizations.of(_context);
    final open = await confirmAction(
      _context,
      title: l10n.pluginsWebDownloadTitle,
      message: l10n.pluginsWebDownloadBody(webHostLabel(url)),
      confirmLabel: l10n.pluginsWebOpenBrowser,
    );
    _askingDownload = false;
    _declined = !open;
    return open && !closing();
  }
}
