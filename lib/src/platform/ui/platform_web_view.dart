/// The in-app web page. Besides it only `data/web_session_cookies.dart`
/// imports the WebView package.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:logging/logging.dart';

// reuse-ok: ui-no-data: calls clearWebsiteData, a platform channel
import '../data/web_data_channel.dart';
// reuse-ok: ui-no-data: calls blockFullscreen, terminateRenderer (channel)
import '../data/web_view_channel.dart';
import '../domain/web_view.dart';

final _log = Logger('platform.web_view');

/// One web page from its opening to [close]. A [PlatformWebView] shows it.
///
/// Listeners hear every [state] change until [close]; the only notification
/// after it takes the view out of the tree.
class WebViewSession extends ChangeNotifier {
  WebViewSession({required Uri url, this.onDialog, this.onDownload})
    : _target = url,
      _state = const WebViewState(loading: true) {
    // Not an assert: a release build must not load it either. No URL in the
    // message, it can end up in a log.
    if (!isAllowedWebNavigation(url, mainFrame: true)) {
      throw ArgumentError.value(url.scheme, 'url', 'not an https address');
    }
  }

  /// Shows a dialog of the page; without it every dialog is cancelled.
  final Future<WebDialogAnswer> Function(WebDialog dialog)? onDialog;

  /// The page wanted to download this `https` address. The download itself is
  /// cancelled.
  final void Function(Uri url)? onDownload;

  static const _noAnswer = (confirmed: false, value: null);

  /// How the iOS package words WebKit's "frame load interrupted".
  static const _becameDownload = 'domain=WebKitErrorDomain, code=102,';

  /// Longest wait for the empty page when closing, and again for the render
  /// process of a stuck page to end.
  static const _blankLimit = Duration(seconds: 1);

  /// Longest wait for the removal of the data; past it, it counts as failed.
  static const _clearLimit = Duration(seconds: 10);

  /// The address the main frame was last asked to load.
  Uri _target;

  /// Whether the failed address has its error page on screen, and so in
  /// history.
  var _errorCommitted = false;

  /// [WebViewState.errorPage]; unlike [_errorCommitted] it outlives a retry.
  var _errorPage = false;

  /// Whether the load last asked for has failed. An error that only came back
  /// ([_endWithoutPage]) does not count: a page of that address is then real.
  var _loadFailed = false;

  /// The last failure no real page has replaced yet.
  ({WebErrorKind kind, Uri url})? _failure;

  /// Whether the engine has a page to go back to.
  var _historyBack = false;

  /// Whether the engine has a page to go forward to.
  var _historyForward = false;

  /// Host and port whose certificate was last refused.
  (String, int)? _rejected;

  /// Whether the load of [_target] has put a page on screen.
  var _committed = false;

  WebViewState _state;
  PlatformInAppWebViewWidget? _view;
  PlatformInAppWebViewController? _controller;
  final _closeSignal = Completer<void>();
  final _blank = Completer<void>();
  Future<void>? _closing;
  var _released = false;
  var _processDead = false;

  /// Whether the page is meant to be paused; a view made later takes it over.
  var _paused = false;

  /// ■ was the last word: nothing may start the load on its own.
  var _stopped = false;

  /// Whether Android has a WebView to create; unknown until asked.
  var _engineFound = false;
  var _askingEngine = false;

  WebViewState get state => _state;
  bool get closed => _closeSignal.isCompleted;

  Future<void> load(Uri url) async {
    if (closed || !isAllowedWebNavigation(url, mainFrame: true)) return;
    _newLoad(url);
    final controller = _controller;
    // Before the view exists: it takes the address over when it is created.
    if (controller == null) return;
    await _quiet(
      () => controller.loadUrl(urlRequest: URLRequest(url: _web(url))),
    );
  }

  bool get _errorPending => _state.errorUrl != null && !_errorCommitted;

