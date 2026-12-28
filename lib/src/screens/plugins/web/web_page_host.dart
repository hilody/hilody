import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../library/ui/router_top_location.dart';
import '../../../online/ui/search/open_results.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/domain/web_view.dart';
import '../../../platform/state/link_opener_provider.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../platform/state/web_view_provider.dart';
import '../../../platform/ui/platform_web_view.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/web_session_provider.dart';
import 'open_in_app_button.dart';
import 'web_address_bar.dart';
import 'web_error_view.dart';
import 'web_page_fold.dart';
import 'web_page_menu.dart';
import 'web_page_pill.dart';
import 'web_page_questions.dart';
import 'web_page_strip.dart';

part 'web_page_screen.dart';

final _log = Logger('plugins.web_page');

/// Opens the web page [url] of the plugin [installId] over the whole app.
Future<void> openPluginWebPage(
  BuildContext context, {
  required String installId,
  required Uri url,
}) => WebPageHost.of(context).open(installId, url);

/// What the one web page is, for whoever draws something for it: [detail] is
/// its host, null when [name] says it, and a [dead] page loads again when
/// opened.
typedef WebPageItem = ({
  String installId,
  String name,
  String? detail,
  bool dead,
  bool minimised,
});

/// Holds the one web page of the app and lays it over [child]. Every way out
/// waits for the page to be closed before it leaves the tree.
class WebPageHost extends ConsumerStatefulWidget {
  const WebPageHost({
    super.key,
    this.canMinimise = false,
    this.onChanged,
    required this.child,
  });

  /// Whether [child] places a `KMorphStrip`: the page can then shrink into it
  /// and live on behind the app. Without it a pull down closes the page.
  final bool canMinimise;

  /// Told at once when the page changes; null once there is none, or it has
  /// started to close. Never told while this widget builds.
  final ValueChanged<WebPageItem?>? onChanged;
  final Widget child;

  static WebPageHostState of(BuildContext context) => maybeOf(context)!;

  static WebPageHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<WebPageHostState>();

  @override
  ConsumerState<WebPageHost> createState() => WebPageHostState();
}

class WebPageHostState extends ConsumerState<WebPageHost> {
  /// Longest wait for the page to slide away. A sheet under an opaque route
  /// has no ticker and would never finish.
  static const _slideLimit = Duration(seconds: 1);

  final _sheet = GlobalKey<KMorphSheetState>();
  GoRouter? _router;
  late final AppLifecycleListener _lifecycle;

  /// Null while there is no page.
  WebViewSession? _session;
  var _installId = '';
  late WebPageQuestions _questions;

  /// The router's location the page was opened over.
  Uri? _location;

  /// The address last asked for, shown until a page is on screen.
  late Uri _opening;

  /// The address field's text while it is edited; null shows the host.
  TextEditingController? _editing;
  final _addressFocus = FocusNode();

  /// Whether the bars are folded away, the user having scrolled down.
  final _folded = ValueNotifier(false);

  /// Whether the session was loading at its last change.
  var _wasLoading = false;

  /// The page is closing: a second exit does nothing.
  Completer<void>? _leaving;

  /// The page's committed address at the last change.
  Uri? _address;

  /// The old page is going (another address, or the site data is being
  /// removed); the address the next one opens.
  Uri? _next;

  /// The ends of old pages, data removal included; the next one waits.
  final _ends = SerialChain();

  /// Where the sheet is; [KMorphPhase.moving] also before it has said so.
  var _phase = KMorphPhase.moving;

  /// The page whose render process died while minimised: the strip stays and a
  /// new session loads it once it is opened.
  ({Uri url, String? title})? _dead;

  /// What [WebPageHost.onChanged] was last told.
  WebPageItem? _reported;

  /// A new page is sliding up for the first time: it may already ask.
  var _arriving = false;

  bool get _hasPage => _session != null || _dead != null;
  bool get _minimised => _phase == KMorphPhase.strip;

  /// Counts what was asked of the page: a newer one wins.
  var _run = 0;

  @override
  void initState() {
    super.initState();
    // The activity is gone, on any layout; the engine can outlive it
    // (playback), the page's view cannot. A screen turned off only pauses.
    _lifecycle = AppLifecycleListener(onDetach: () => unawaited(_leave()));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (identical(router, _router)) return;
    _router?.routerDelegate.removeListener(_onRoute);
    _router = router?..routerDelegate.addListener(_onRoute);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _router?.routerDelegate.removeListener(_onRoute);
    _session?.removeListener(_onSession);
    _editing?.dispose();
    _addressFocus.dispose();
    _folded.dispose();
    super.dispose();
  }

