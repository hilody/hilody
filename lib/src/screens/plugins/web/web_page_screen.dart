import 'dart:async';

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
import '../../../plugins/state/web_session_provider.dart';
import 'open_in_app_button.dart';
import 'web_address_bar.dart';
import 'web_error_view.dart';
import 'web_page_footer.dart';
import 'web_page_menu.dart';
import 'web_page_questions.dart';

final _log = Logger('plugins.web_page');

/// Opens the web page [url] of the plugin [installId] over the whole app.
/// When the user chose to open what is on screen inside the app, it is opened
/// once the page is gone.
Future<void> openPluginWebPage(
  BuildContext context, {
  required String installId,
  required Uri url,
}) async {
  final exit = await showKFullPage<WebPageExit>(
    context,
    fullscreenDialog: true,
    builder: (_) => PluginWebPageScreen(installId: installId, url: url),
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
  static const double _progressHeight = 3;

  late WebViewSession _session;

  /// The address last asked for, shown until a page is on screen.
  late Uri _opening;

  /// The address field's text while it is edited; null shows the host.
  TextEditingController? _editing;

  /// The page is closing: a second exit does nothing.
  var _leaving = false;

  late final _questions = WebPageQuestions(
    context,
    closing: () => !mounted || _leaving,
  );

  /// The page's committed address at the last change.
  Uri? _address;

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

  WebViewSession _newSession(Uri url) => WebViewSession(
    url: _opening = url,
    onDialog: _questions.ask,
    onDownload: (url) => unawaited(_offerDownload(url)),
  )..addListener(_onSession);

  Future<void> _offerDownload(Uri url) async {
    if (await _questions.download(url)) await _openBrowser(url);
  }

  void _onSession() {
    if (!mounted) return;
    final state = _session.state;
    if (state.processGone) {
      unawaited(_leave(toast: AppLocalizations.of(context).pluginsWebPageGone));
    }
    if (state.url != _address) {
      _address = state.url;
      _questions.allowDownloads();
    }
    setState(() {});
  }

  /// ⟳ or Retry of the user.
  void _reload() {
    _questions.allowDownloads();
    unawaited(_session.reload());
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
    return (state.error != null ? state.errorUrl : state.url) ?? _opening;
  }

  void _edit() {
    final url = _shown.toString();
    setState(
      () => _editing = TextEditingController.fromValue(
        TextEditingValue(
          text: url,
          // Ends at the start, so that a long address shows its start.
          selection: TextSelection(baseOffset: url.length, extentOffset: 0),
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
        _questions.allowDownloads();
        _opening = url;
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

  Future<void> _copy(Uri url) {
    final l10n = AppLocalizations.of(context);
    return copyText(
      context,
      url.toString(),
      done: l10n.pluginsWebLinkCopied,
      failed: l10n.libraryMenuCopyFailed,
    );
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
    // Every site is signed out: no plugin keeps its permission.
    unawaited(ref.read(webSessionProvider.notifier).revokeAll());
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
      _session = _newSession(url ?? _opening);
    });
  }

  void _openMenu() {
    final url = _shown;
    unawaited(
      showWebPageMenu(
        context,
        onOpenBrowser: () => unawaited(_openBrowser(url)),
        onCopy: () => unawaited(_copy(url)),
        onClear: () => unawaited(_clearData()),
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
            onEdit: _clearing ? null : _edit,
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
                  : state.loading
                  ? () => unawaited(_session.stop())
                  : _reload,
            ),
          ],
        ),
        body: _body(context, state, url),
        bottomNavigationBar: WebPageFooter(
          onBack: state.canGoBack ? () => unawaited(_session.goBack()) : null,
          openInApp: OpenInAppButton(
            openerId: widget.installId,
            url:
                state.loading ||
                    state.error != null ||
                    state.errorPage ||
                    state.processGone
                ? null
                : state.url,
            onPick: (exit) => unawaited(_leave(exit: exit)),
          ),
          onMenu: _clearing ? null : _openMenu,
        ),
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
          excluding: error != null || state.errorPage,
          child: PlatformWebView(session: _session),
        ),
        if (_clearing) const ColoredBox(color: Colors.white),
        if (error != null)
          WebErrorView(
            kind: error,
            host: webHostLabel(url),
            offline:
                ref.read(networkCostProvider).current ==
                NetworkCostLevel.offline,
            onRetry: _reload,
            onOpenBrowser: () => unawaited(_openBrowser(url)),
          )
        else if (state.errorPage)
          const ColoredBox(color: Colors.white),
        if (state.loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: KProgressBar(
              value: state.progress / 100,
              thickness: _progressHeight,
              semanticLabel: AppLocalizations.of(context).pluginsWebLoading,
            ),
          ),
      ],
    );
  }
}