  /// Going back inside one document loads nothing, so nothing here waits for
  /// a load.
  Future<void> goBack() async {
    if (closed || _state.error == WebErrorKind.unavailable) return;
    // A load that never got on screen is left by dropping its error. Over an
    // error page of the engine there is nothing to drop back to.
    final pending = _errorPending && !_errorPage;
    final shown = _state.url;
    if (pending && shown != null) {
      _target = shown;
      _committed = true;
    }
    _loadFailed = false;
    _emit(_state.copyWith(failure: () => null));
    if (pending) return;
    await _quiet(() async => _controller?.goBack());
  }

  /// Like [goBack], towards the pages left by going back.
  Future<void> goForward() async {
    if (closed || !_state.canGoForward) return;
    _loadFailed = false;
    _emit(_state.copyWith(failure: () => null));
    await _quiet(() async => _controller?.goForward());
  }

  Future<void> reload() async {
    if (closed) return;
    // The engine reloads the page on screen only.
    final shown = _state.url;
    final pending = _errorPending
        ? _state.errorUrl
        : (shown == null ? _target : null);
    if (pending != null) return load(pending);
    _newLoad(shown ?? _target);
    await _quiet(() async => _controller?.reload());
  }

  Future<void> stop() async {
    if (closed) return;
    _stopped = true;
    _endWithoutPage();
    await _quiet(() async => _controller?.stopLoading());
  }

  /// A load ended without a page. When that leaves no real page on screen, the
  /// error it was to replace comes back.
  void _endWithoutPage() {
    final failure = _failure;
    if (_state.error != null ||
        failure == null ||
        !(_errorPage || _state.url == null)) {
      _emit(_state.copyWith(loading: false));
      return;
    }
    // The error page on screen may be the one of an older address.
    _errorCommitted =
        _errorPage && (_state.url == null || _state.url == failure.url);
    _emit(_state.copyWith(loading: false, failure: () => failure));
  }

  /// Stops the page, leaves it for an empty one and destroys the view. A
  /// page too busy to leave has its render process ended (Android), so that the
  /// next page does not wait for it.
  Future<void> close() => _closing ??= _close();

  /// [close], then removes every site's cookies and stored data. Throws when
  /// the data could not be removed.
  Future<void> closeAndClearData() async {
    await close();
    await _clearWebData().timeout(_clearLimit);
  }

  Future<void> _close({bool viewGone = false}) async {
    _closeSignal.complete();
    final controller = _controller;
    if (controller != null && !viewGone && !_processDead) {
      Future<void> blank() async {
        await controller.stopLoading();
        await controller.loadUrl(
          urlRequest: URLRequest(url: WebUri('about:blank')),
        );
        await _blank.future;
      }

      // A page that never gets to the empty one keeps the render process
      // busy, and the next page would wait for it.
      Future<void> end() async {
        if (defaultTargetPlatform != TargetPlatform.android) return;
        if (!await terminateRenderer(controller.params.id as int)) return;
        // Reported while the view still has someone to hear it.
        await _blank.future.timeout(_blankLimit, onTimeout: () {});
      }

      await _quiet(() => blank().timeout(_blankLimit, onTimeout: end));
    }
    _released = true;
    _controller = null;
    // A view that is already leaving the tree must not rebuild its listeners.
    if (!viewGone) notifyListeners();
    await WidgetsBinding.instance.endOfFrame;
    _view?.dispose();
    _view = null;
  }

  void _viewRemoved() => _closing ??= _close(viewGone: true);

  /// iOS has no pause for a page and stops it with the app, except while the
  /// app plays in the background: then the page's sound must be held.
  Future<void> _setPaused(bool paused) async {
    if (closed || paused == _paused) return;
    _paused = paused;
    await _applyPaused(paused);
  }