  /// A page opened or switched to behind this one: this one goes, or the new
  /// page would be out of sight. After the current work: a route change can
  /// arrive while the tree builds.
  void _onRoute() => scheduleMicrotask(() {
    if (!mounted || !_hasPage || _minimised) return;
    final location = routerTopLocation(context);
    if (location == _location) return;
    if (!widget.canMinimise) {
      unawaited(_leave());
      return;
    }
    _location = location;
    _minimise();
  });

  /// Shrinks the page into the strip.
  void _minimise() {
    if (_leaving != null || _minimised) return;
    _arriving = false;
    _stopEditing();
    // The keyboard of the page would stay over the app.
    unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
    _popOwnRoutes();
    _sheet.currentState!.minimize();
  }

  /// Opens a minimised page again; one that is closing stays closed.
  void expand() {
    if (_minimised && _leaving == null) _sheet.currentState!.expand();
  }

  /// Closes the page and waits until its view is gone.
  Future<void> close() async {
    await _leave();
    await _leaving?.future;
    await _ends.whenSettled();
  }

  /// Shows [url] for the plugin [installId]. A page already open is closed
  /// first; one that is leaving is waited for.
  Future<void> open(String installId, Uri url) async {
    // The user may move on while an old page ends: nothing opens then.
    final from = routerTopLocation(context);
    while (_leaving != null) {
      await _leaving!.future;
    }
    if (!mounted || routerTopLocation(context) != from) return;
    final run = ++_run;
    // Read early, so that the level is known when a load fails.
    ref.read(networkCostProvider);
    _installId = installId;
    _location = from;
    _questions = WebPageQuestions(
      context,
      // A page that is not on screen asks nothing: refused at once.
      closing: () =>
          !mounted ||
          _leaving != null ||
          _phase != KMorphPhase.full && !_arriving,
    );
    if (_hasPage) {
      final old = _session?..removeListener(_onSession);
      // Over a minimised page the routes are the user's own.
      if (!_minimised) _popOwnRoutes();
      setState(() => _next = url);
      _report();
      if (old != null) unawaited(_ends.run(old.close));
    }
    await _ends.whenSettled();
    if (!mounted || run != _run) return;
    if (!_hasPage && routerTopLocation(context) != from) return;
    setState(() {
      _next = null;
      _dead = null;
      _address = null;
      _arriving = _phase != KMorphPhase.full;
      _session = _newSession(url);
    });
    _report();
    if (_minimised) _sheet.currentState!.expand();
  }

  void _onPhase(KMorphPhase phase) {
    setState(() {
      // Opening from the strip, over wherever the user has gone since.
      if (_minimised && phase != KMorphPhase.closed) {
        _folded.value = false;
        _location = routerTopLocation(context);
        final dead = _dead;
        if (dead != null && _next == null) {
          _dead = null;
          _address = null;
          _session = _newSession(dead.url);
        }
      }
      _phase = phase;
      if (phase != KMorphPhase.moving) _arriving = false;
      // The page may have signed in or out; the app is in sight again.
      if (phase == KMorphPhase.strip) ref.invalidate(siteCookiesProvider);
    });
    _report();
  }

  WebViewSession _newSession(Uri url) {
    _folded.value = false;
    _wasLoading = true;
    return WebViewSession(
      url: _opening = url,
      onDialog: _questions.ask,
      onDownload: (url) => unawaited(_offerDownload(url)),
    )..addListener(_onSession);
  }

  /// Dialogs, sheets and menus the page opened over the app. A pull page (the
  /// chat, the lyrics) is a popup route too, but never one of the web page.
  void _popOwnRoutes() => Navigator.of(
    context,
    rootNavigator: true,
  ).popUntil((r) => r is! PopupRoute || r is KPullPageRoute);

  Future<void> _offerDownload(Uri url) async {
    if (await _questions.download(url)) await _openBrowser(url);
  }

