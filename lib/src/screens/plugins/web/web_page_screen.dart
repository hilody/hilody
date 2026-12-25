import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../online/ui/search/open_results.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/domain/web_view.dart';
import '../../../platform/state/link_opener_provider.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../platform/ui/platform_web_view.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import 'open_in_app_button.dart';
import 'web_address_bar.dart';
import 'web_error_view.dart';
import 'web_page_dialog.dart';

final _log = Logger('plugins.web_page');

/// Opens the web page [url] of the plugin [installId] over the whole app.
/// When the user chose to open what is on screen inside the app, it is opened
/// once the page is gone.
Future<void> openPluginWebPage(
  BuildContext context, {
  required String installId,
  required Uri url,
}) async {
  final exit = await Navigator.of(context, rootNavigator: true)
      .push<WebPageExit>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PluginWebPageScreen(installId: installId, url: url),
        ),
      );
  if (exit == null || !context.mounted) return;
  openOnlineLink(context, exit.installId, exit.url);
}

/// The web page of a plugin with its own address bar and footer. Every way out
/// waits for the page to be closed before the screen goes.
class PluginWebPageScreen extends ConsumerStatefulWidget {
  const PluginWebPageScreen({
    super.key,
    required this.installId,
    required this.url,
  });

  final String installId;
  final Uri url;

  @override
  ConsumerState<PluginWebPageScreen> createState() =>
      _PluginWebPageScreenState();
}

class _PluginWebPageScreenState extends ConsumerState<PluginWebPageScreen> {
  static const double _footerHeight = 56;
  static const double _progressHeight = 3;

  late WebViewSession _session;

  /// The address field's text while it is edited; null shows the host.
  TextEditingController? _editing;

  /// The page is closing: a second exit does nothing.
  var _leaving = false;

  /// An error was on screen and the next page is not there yet: the engine's
  /// own error page must not show through.
  var _covered = false;

  /// Dialogs the page has opened since the screen did.
  var _dialogs = 0;
  var _dialogsBlocked = false;

  /// A download is being asked about: a page firing many asks once.
  var _askingDownload = false;

  /// The old page is gone and the site data is being removed.
  var _clearing = false;

  @override
  void initState() {
    super.initState();
    // Read early, so that the level is known when a load fails.
    ref.read(networkCostProvider);
    _session = _newSession(widget.url);
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _editing?.dispose();
    super.dispose();
  }

  WebViewSession _newSession(Uri url) =>
      WebViewSession(url: url, onDialog: _ask, onDownload: _offerDownload)
        ..addListener(_onSession);

  Future<WebDialogAnswer> _ask(WebDialog dialog) async {
    const refused = (confirmed: false, value: null);
    if (!mounted || _leaving || _dialogsBlocked) return refused;
    _dialogs++;
    final result = await showKDialog<WebPageDialogResult>(
      context,
      // The third one on: the first two are ordinary use.
      builder: (_) => WebPageDialog(dialog: dialog, canBlock: _dialogs > 2),
    );
    if (result == null) return refused;
    if (result.block) _dialogsBlocked = true;
    return result.answer;
  }

  Future<void> _offerDownload(Uri url) async {
    if (!mounted || _leaving || _askingDownload) return;
    _askingDownload = true;
    final l10n = AppLocalizations.of(context);
    final open = await confirmAction(
      context,
      title: l10n.pluginsWebDownloadTitle,
      message: l10n.pluginsWebDownloadBody(url.host),
      confirmLabel: l10n.pluginsWebOpenBrowser,
    );
    _askingDownload = false;
    if (open && mounted) await _openBrowser(url);
  }

  void _onSession() {
    if (!mounted) return;
    final state = _session.state;
    if (state.processGone) {
      unawaited(_leave(toast: AppLocalizations.of(context).pluginsWebPageGone));
    }
    setState(() {
      if (state.error != null) {
        _covered = true;
      } else if (!state.loading) {
        _covered = false;
      }
    });
  }