  Future<void> _applyPaused(bool paused) async {
    await _quiet(() async {
      final controller = _controller;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await controller?.setAllMediaPlaybackSuspended(suspended: paused);
      } else if (paused) {
        await controller?.pause();
      } else {
        await controller?.resume();
      }
    });
  }

  Widget _build(BuildContext context) {
    if (_released || _state.error == WebErrorKind.unavailable) {
      return const SizedBox.shrink();
    }
    // Creating the view without a WebView fails out of reach, and the load
    // would never end.
    if (defaultTargetPlatform == TargetPlatform.android && !_engineFound) {
      unawaited(_findEngine());
      return const SizedBox.shrink();
    }
    return (_view ??= _createView()).build(context);
  }

  Future<void> _findEngine() async {
    if (_askingEngine) return;
    _askingEngine = true;
    var found = false;
    await _quiet(() async {
      final engine = PlatformInAppWebViewController.static();
      found = await engine.getCurrentWebViewPackage() != null;
    });
    _askingEngine = false;
    if (closed) return;
    _engineFound = found;
    if (found) {
      notifyListeners();
    } else {
      _fail(_target, WebErrorKind.unavailable);
    }
  }

  /// The view can be gone, or lack the call on this platform.
  Future<void> _quiet(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      // The error text can hold the address.
      _log.fine('web view call failed: ${e.runtimeType}');
    }
  }

  void _emit(WebViewState next) {
    if (closed) return;
    // An error of a load that never got on screen.
    final pending = next.errorUrl != null && !_errorCommitted && !_errorPage;
    _state = next.copyWith(
      errorPage: _errorPage,
      canGoForward: _historyForward && !pending,
      canGoBack: _historyBack || (pending && next.url != null),
    );
    notifyListeners();
  }

  void _newLoad(Uri url) {
    _target = url;
    _committed = false;
    _stopped = false;
    _rejected = null;
    _loadFailed = false;
    _emit(_state.copyWith(loading: true, progress: 0, failure: () => null));
  }

  void _fail(Uri url, WebErrorKind kind) {
    _errorCommitted = false;
    _loadFailed = true;
    final failure = _failure = (kind: kind, url: url);
    _emit(_state.copyWith(loading: false, failure: () => failure));
  }

  Future<void> _history(Uri url, {required bool committed}) async {
    final controller = _controller;
    if (closed || controller == null) return;
    final secure = url.isScheme('https');
    if (!secure && !committed) return;
    final shown = _state.url;
    var next = _state;
    if (!secure) {
      // A form posted to http is not asked about. What is on screen now is not
      // the old page, so its address must go.
      _committed = true;
      _errorCommitted = true;
      _errorPage = true;
      _failure = (kind: WebErrorKind.other, url: url);
      next = WebViewState(error: WebErrorKind.other, errorUrl: url);
    } else if (committed) {
      _committed = true;
      _target = url;
      _rejected = null;
      _errorCommitted = _loadFailed && url == _state.errorUrl;
      _errorPage = _errorCommitted;
      if (!_errorPage) _failure = null;
      next = next.copyWith(
        url: url,
        failure: _errorCommitted ? null : () => null,
      );
    } else if (shown != null && shown.origin == url.origin) {
      // pushState and hash changes commit nothing.
      next = next.copyWith(url: url);
    }
    _emit(next);
    var back = false;
    var forward = false;
    await _quiet(() async => back = await controller.canGoBack());
    await _quiet(() async => forward = await controller.canGoForward());
    _historyBack = back;
    _historyForward = forward;
    _emit(_state);
  }

  Future<WebDialogAnswer> _ask(
    WebDialogKind kind,
    WebUri? url,
    String? message, [
    String? defaultValue,
  ]) async {
    final ask = onDialog;
    if (closed || ask == null) return _noAnswer;
    // A `data:` or `srcdoc` frame has no host: name the page's.
    var from = _uri(url);
    if (from == null || from.host.isEmpty) from = _state.url;
    final dialog = WebDialog(
      kind: kind,
      host: from == null ? '' : webHostLabel(from),
      message: message ?? '',
      defaultValue: defaultValue,
    );
    try {
      return await Future.any([
        ask(dialog),
        // The page waits for the answer: closing must not leave it blocked.
        _closeSignal.future.then((_) => _noAnswer),
      ]);
    } catch (e, stack) {
      _log.warning('web dialog failed', e, stack);
      return _noAnswer;
    }
  }

  /// Takes the new view over and starts the load. Android first has to keep
  /// the page out of full screen, where it covers the address bar and could
  /// draw its own: a view that cannot be kept out loads nothing.
  Future<void> _attach(PlatformInAppWebViewController controller) async {
    if (closed) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await blockFullscreen(controller.params.id as int);
      } catch (e) {
        _log.warning('web view not usable: ${e.runtimeType}');
        if (!closed) _fail(_target, WebErrorKind.unavailable);
        return;
      }
      if (closed) return;
    }
    _controller = controller;
    if (_paused) await _applyPaused(true);
    if (!_stopped) await load(_target);
  }

  NavigationActionPolicy _policy(NavigationAction action) {
    try {
      final url = _uri(action.request.url);
      if (url == null) return NavigationActionPolicy.CANCEL;
      // iOS asks also for the loads of this class.
      if (closed) {
        return url.toString() == 'about:blank'
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      }
      final mainFrame = action.isForMainFrame;
      if (!isAllowedWebNavigation(url, mainFrame: mainFrame)) {
        // A load sent to another scheme never commits: stop waiting for it.
        if (mainFrame && !_committed) _endWithoutPage();
        return NavigationActionPolicy.CANCEL;
      }
      if (mainFrame) {
        _target = url;
        _committed = false;
        _stopped = false;
      }
      return NavigationActionPolicy.ALLOW;
    } catch (e) {
      // The package lets the page go when the callback throws. No URL in logs.
      _log.warning('web navigation check failed: ${e.runtimeType}');
      return NavigationActionPolicy.CANCEL;
    }
  }

  PlatformInAppWebViewWidget _createView() {
    // Elsewhere a certificate question also comes for valid certificates.
    final android = defaultTargetPlatform == TargetPlatform.android;
    return PlatformInAppWebViewWidget(
      PlatformInAppWebViewWidgetCreationParams(
        initialSettings: InAppWebViewSettings(
          // Drawn through a texture: a dragged page then moves far more
          // smoothly on a real phone.
          useHybridComposition: false,
          javaScriptEnabled: true,
          domStorageEnabled: true,
          javaScriptBridgeEnabled: false,
          useShouldOverrideUrlLoading: true,
          regexToAllowSyncUrlLoading: r'^https://.*',
          // Android ignores the answer for a sub-frame: the rule is here.
          regexToCancelSubFramesLoading: r'^(?!(?:https|data|blob|about):).*',
          supportMultipleWindows: false,
          javaScriptCanOpenWindowsAutomatically: false,
          allowFileAccess: false,
          allowContentAccess: false,
          mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
          isInspectable: false,
          safeBrowsingEnabled: true,
          geolocationEnabled: false,
          mediaPlaybackRequiresUserGesture: true,
          thirdPartyCookiesEnabled: false,
          useOnDownloadStart: true,
          useOnShowFileChooser: true,
          useOnRenderProcessGone: true,
          // Android has no such setting: see [_attach].
          isElementFullscreenEnabled: false,
        ),
        // No initial request: the engine would load before [_attach].
        onWebViewCreated: (created) =>
            unawaited(_attach(created as PlatformInAppWebViewController)),
        shouldOverrideUrlLoading: (_, action) async => _policy(action),
        onLoadStart: (_, value) {
          final url = _uri(value);
          if (closed || url == null || !url.isScheme('https')) return;
          _target = url;
          _committed = false;
          _emit(
            _state.copyWith(
              loading: true,
              progress: 0,
              failure: url == _state.errorUrl ? null : () => null,
              title: () => null,
            ),
          );
        },
        onLoadStop: (_, value) {
          if (closed) {
            if ('$value' == 'about:blank' && !_blank.isCompleted) {
              _blank.complete();
            }
            return;
          }
          // A refused certificate reports no error, only the end of a page
          // that is not the one on screen.
          final url = _uri(value);
          if (url != null &&
              (url.host, url.port) == _rejected &&
              url != _state.url) {
            _fail(url, WebErrorKind.certificate);
            return;
          }
          _emit(_state.copyWith(loading: false));
        },
        onTitleChanged: (_, title) {
          if (!closed) _emit(_state.copyWith(title: () => title));
        },
        // A link tapped in the page reports only progress until it commits.
        // 100 also ends the loads that stop without any other call.
        onProgressChanged: (_, progress) {
          final done = progress >= 100;
          // What was stopped has ended: later progress is a new load.
          if (done) _stopped = false;
          final busy = !_stopped && _state.error == null;
          _emit(
            _state.copyWith(
              progress: progress,
              loading: done ? false : (busy ? true : null),
            ),
          );
        },
        onPageCommitVisible: (_, value) {
          final url = _uri(value);
          if (url != null) unawaited(_history(url, committed: true));
        },
        onUpdateVisitedHistory: (_, value, _) {
          final url = _uri(value);
          if (url != null) unawaited(_history(url, committed: false));
        },
        onReceivedError: (_, request, error) {
          final url = _uri(request.url);
          // A cancelled non-https navigation is not a failed page.
          if (closed ||
              request.isForMainFrame == false ||
              url == null ||
              !url.isScheme('https')) {
            return;
          }
          // iOS: the load became a download, which is asked about by itself.
          if (error.description.contains(_becameDownload)) {
            _endWithoutPage();
            return;
          }
          // Android calls it a failed host lookup.
          final offline = error.description.contains(
            'ERR_INTERNET_DISCONNECTED',
          );
          final kind = offline ? WebErrorKind.offline : _errorKind(error.type);
          if (kind != null) _fail(url, kind);
        },
        // Asked instead of loading when ⟳ would send a form again. It is not
        // sent, and no other call ends the wait.
        onFormResubmission: (_, _) async {
          _committed = true;
          _endWithoutPage();
          return FormResubmissionAction.DONT_RESEND;
        },
        onReceivedServerTrustAuthRequest: !android
            ? null
            : (_, challenge) async {
                // Always cancelled. Only the page itself changes the screen,
                // not a picture from another host.
                if (!closed) {
                  final space = challenge.protectionSpace;
                  // No port, or -1, stands for the one of https.
                  final port = space.port ?? 0;
                  final refused = (space.host, port > 0 ? port : 443);
                  _rejected = refused;
                  if (!_committed && refused == (_target.host, _target.port)) {
                    _fail(_target, WebErrorKind.certificate);
                  }
                }
                return ServerTrustAuthResponse(
                  action: ServerTrustAuthResponseAction.CANCEL,
                );
              },
        onDownloadStarting: (_, request) async {
          final url = _uri(request.url);
          if (!closed && url != null && url.isScheme('https')) {
            onDownload?.call(url);
          }
          _endWithoutPage();
          return DownloadStartResponse(
            handled: true,
            action: DownloadStartResponseAction.CANCEL,
          );
        },
        // Without "handled" the package opens its own file picker.
        onShowFileChooser: (_, _) async =>
            ShowFileChooserResponse(handledByClient: true),
        onJsAlert: (_, request) async {
          await _ask(WebDialogKind.alert, request.url, request.message);
          return JsAlertResponse(handledByClient: true);
        },
        onJsConfirm: (_, request) async {
          final answer = await _ask(
            WebDialogKind.confirm,
            request.url,
            request.message,
          );
          return JsConfirmResponse(
            handledByClient: true,
            action: answer.confirmed
                ? JsConfirmResponseAction.CONFIRM
                : JsConfirmResponseAction.CANCEL,
          );
        },
        onJsPrompt: (_, request) async {
          final answer = await _ask(
            WebDialogKind.prompt,
            request.url,
            request.message,
            request.defaultValue,
          );
          return JsPromptResponse(
            handledByClient: true,
            value: answer.value,
            action: answer.confirmed
                ? JsPromptResponseAction.CONFIRM
                : JsPromptResponseAction.CANCEL,
          );
        },
        // Leaving is never held back by the page.
        onJsBeforeUnload: (_, _) async => JsBeforeUnloadResponse(
          handledByClient: true,
          action: JsBeforeUnloadResponseAction.CONFIRM,
        ),
        onPermissionRequest: (_, request) async => PermissionResponse(
          resources: request.resources,
          action: PermissionResponseAction.DENY,
        ),
        onGeolocationPermissionsShowPrompt: (_, origin) async =>
            GeolocationPermissionShowPromptResponse(
              origin: origin,
              allow: false,
              retain: false,
            ),
        onRenderProcessGone: (_, _) => _processGone(),
        onWebContentProcessDidTerminate: (_) => _processGone(),
      ),
    );
  }

  void _processGone() {
    _processDead = true;
    if (!_blank.isCompleted) _blank.complete();
    _emit(_state.copyWith(processGone: true, loading: false));
  }
}