  void _onSession() {
    if (!mounted || _session == null) return;
    final state = _session!.state;
    if (state.processGone) {
      if (_minimised) return _drop();
      unawaited(_leave(toast: AppLocalizations.of(context).pluginsWebPageGone));
    }
    // A new load and an error both need the bars.
    if (state.loading && !_wasLoading ||
        state.error != null ||
        state.errorPage) {
      _folded.value = false;
    }
    _wasLoading = state.loading;
    if (state.url != _address) {
      _address = state.url;
      _questions.allowDownloads();
    }
    setState(() {});
    _report();
  }

  /// Ends the session of a minimised page that died, keeping what the strip
  /// shows and where to load it again.
  void _drop() {
    final session = _session!..removeListener(_onSession);
    setState(
      () => _dead = (
        url: session.state.url ?? _opening,
        title: session.state.title,
      ),
    );
    _report();
    unawaited(
      _ends.run(() async {
        await session.close();
        // Not sooner: the view has to leave before its widget does.
        if (mounted && identical(_session, session)) {
          setState(() => _session = null);
        }
      }),
    );
  }

  /// Reload or Retry of the user.
  void _reload() {
    _questions.allowDownloads();
    unawaited(_session!.reload());
  }

  /// The only way out. The page slides away, is closed, and only then leaves
  /// the tree.
  Future<void> _leave({WebPageExit? exit, String? toast}) async {
    final session = _session;
    if (_leaving != null || !_hasPage) return;
    final leaving = _leaving = Completer<void>();
    _run++;
    final messenger = ScaffoldMessenger.of(context);
    try {
      _report();
      setState(() {});
      if (!_minimised) _popOwnRoutes();
      // Closed only once out of sight: closing turns the page white.
      await _sheet.currentState!.close().timeout(_slideLimit, onTimeout: () {});
      await session?.close();
      if (mounted) {
        session?.removeListener(_onSession);
        // The page may have signed in or out.
        ref.invalidate(siteCookiesProvider);
        _stopEditing();
        setState(() {
          _session = null;
          _dead = null;
          _next = null;
          _phase = KMorphPhase.moving;
        });
        // The sheet has to see the page go before the next one is handed over.
        await WidgetsBinding.instance.endOfFrame;
      }
    } finally {
      // Else every later open would wait for this one for good.
      _leaving = null;
      leaving.complete();
    }
    if (!mounted) return;
    if (toast != null) showAppSnackBarOn(messenger, toast);
    if (exit != null) openOnlineLink(context, exit.installId, exit.url);
  }

  /// 🧩: what was picked opens behind the page, which shrinks to show it.
  void _pick(WebPageExit exit) {
    if (!widget.canMinimise) {
      unawaited(_leave(exit: exit));
      return;
    }
    openOnlineLink(context, exit.installId, exit.url);
    _minimise();
  }

  /// A pull on the top bar; released far or fast enough, it closes the page.
  KPullDrag _startDrag() {
    if (_editing != null || _leaving != null) return KPullDrag.dead;
    // The keyboard of the page would stay over the app.
    unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
    return _sheet.currentState!.startDrag();
  }

  /// Whether a swipe on the page may fold the bars now.
  /// An error or a blank page covers the page, but a finger already down on it
  /// still reports its moves.
  bool _canFold() {
    final state = _session?.state;
    return state != null &&
        state.error == null &&
        !state.errorPage &&
        _editing == null &&
        _next == null &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        !MediaQuery.accessibleNavigationOf(context);
  }

  /// Back: stop editing, then the page before, then out.
  void _back() {
    if (_leaving != null) return;
    if (_next != null) {
      unawaited(_leave());
    } else if (_editing != null) {
      _stopEditing();
    } else if (_session!.state.canGoBack) {
      unawaited(_session!.goBack());
    } else {
      unawaited(_leave());
    }
  }