  /// The only way out. The page is closed first; then this screen and whatever
  /// it opened over itself go.
  Future<void> _leave({WebPageExit? exit, String? toast}) async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context)!;
    await _session.close();
    if (!route.isActive) return;
    navigator.popUntil((r) => r == route || r is! PopupRoute);
    if (route.isCurrent) {
      navigator.pop(exit);
    } else {
      navigator.removeRoute(route, exit);
    }
    if (toast != null) showAppSnackBarOn(messenger, toast);
  }

  /// Back: stop editing, then the page before, then out.
  void _back() {
    if (_leaving) return;
    if (_clearing) {
      unawaited(_leave());
    } else if (_editing != null) {
      _stopEditing();
    } else if (_session.state.canGoBack) {
      unawaited(_session.goBack());
    } else {
      unawaited(_leave());
    }
  }

  /// The address on screen: of the error when there is one, else the committed
  /// page, else the one being opened.
  Uri get _shown {
    final state = _session.state;
    return (state.error != null ? state.errorUrl : state.url) ?? widget.url;
  }

  void _edit() {
    final url = _shown.toString();
    setState(
      () => _editing = TextEditingController.fromValue(
        TextEditingValue(
          text: url,
          selection: TextSelection(baseOffset: 0, extentOffset: url.length),
        ),
      ),
    );
  }

  void _stopEditing() {
    final controller = _editing;
    if (controller == null || !mounted) return;
    setState(() => _editing = null);
    // The field is still in the tree until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  }

  void _submit(String input) {
    final l10n = AppLocalizations.of(context);
    switch (parseTypedAddress(input)) {
      case TypedWebAddress(:final url):
        _stopEditing();
        unawaited(_session.load(url));
      case TypedOtherScheme():
        _stopEditing();
        showAppSnackBar(context, l10n.pluginsWebHttpsOnly);
      case TypedInvalidAddress():
        showAppSnackBar(context, l10n.pluginsWebBadAddress);
    }
  }

  Future<void> _openBrowser(Uri url) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    if (!await ref.read(linkOpenerProvider).open(url)) {
      showAppSnackBarOn(messenger, l10n.pluginsWebOpenBrowserFailed);
    }
  }

  Future<void> _copy(Uri url) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: url.toString()));
    showAppSnackBarOn(messenger, l10n.pluginsWebLinkCopied);
  }

  /// Closes the page, removes every site's data, then opens the same address
  /// afresh: nothing of the old page may keep a session.
  Future<void> _clearData() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmAction(
      context,
      title: l10n.pluginsWebClearTitle,
      message: l10n.pluginsWebClearBody,
      confirmLabel: l10n.pluginsWebClearConfirm,
      destructive: true,
    );
    if (!confirmed || !mounted || _leaving) return;
    final old = _session..removeListener(_onSession);
    final url = old.state.url;
    setState(() => _clearing = true);
    var cleared = true;
    try {
      await old.closeAndClearData();
    } catch (e) {
      // The error text can hold an address.
      _log.warning('website data not cleared: ${e.runtimeType}');
      cleared = false;
    }
    showAppSnackBarOn(
      messenger,
      cleared ? l10n.pluginsWebCleared : l10n.pluginsWebClearFailed,
    );
    if (!mounted || _leaving) return;
    setState(() {
      _clearing = false;
      _covered = false;
      _session = _newSession(url ?? widget.url);
    });
  }

  void _openMenu() {
    final l10n = AppLocalizations.of(context);
    final url = _shown;
    unawaited(
      showKLayeredMenu(
        context,
        root: KMenuPage(
          groups: [
            [
              KMenuRow(
                title: l10n.pluginsWebOpenBrowser,
                icon: KIcons.openInNew,
                onTap: () => unawaited(_openBrowser(url)),
              ),
              KMenuRow(
                title: l10n.pluginsWebCopyLink,
                icon: KIcons.copy,
                onTap: () => unawaited(_copy(url)),
              ),
              KMenuRow(
                title: l10n.pluginsWebShare,
                icon: KIcons.share,
                soonLabel: l10n.appComingSoon,
              ),
            ],
            [
              KMenuRow(
                title: l10n.pluginsWebClear,
                icon: KIcons.delete,
                onTap: () => unawaited(_clearData()),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The plugin was removed while its page was open.
    ref.listen(installedPluginsProvider, (_, next) {
      final rows = next.value;
      if (rows != null && !rows.any((r) => r.installId == widget.installId)) {
        unawaited(_leave());
      }
    });
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // While the data goes the screen shows a blank page that is loading.
    final state = _clearing
        ? const WebViewState(loading: true)
        : _session.state;
    final url = _shown;
    return PopScope(
      // Never popped behind our back: the page has to be closed first.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 0,
          shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          leading: KIconButton(
            icon: KIcons.close,
            tooltip: l10n.pluginsWebClose,
            busy: _leaving,
            onPressed: () => unawaited(_leave()),
          ),
          title: WebAddressBar(
            url: url,
            secure:
                url.isScheme('https') &&
                state.error != WebErrorKind.certificate,
            editing: _editing,
            onEdit: _edit,
            onSubmit: _submit,
            onDone: _stopEditing,
          ),
          actions: [
            KIconButton(
              icon: state.loading ? KIcons.stopLoading : KIcons.refresh,
              tooltip: state.loading
                  ? l10n.pluginsWebStop
                  : l10n.pluginsWebReload,
              onPressed: _clearing
                  ? null
                  : () => unawaited(
                      state.loading ? _session.stop() : _session.reload(),
                    ),
            ),
          ],
        ),
        body: _body(context, state, url),
        bottomNavigationBar: _footer(context, state),
      ),
    );
  }

  Widget _body(BuildContext context, WebViewState state, Uri url) {
    final error = state.error;
    return Stack(
      fit: StackFit.expand,
      children: [
        // A page that has drawn nothing yet is white, as a browser's.
        const ColoredBox(color: Colors.white),
        ExcludeSemantics(
          excluding: error != null,
          child: PlatformWebView(session: _session),
        ),
        if (_clearing) const ColoredBox(color: Colors.white),
        if (error != null)
          WebErrorView(
            kind: error,
            host: url.host,
            offline:
                ref.read(networkCostProvider).current ==
                NetworkCostLevel.offline,
            onRetry: () => unawaited(_session.reload()),
            onOpenBrowser: () => unawaited(_openBrowser(url)),
          )
        else if (_covered)
          const ColoredBox(color: Colors.white),
        if (state.loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: state.progress / 100,
              minHeight: _progressHeight,
              semanticsLabel: AppLocalizations.of(context).pluginsWebLoading,
            ),
          ),
      ],
    );
  }

  Widget _footer(BuildContext context, WebViewState state) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: Border(top: BorderSide(color: scheme.outlineVariant)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _footerHeight,
          child: Row(
            children: [
              KIconButton(
                icon: KIcons.back,
                tooltip: l10n.pluginsWebBack,
                onPressed: state.canGoBack
                    ? () => unawaited(_session.goBack())
                    : null,
              ),
              KIconButton(
                icon: KIcons.home,
                tooltip: l10n.pluginsWebHome,
                onPressed: null,
              ),
              const Spacer(),
              OpenInAppButton(
                openerId: widget.installId,
                url: state.loading || state.error != null || state.processGone
                    ? null
                    : state.url,
                onPick: (exit) => unawaited(_leave(exit: exit)),
              ),
              KIconButton(
                icon: KIcons.moreVert,
                tooltip: l10n.pluginsWebMenu,
                onPressed: _clearing ? null : _openMenu,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