/// Shows the page of [session] and pauses it while [paused] or while the app is
/// in the background. Call [WebViewSession.close] and wait for it before removing
/// this widget.
class PlatformWebView extends StatefulWidget {
  const PlatformWebView({
    super.key,
    required this.session,
    this.paused = false,
  });

  final WebViewSession session;
  final bool paused;

  @override
  State<PlatformWebView> createState() => _PlatformWebViewState();
}

class _PlatformWebViewState extends State<PlatformWebView> {
  late final AppLifecycleListener _lifecycle;
  var _background = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () => _setBackground(true),
      onResume: () => _setBackground(false),
    );
    _sync();
  }

  void _setBackground(bool background) {
    _background = background;
    _sync();
  }

  /// The page runs again only once neither reason to pause it is left.
  void _sync() =>
      unawaited(widget.session._setPaused(widget.paused || _background));

  @override
  void didUpdateWidget(PlatformWebView old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) old.session._viewRemoved();
    _sync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.session._viewRemoved();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // A new session gets a new native view.
    key: ObjectKey(widget.session),
    listenable: widget.session,
    builder: (context, _) => widget.session._build(context),
  );
}

/// Removes every site's cookies and stored data. The platform side does all of
/// it at once; where it cannot, the package removes what it can reach.
Future<void> _clearWebData() async {
  if (await clearWebsiteData()) return;
  // False here only means there was no cookie.
  await PlatformCookieManager(const PlatformCookieManagerCreationParams())
      .deleteAllCookies();
  await PlatformWebStorageManager(
    const PlatformWebStorageManagerCreationParams(),
  ).deleteAllData();
  await PlatformInAppWebViewController.static().clearAllCache();
}