  Future<bool> _onBack() async {
    // A dialog, sheet or menu above the app closes first.
    if (!mounted ||
        !_hasPage ||
        _minimised ||
        _phase == KMorphPhase.closed ||
        ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    _back();
    return true;
  }

  /// The address on screen: of the error when there is one, else the committed
  /// page, else the one being opened.
  Uri get _shown {
    if (_next case final next?) return next;
    final state = _session!.state;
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
    // Not autofocus: it does nothing while the WebView or a button holds the
    // focus. Asked before the field is built, it lands once it is.
    _addressFocus.requestFocus();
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
        unawaited(_session!.load(url));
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

  Future<void> _share(Uri url) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    if (!await ref.read(linkOpenerProvider).share(url)) {
      showAppSnackBarOn(messenger, l10n.pluginsWebShareFailed);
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
    final asked = _run;
    final confirmed = await confirmAction(
      context,
      title: l10n.pluginsWebClearTitle,
      message: l10n.pluginsWebClearBody,
      confirmLabel: l10n.pluginsWebClearConfirm,
      destructive: true,
    );
    if (!confirmed || !mounted || asked != _run) return;
    // Every site is signed out: no plugin keeps its permission.
    unawaited(ref.read(webSessionProvider.notifier).revokeAll());
    final old = _session!..removeListener(_onSession);
    final url = old.state.url ?? _opening;
    final run = ++_run;
    setState(() => _next = url);
    _report();
    var cleared = true;
    try {
      await _ends.run(old.closeAndClearData);
    } catch (e) {
      // The error text can hold an address.
      _log.warning('website data not cleared: ${e.runtimeType}');
      cleared = false;
    }
    // Also when the page was closed or minimised meanwhile.
    if (mounted) ref.invalidate(siteCookiesProvider);
    showAppSnackBarOn(
      messenger,
      cleared ? l10n.pluginsWebCleared : l10n.pluginsWebClearFailed,
    );
    if (!mounted || run != _run) return;
    setState(() {
      _next = null;
      _session = _newSession(url);
    });
    _report();
  }

  void _openMenu() {
    final url = _shown;
    unawaited(
      showWebPageMenu(
        context,
        loading: _session!.state.loading,
        onReload: _reload,
        onStop: () => unawaited(_session?.stop()),
        onCopy: () => unawaited(_copy(url)),
        onClear: () => unawaited(_clearData()),
        onMinimise: widget.canMinimise ? _minimise : null,
      ),
    );
  }

  /// The page's name and host, or those of the page that died. Only while
  /// there is a page.
  WebPageItem _item() {
    final dead = _dead;
    final reload = dead != null && _next == null;
    final url = reload ? dead.url : _shown;
    final state = _session?.state;
    final own = dead != null
        ? dead.title
        // An error page of the engine names itself.
        : state!.error != null || state.errorPage || _next != null
        ? null
        : state.title;
    final host = webHostLabel(url);
    final name = own == null || own.trim().isEmpty ? host : own.trim();
    return (
      installId: _installId,
      name: name,
      detail: host == name ? null : host,
      dead: reload,
      minimised: _minimised,
    );
  }

  /// Tells the owner of a change, at once: what it draws for the page must be
  /// there as the page lands, not a frame later.
  void _report() {
    final item = _hasPage && _leaving == null ? _item() : null;
    if (item == _reported) return;
    widget.onChanged?.call(_reported = item);
  }

  /// The minimised page: its name, and its host or the way back to a page
  /// that died.
  ({Widget widget, String label}) _strip(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final page = _item();
    final title = page.name;
    final detail = page.dead ? l10n.pluginsWebTapReload : page.detail;
    return (
      widget: WebPageStrip(
        installId: page.installId,
        title: title,
        detail: detail,
        detailIsHost: !page.dead,
        onClose: () => unawaited(_leave()),
      ),
      label: detail == null
          ? l10n.pluginsWebStripLabelNameOnly(title)
          : l10n.pluginsWebStripLabel(title, detail),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The plugin was removed while its page was open.
    if (_hasPage) {
      ref.listen(installedPluginsProvider, (_, next) {
        final rows = next.value;
        if (rows != null && !rows.any((r) => r.installId == _installId)) {
          unawaited(_leave());
        }
      });
    }
    final strip = widget.canMinimise && _hasPage ? _strip(context) : null;
    // The floating player makes way for the page, not for its strip.
    return KFloatingCover(
      active: _hasPage && !_minimised && _phase != KMorphPhase.closed,
      // Lets Android know that the app takes Back while a page is open.
      child: PopScope(
        canPop: !_hasPage || _minimised,
        child: KMorphSheet(
          key: _sheet,
          behind: widget.child,
          onPhase: _onPhase,
          page: _hasPage ? WebPageView._(this) : null,
          strip: strip?.widget,
          stripLabel: strip?.label,
          onClosing: () => unawaited(_leave()),
        ),
      ),
    );
  }
}