WebUri _web(Uri url) => WebUri(url.toString());

Uri? _uri(WebUri? url) => url == null ? null : Uri.tryParse(url.toString());

WebErrorKind? _errorKind(WebResourceErrorType type) {
  if (type == WebResourceErrorType.CANCELLED) return null;
  if (type == WebResourceErrorType.HOST_LOOKUP) return WebErrorKind.hostLookup;
  if (type == WebResourceErrorType.TIMEOUT) return WebErrorKind.timeout;
  if (type == WebResourceErrorType.NOT_CONNECTED_TO_INTERNET) {
    return WebErrorKind.offline;
  }
  if ([
    WebResourceErrorType.CANNOT_CONNECT_TO_HOST,
    WebResourceErrorType.NETWORK_CONNECTION_LOST,
    WebResourceErrorType.CONNECTION_ABORTED,
    WebResourceErrorType.RESET,
    WebResourceErrorType.IO,
  ].contains(type)) {
    return WebErrorKind.connection;
  }
  if ([
    WebResourceErrorType.FAILED_SSL_HANDSHAKE,
    WebResourceErrorType.SECURE_CONNECTION_FAILED,
    WebResourceErrorType.SERVER_CERTIFICATE_HAS_BAD_DATE,
    WebResourceErrorType.SERVER_CERTIFICATE_UNTRUSTED,
    WebResourceErrorType.SERVER_CERTIFICATE_HAS_UNKNOWN_ROOT,
    WebResourceErrorType.SERVER_CERTIFICATE_NOT_YET_VALID,
  ].contains(type)) {
    return WebErrorKind.certificate;
  }
  return WebErrorKind.other;
}
