import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/web_view.dart';
import 'package:hilody/src/platform/state/web_view_provider.dart';
import 'package:hilody/src/platform/ui/platform_web_view.dart';

import '../support/fake_web_view.dart';

const _home = 'https://a.test/';

class _ThrowingAction extends NavigationAction {
  _ThrowingAction()
    : super(request: URLRequest(url: WebUri(_home)), isForMainFrame: true);

  @override
  URLRequest get request => throw StateError('broken');
}

NavigationAction _action(String? url, {bool mainFrame = true}) =>
    NavigationAction(
      request: URLRequest(url: url == null ? null : WebUri(url)),
      isForMainFrame: mainFrame,
    );

void main() {
  late FakeWebViewPlatform platform;
  late List<WebDialog> dialogs;
  late List<Uri> downloads;
  Future<WebDialogAnswer> Function(WebDialog)? answer;

  setUp(() {
    platform = FakeWebViewPlatform.install();
    dialogs = [];
    downloads = [];
    answer = null;
  });

  Future<WebViewSession> open(WidgetTester tester) async {
    final session = WebViewSession(
      url: Uri.parse(_home),
      onDialog: (dialog) {
        dialogs.add(dialog);
        return answer?.call(dialog) ??
            Future.value((confirmed: true, value: 'typed'));
      },
      onDownload: downloads.add,
    );
    await tester.pumpWidget(PlatformWebView(session: session));
    await tester.pump();
    platform.views.last.create();
    await tester.pump();
    // Each test reads what happens from here on.
    platform.log.clear();
    return session;
  }

  /// Like [open] up to the new view: nothing has taken it over yet.
  Future<WebViewSession> pending(WidgetTester tester) async {
    final session = WebViewSession(url: Uri.parse(_home));
    await tester.pumpWidget(PlatformWebView(session: session));
    await tester.pump();
    return session;
  }

  /// The view is destroyed after a frame, so the frames must be pumped while
  /// [work] runs.
  Future<void> settle(WidgetTester tester, Future<void> work) async {
    var done = false;
    final result = work.whenComplete(() => done = true);
    for (var frame = 0; frame < 5 && !done; frame++) {
      await tester.pump();
    }
    expect(done, isTrue);
    await result;
  }

  Future<void> close(WidgetTester tester, WebViewSession session) async {
    await settle(tester, session.close());
  }

  /// The app goes to the background and comes back.
  void background(WidgetTester tester) => [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);

  PlatformInAppWebViewWidgetCreationParams params() =>
      platform.views.last.params;
  FakeWebController controller() => platform.views.last.controller;

  void commit(String url) =>
      params().onPageCommitVisible!(controller(), WebUri(url));

  void fail(String url, {WebResourceErrorType? type, bool mainFrame = true}) =>
      params().onReceivedError!(
        controller(),
        WebResourceRequest(url: WebUri(url), isForMainFrame: mainFrame),
        WebResourceError(
          type: type ?? WebResourceErrorType.HOST_LOOKUP,
          description: '',
        ),
      );

  testWidgets('the view is created with the restricted settings', (
    tester,
  ) async {
    await open(tester);
    final settings = params().initialSettings!;
    expect(params().initialUrlRequest, isNull);
    expect(settings.javaScriptBridgeEnabled, isFalse);
    expect(settings.useShouldOverrideUrlLoading, isTrue);
    expect(settings.regexToAllowSyncUrlLoading, r'^https://.*');
    final blocked = RegExp(settings.regexToCancelSubFramesLoading!);
    for (final url in ['http://x', 'intent://x', 'file:///x', 'market://x']) {
      expect(blocked.hasMatch(url), isTrue, reason: url);
    }
    for (final url in ['https://x', 'data:,x', 'blob:x', 'about:blank']) {
      expect(blocked.hasMatch(url), isFalse, reason: url);
    }
    expect(settings.supportMultipleWindows, isFalse);
    expect(settings.javaScriptCanOpenWindowsAutomatically, isFalse);
    expect(settings.allowFileAccess, isFalse);
    expect(settings.allowContentAccess, isFalse);
    expect(
      settings.mixedContentMode,
      MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
    );
    expect(settings.isInspectable, isFalse);
    expect(settings.safeBrowsingEnabled, isTrue);
    expect(settings.geolocationEnabled, isFalse);
    expect(settings.mediaPlaybackRequiresUserGesture, isTrue);
    expect(settings.thirdPartyCookiesEnabled, isFalse);
    expect(settings.useOnDownloadStart, isTrue);
    expect(settings.useOnShowFileChooser, isTrue);
    expect(settings.useOnRenderProcessGone, isTrue);
    expect(settings.isElementFullscreenEnabled, isFalse);
    expect(params().onCreateWindow, isNull);
  });

  testWidgets('navigation is cancelled unless the rules allow it', (
    tester,
  ) async {
    await open(tester);
    Future<NavigationActionPolicy?> policy(NavigationAction action) async =>
        params().shouldOverrideUrlLoading!(controller(), action);

    expect(
      await policy(_action('https://b.test/')),
      NavigationActionPolicy.ALLOW,
    );
    expect(
      await policy(_action('http://b.test/')),
      NavigationActionPolicy.CANCEL,
    );
    expect(await policy(_action('data:,x')), NavigationActionPolicy.CANCEL);
    expect(
      await policy(_action('data:,x', mainFrame: false)),
      NavigationActionPolicy.ALLOW,
    );
    expect(await policy(_action(null)), NavigationActionPolicy.CANCEL);
    expect(await policy(_ThrowingAction()), NavigationActionPolicy.CANCEL);
  });

  testWidgets('file choice, download and permissions are refused', (
    tester,
  ) async {
    await open(tester);
    final files = await params().onShowFileChooser!(
      controller(),
      ShowFileChooserRequest(
        acceptTypes: const [],
        isCaptureEnabled: false,
        mode: ShowFileChooserRequestMode.OPEN,
      ),
    );
    expect(files!.handledByClient, isTrue);
    expect(files.filePaths, isNull);

    final download = await params().onDownloadStarting!(
      controller(),
      DownloadStartRequest(url: WebUri('https://a.test/f'), contentLength: 1),
    );
    expect(download!.action, DownloadStartResponseAction.CANCEL);
    expect(download.handled, isTrue);
    expect(downloads, [Uri.parse('https://a.test/f')]);

    final permission = await params().onPermissionRequest!(
      controller(),
      PermissionRequest(
        origin: WebUri(_home),
        resources: [PermissionResourceType.MICROPHONE],
      ),
    );
    expect(permission!.action, PermissionResponseAction.DENY);
    final place = await params().onGeolocationPermissionsShowPrompt!(
      controller(),
      _home,
    );
    expect(place!.allow, isFalse);
  });

  testWidgets('the address follows the committed page only', (tester) async {
    final session = await open(tester);
    controller().back = true;
    params().onLoadStart!(controller(), WebUri('https://a.test/one'));
    expect(session.state.url, isNull);

    commit('https://a.test/one');
    await tester.pump();
    expect('${session.state.url}', 'https://a.test/one');
    expect(session.state.canGoBack, isTrue);

    params().onUpdateVisitedHistory!(
      controller(),
      WebUri('https://a.test/one#two'),
      false,
    );
    await tester.pump();
    expect('${session.state.url}', 'https://a.test/one#two');

    params().onUpdateVisitedHistory!(
      controller(),
      WebUri('https://b.test/'),
      false,
    );
    await tester.pump();
    expect('${session.state.url}', 'https://a.test/one#two');

    params().onProgressChanged!(controller(), 40);
    expect(session.state.progress, 40);
    params().onLoadStop!(controller(), WebUri(_home));
    expect(session.state.loading, isFalse);
  });

  testWidgets('only a failed main frame shows an error', (tester) async {
    final session = await open(tester);
    fail('https://a.test/x', mainFrame: false);
    // The page sent the main frame to http and was stopped.
    fail('http://pay.test/');
    fail('intent://x');
    fail(_home, type: WebResourceErrorType.CANCELLED);
    expect(session.state.error, isNull);

    fail(_home);
    expect(session.state.error, WebErrorKind.hostLookup);
    // The error page commits and finishes under the same address.
    params().onLoadStart!(controller(), WebUri(_home));
    commit(_home);
    await tester.pump();
    expect(session.state.error, WebErrorKind.hostLookup);

    await session.reload();
    expect(session.state.error, isNull);
    expect(platform.log, contains('reload'));
  });

  testWidgets('the engine error page stays flagged until a real page', (
    tester,
  ) async {
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    fail('https://a.test/x');
    expect(session.state.errorPage, isFalse);
    commit('https://a.test/x');
    await tester.pump();
    expect(session.state.errorPage, isTrue);

    await session.reload();
    expect(session.state.error, isNull);
    expect(session.state.errorPage, isTrue);
    params().onProgressChanged!(controller(), 50);
    await session.stop();
    expect(session.state.error, WebErrorKind.hostLookup);
    expect('${session.state.errorUrl}', 'https://a.test/x');

    await session.reload();
    commit('https://a.test/x');
    await tester.pump();
    expect(session.state.errorPage, isFalse);
    expect(session.state.error, isNull);
  });

  testWidgets('a retry given up with nothing on screen keeps its error', (
    tester,
  ) async {
    final session = await open(tester);
    fail(_home, type: WebResourceErrorType.SERVER_CERTIFICATE_UNTRUSTED);
    await session.reload();
    await session.stop();
    expect(session.state.error, WebErrorKind.certificate);
    expect(session.state.canGoBack, isFalse);
  });

  for (final (what, end) in <(String, Future<void> Function(WebViewSession))>[
    ('is stopped', (session) => session.stop()),
    (
      'opens another app',
      (_) async =>
          params().shouldOverrideUrlLoading!(controller(), _action('intent:x')),
    ),
    (
      'starts a download',
      (_) async => params().onDownloadStarting!(
        controller(),
        DownloadStartRequest(url: WebUri('https://a.test/f'), contentLength: 1),
      ),
    ),
  ]) {
    testWidgets('a retried page that $what before it is drawn is shown', (
      tester,
    ) async {
      final session = await open(tester);
      fail(_home);
      commit(_home);
      await tester.pump();
      await session.reload();
      await end(session);
      // Nothing new on screen yet.
      expect(session.state.error, WebErrorKind.hostLookup);

      commit(_home);
      await tester.pump();
      expect(session.state.error, isNull);
      expect(session.state.errorPage, isFalse);
    });
  }

  testWidgets('the page gone back to is shown when it has the same address', (
    tester,
  ) async {
    final session = await open(tester);
    commit(_home);
    // A form sent to its own address while the network is gone.
    fail(_home);
    commit(_home);
    await tester.pump();
    await session.goBack();
    await session.stop();
    commit(_home);
    await tester.pump();
    expect(session.state.error, isNull);
    expect(session.state.errorPage, isFalse);
  });

  testWidgets('a retry given up over a hidden http page can be repeated', (
    tester,
  ) async {
    final session = await open(tester);
    commit('http://a.test/p');
    await tester.pump();
    await session.reload();
    await session.stop();
    platform.log.clear();
    await session.reload();
    expect(platform.log, ['load $_home']);
  });

  testWidgets('a retry given up twice still loads its own address', (
    tester,
  ) async {
    const other = 'https://b.test/';
    final session = await open(tester);
    fail(_home);
    commit(_home);
    await tester.pump();
    await session.load(Uri.parse(other));
    fail(other, type: WebResourceErrorType.SERVER_CERTIFICATE_UNTRUSTED);
    await session.reload();
    await session.stop();
    expect(session.state.error, WebErrorKind.certificate);

    platform.log.clear();
    await session.reload();
    expect(platform.log, ['load $other']);
  });

  testWidgets('a committed page that is not https is an error', (tester) async {
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    commit('http://evil.test/');
    await tester.pump();
    expect(session.state.url, isNull);
    expect(session.state.error, WebErrorKind.other);
    expect('${session.state.errorUrl}', 'http://evil.test/');
    expect(session.state.loading, isFalse);
  });

  test('a session starts at an https address only', () {
    for (final url in ['http://a.test/', 'file:///etc/hosts', 'data:,x']) {
      expect(
        () => WebViewSession(url: Uri.parse(url)),
        throwsArgumentError,
        reason: url,
      );
    }
  });

  testWidgets('each kind of failure', (tester) async {
    final session = await open(tester);
    final kinds = {
      WebResourceErrorType.TIMEOUT: WebErrorKind.timeout,
      WebResourceErrorType.NOT_CONNECTED_TO_INTERNET: WebErrorKind.offline,
      WebResourceErrorType.CANNOT_CONNECT_TO_HOST: WebErrorKind.connection,
      WebResourceErrorType.SERVER_CERTIFICATE_UNTRUSTED:
          WebErrorKind.certificate,
      WebResourceErrorType.UNKNOWN: WebErrorKind.other,
    };
    for (final MapEntry(key: type, value: kind) in kinds.entries) {
      fail(_home, type: type);
      expect(session.state.error, kind, reason: '$type');
    }
  });

  testWidgets('a lookup that failed without a network is offline', (
    tester,
  ) async {
    final session = await open(tester);
    params().onReceivedError!(
      controller(),
      WebResourceRequest(url: WebUri(_home), isForMainFrame: true),
      WebResourceError(
        type: WebResourceErrorType.HOST_LOOKUP,
        description: 'net::ERR_INTERNET_DISCONNECTED',
      ),
    );
    expect(session.state.error, WebErrorKind.offline);
  });

  testWidgets('a bad certificate of another host changes nothing', (
    tester,
  ) async {
    final session = await open(tester);
    Future<void> challenge(String host) async {
      final response = await params().onReceivedServerTrustAuthRequest!(
        controller(),
        ServerTrustChallenge(protectionSpace: URLProtectionSpace(host: host)),
      );
      expect(response!.action, ServerTrustAuthResponseAction.CANCEL);
    }

    await challenge('pictures.test');
    expect(session.state.error, isNull);
    await challenge('a.test');
    expect(session.state.error, WebErrorKind.certificate);

    await session.load(Uri.parse('https://a.test/ok'));
    commit('https://a.test/ok');
    await challenge('a.test');
    expect(session.state.error, isNull);
  });

  /// The engine's answer to a bad certificate: cancel, then the end of the
  /// load, with no error and no commit.
  Future<void> badCertificate(String url) async {
    await params().onReceivedServerTrustAuthRequest!(
      controller(),
      ServerTrustChallenge(
        protectionSpace: URLProtectionSpace(host: Uri.parse(url).host),
      ),
    );
    params().onLoadStop!(controller(), WebUri(url));
  }

  testWidgets('a bad certificate behind a link is reported with its address', (
    tester,
  ) async {
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    await badCertificate('https://b.test/x');
    expect(session.state.error, WebErrorKind.certificate);
    expect('${session.state.errorUrl}', 'https://b.test/x');
    expect('${session.state.url}', _home);
    expect(session.state.canGoBack, isTrue);

    await session.goBack();
    expect(session.state.error, isNull);
    expect(session.state.errorUrl, isNull);
    expect(session.state.canGoBack, isFalse);
    expect(platform.log, isEmpty);

    await badCertificate('https://b.test/x');
    await session.reload();
    expect(platform.log, ['load https://b.test/x']);
  });

  testWidgets('forward follows the history of the engine', (tester) async {
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    expect(session.state.canGoForward, isFalse);
    await session.goForward();
    expect(platform.log, isEmpty);

    // As after a step back.
    controller().forward = true;
    commit(_home);
    await tester.pump();
    expect(session.state.canGoForward, isTrue);
    await session.goForward();
    expect(platform.log, ['goForward']);

    // A load that never got on screen covers the page: nothing to go to.
    platform.log.clear();
    await badCertificate('https://b.test/x');
    expect(session.state.canGoForward, isFalse);
    await session.goForward();
    expect(platform.log, isEmpty);
    await session.goBack();
    expect(session.state.canGoForward, isTrue);
  });

  testWidgets('going forward drops the error page on screen', (tester) async {
    final session = await open(tester);
    fail('https://a.test/x');
    controller().forward = true;
    commit('https://a.test/x');
    await tester.pump();
    expect(session.state.error, isNotNull);

    await session.goForward();
    expect(session.state.error, isNull);
    expect(platform.log, ['goForward']);
  });

  testWidgets('a bad certificate after a redirect is reported', (tester) async {
    final session = await open(tester);
    await badCertificate('https://www.a.test/');
    expect(session.state.error, WebErrorKind.certificate);
    expect('${session.state.errorUrl}', 'https://www.a.test/');
    expect(session.state.loading, isFalse);
    // Nothing is on screen: nothing to go back to.
    expect(session.state.canGoBack, isFalse);
  });

  testWidgets('reload before the first page loads the address', (tester) async {
    final session = await open(tester);
    await session.stop();
    await session.reload();
    expect(platform.log, ['stopLoading', 'load $_home']);
  });

  testWidgets('reload does not send a form again, and ends', (tester) async {
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    await session.reload();
    final action = await params().onFormResubmission!(
      controller(),
      WebUri(_home),
    );
    expect(action, FormResubmissionAction.DONT_RESEND);
    expect(session.state.loading, isFalse);
    expect(session.state.error, isNull);

    platform.log.clear();
    await session.reload();
    expect(platform.log, ['reload']);
  });

  testWidgets('reload keeps to the page on screen', (tester) async {
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    // Given up, or a download: the address never gets on screen.
    await session.load(Uri.parse('https://b.test/f.zip'));
    await session.stop();
    platform.log.clear();
    await session.reload();
    expect(platform.log, ['reload']);
  });

  testWidgets('a bad certificate on another port changes nothing', (
    tester,
  ) async {
    final session = await open(tester);
    Future<void> challenge(int port) async {
      await params().onReceivedServerTrustAuthRequest!(
        controller(),
        ServerTrustChallenge(
          protectionSpace: URLProtectionSpace(host: 'a.test', port: port),
        ),
      );
    }

    await challenge(8443);
    expect(session.state.error, isNull);
    params().onLoadStop!(controller(), WebUri(_home));
    expect(session.state.error, isNull);
    await challenge(443);
    expect(session.state.error, WebErrorKind.certificate);
  });

  testWidgets('a link that is slow to answer shows as loading', (tester) async {
    final session = await open(tester);
    void progress(int value) =>
        params().onProgressChanged!(controller(), value);
    commit(_home);
    await tester.pump();
    progress(100);
    progress(10);
    expect(session.state.loading, isTrue);

    await session.stop();
    progress(50);
    expect(session.state.loading, isFalse);
    progress(100);
    progress(10);
    expect(session.state.loading, isTrue);

    fail(_home);
    progress(80);
    expect(session.state.loading, isFalse);
  });

  testWidgets('no load is waited for after it ended without a page', (
    tester,
  ) async {
    final session = await open(tester);
    Future<void> ends(void Function() end) async {
      await session.load(Uri.parse('https://a.test/next'));
      expect(session.state.loading, isTrue);
      end();
      await tester.pump();
      expect(session.state.loading, isFalse);
      expect(session.state.error, isNull);
    }

    await ends(() => params().onProgressChanged!(controller(), 100));
    await ends(
      () => params().shouldOverrideUrlLoading!(
        controller(),
        _action('http://a.test/'),
      ),
    );
    await ends(
      () => params().onDownloadStarting!(
        controller(),
        DownloadStartRequest(url: WebUri('https://a.test/f'), contentLength: 1),
      ),
    );
  });

  testWidgets('a device without a WebView shows an error', (tester) async {
    platform.hasWebView = false;
    final session = WebViewSession(url: Uri.parse(_home));
    await tester.pumpWidget(PlatformWebView(session: session));
    await tester.pump();
    expect(session.state.error, WebErrorKind.unavailable);
    expect('${session.state.errorUrl}', _home);
    expect(session.state.loading, isFalse);
    expect(session.state.canGoBack, isFalse);
    expect(platform.views, isEmpty);

    // The user turned it on again and tries once more.
    platform.hasWebView = true;
    await session.reload();
    await tester.pump();
    await tester.pump();
    expect(session.state.error, isNull);
    platform.views.single.create();
    await tester.pump();
    expect(platform.log, ['blockFullscreen 0', 'load $_home']);
  });

  testWidgets('dialogs carry the host and return the answer', (tester) async {
    await open(tester);
    final url = WebUri('https://frame.test/p');
    final alert = await params().onJsAlert!(
      controller(),
      JsAlertRequest(url: url, message: 'm'),
    );
    expect(alert!.handledByClient, isTrue);
    expect(dialogs.single.host, 'frame.test');
    expect(dialogs.single.message, 'm');

    final confirm = await params().onJsConfirm!(
      controller(),
      JsConfirmRequest(url: url, message: 'm'),
    );
    expect(confirm!.action, JsConfirmResponseAction.CONFIRM);
    final prompt = await params().onJsPrompt!(
      controller(),
      JsPromptRequest(url: url, message: 'm', defaultValue: 'd'),
    );
    expect(prompt!.value, 'typed');
    expect(dialogs.last.defaultValue, 'd');

    answer = (_) => Future.error(StateError('no dialog'));
    final failed = await params().onJsConfirm!(
      controller(),
      JsConfirmRequest(url: url),
    );
    expect(failed!.action, JsConfirmResponseAction.CANCEL);
  });

  testWidgets('a frame without a host asks under the name of the page', (
    tester,
  ) async {
    await open(tester);
    commit(_home);
    await tester.pump();
    await params().onJsAlert!(
      controller(),
      JsAlertRequest(url: WebUri('data:text/html,x'), message: 'm'),
    );
    expect(dialogs.single.host, 'a.test');
  });

  testWidgets('closing answers a dialog that is still open', (tester) async {
    final session = await open(tester);
    answer = (_) => Completer<WebDialogAnswer>().future;
    final pending = params().onJsConfirm!(
      controller(),
      JsConfirmRequest(url: WebUri(_home)),
    );
    await close(tester, session);
    expect((await pending)!.action, JsConfirmResponseAction.CANCEL);
  });

  testWidgets('close leaves for an empty page before it destroys the view', (
    tester,
  ) async {
    platform.finishesBlank = false;
    final session = await open(tester);
    var done = false;
    unawaited(session.close().then((_) => done = true));
    await tester.pump(const Duration(milliseconds: 900));
    expect(platform.log, ['stopLoading', 'load about:blank']);
    expect(platform.views.single.disposed, isFalse);

    params().onLoadStop!(controller(), WebUri('about:blank'));
    await tester.pump();
    await tester.pump();
    expect(done, isTrue);
    expect(platform.views.single.disposed, isTrue);
  });

  testWidgets('a page stuck for a second has its render process ended', (
    tester,
  ) async {
    platform.finishesBlank = false;
    final session = await open(tester);
    unawaited(session.close());
    await tester.pump(const Duration(milliseconds: 1100));
    expect(platform.log.last, 'terminateRenderer 0');
    // Not destroyed before the end is reported, so that someone hears it.
    await tester.pump();
    expect(platform.views.single.disposed, isFalse);

    params().onRenderProcessGone!(
      controller(),
      RenderProcessGoneDetail(didCrash: false),
    );
    await tester.pump();
    await tester.pump();
    expect(platform.views.single.disposed, isTrue);
  });

  testWidgets('close does not wait for a render process that never reports', (
    tester,
  ) async {
    platform.finishesBlank = false;
    final session = await open(tester);
    unawaited(session.close());
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(platform.views.single.disposed, isTrue);
  });

  testWidgets('no event reaches the screen after close', (tester) async {
    final session = await open(tester);
    await close(tester, session);
    final state = session.state;
    var notified = 0;
    session.addListener(() => notified++);

    commit('https://a.test/late');
    fail(_home);
    params().onProgressChanged!(controller(), 90);
    await params().onDownloadStarting!(
      controller(),
      DownloadStartRequest(url: WebUri('https://a.test/f'), contentLength: 1),
    );
    await params().onJsAlert!(controller(), JsAlertRequest());
    await session.load(Uri.parse('https://a.test/late'));
    await tester.pump();
    expect(notified, 0);
    expect(session.state, same(state));
    expect(downloads, isEmpty);
    expect(dialogs, isEmpty);
  });

  testWidgets('a dead render process is reported and not loaded again', (
    tester,
  ) async {
    final session = await open(tester);
    params().onRenderProcessGone!(
      controller(),
      RenderProcessGoneDetail(didCrash: true),
    );
    expect(session.state.processGone, isTrue);
    await close(tester, session);
    expect(platform.log, ['dispose']);
  });

  testWidgets('a view is kept out of full screen before it loads', (
    tester,
  ) async {
    await pending(tester);
    expect(platform.log, isEmpty);
    platform.views.single.create();
    await tester.pump();
    expect(platform.log, ['blockFullscreen 0', 'load $_home']);
  });

  testWidgets('a view that cannot be kept out of full screen loads nothing', (
    tester,
  ) async {
    platform.blocksFullscreen = false;
    final session = await pending(tester);
    platform.views.single.create();
    await tester.pump();
    expect(session.state.error, WebErrorKind.unavailable);
    expect('${session.state.errorUrl}', _home);
    expect(session.state.loading, isFalse);
    expect(platform.log, ['blockFullscreen 0']);

    platform.blocksFullscreen = true;
    platform.log.clear();
    await session.reload();
    await tester.pump();
    platform.views.last.create();
    await tester.pump();
    expect(session.state.error, isNull);
    expect(platform.log, contains('load $_home'));
  });

  testWidgets('a page stopped before its view is ready is not loaded', (
    tester,
  ) async {
    final session = await pending(tester);
    await session.stop();
    platform.views.single.create();
    await tester.pump();
    expect(platform.log, ['blockFullscreen 0']);
    await session.reload();
    expect(platform.log, ['blockFullscreen 0', 'load $_home']);
  });

  testWidgets('closing twice closes once', (tester) async {
    final session = await open(tester);
    await settle(tester, Future.wait([session.close(), session.close()]));
    expect(platform.log, ['stopLoading', 'load about:blank', 'dispose']);
  });

  testWidgets('a page that dies while closing is not waited for', (
    tester,
  ) async {
    platform.finishesBlank = false;
    final session = await open(tester);
    var done = false;
    unawaited(session.close().then((_) => done = true));
    await tester.pump();
    params().onRenderProcessGone!(
      controller(),
      RenderProcessGoneDetail(didCrash: true),
    );
    await tester.pump();
    await tester.pump();
    expect(done, isTrue);
  });

  testWidgets('a page cannot hold back leaving it', (tester) async {
    await open(tester);
    final response = await params().onJsBeforeUnload!(
      controller(),
      JsBeforeUnloadRequest(url: WebUri(_home)),
    );
    expect(response!.handledByClient, isTrue);
    expect(response.action, JsBeforeUnloadResponseAction.CONFIRM);
  });

  testWidgets('iOS: no certificate question, a dead page is reported', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final session = await open(tester);
    expect(params().onReceivedServerTrustAuthRequest, isNull);
    params().onWebContentProcessDidTerminate!(controller());
    expect(session.state.processGone, isTrue);
    // Before the test ends: the binding checks it was put back.
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iOS: a download asks once and shows no error page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final session = await open(tester);
    commit(_home);
    await tester.pump();
    params().onLoadStart!(controller(), WebUri('https://a.test/f'));
    await params().onDownloadStarting!(
      controller(),
      DownloadStartRequest(url: WebUri('https://a.test/f'), contentLength: 1),
    );
    // WebKit then reports the load it turned into a download as failed.
    params().onReceivedError!(
      controller(),
      WebResourceRequest(url: WebUri('https://a.test/f')),
      WebResourceError(
        type: WebResourceErrorType.UNKNOWN,
        description:
            'domain=WebKitErrorDomain, code=102, Frame load interrupted',
      ),
    );
    expect(downloads, [Uri.parse('https://a.test/f')]);
    expect(session.state.error, isNull);
    expect(session.state.loading, isFalse);
    expect('${session.state.url}', _home);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iOS: the sound of the page is held in the background', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await open(tester);
    background(tester);
    await tester.pump();
    expect(platform.log, ['media suspended true', 'media suspended false']);
    debugDefaultTargetPlatformOverride = null;
  });

  test('iOS: the app says why a page may use camera and photos', () {
    // Without these iOS ends the app when "Take Photo or Video" is chosen for
    // a file field, or "Save to Photos" on a picture.
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<key>NSCameraUsageDescription</key>'));
    expect(plist, contains('<key>NSMicrophoneUsageDescription</key>'));
    expect(plist, contains('<key>NSPhotoLibraryAddUsageDescription</key>'));
  });

  testWidgets('removing the widget destroys the view', (tester) async {
    await open(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(platform.views.single.disposed, isTrue);
  });

  testWidgets('an address loaded before the view exists is not lost', (
    tester,
  ) async {
    final session = WebViewSession(url: Uri.parse(_home));
    await tester.pumpWidget(PlatformWebView(session: session));
    await tester.pump();
    await session.load(Uri.parse('https://b.test/'));
    platform.views.last.create();
    await tester.pump();
    expect(platform.log, ['blockFullscreen 0', 'load https://b.test/']);
    await session.load(Uri.parse('http://b.test/'));
    expect(platform.log, ['blockFullscreen 0', 'load https://b.test/']);
  });

  testWidgets('back, stop, and the pause of a background app', (tester) async {
    final session = await open(tester);
    await session.goBack();
    await session.stop();
    expect(session.state.loading, isFalse);
    background(tester);
    expect(platform.log, ['goBack', 'stopLoading', 'pause', 'resume']);
  });

  for (final (platformName, target, hold, release) in [
    ('Android', TargetPlatform.android, 'pause', 'resume'),
    (
      'iOS',
      TargetPlatform.iOS,
      'media suspended true',
      'media suspended false',
    ),
  ]) {
    testWidgets('$platformName: a paused page stays paused when the app comes '
        'back', (tester) async {
      debugDefaultTargetPlatformOverride = target;
      final session = await open(tester);
      Future<void> show({required bool paused}) =>
          tester.pumpWidget(PlatformWebView(session: session, paused: paused));

      await show(paused: true);
      background(tester);
      await tester.pump();
      expect(platform.log, [hold]);

      await show(paused: false);
      await tester.pump();
      expect(platform.log, [hold, release]);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('a view made while paused is paused too', (tester) async {
    final session = WebViewSession(url: Uri.parse(_home));
    await tester.pumpWidget(PlatformWebView(session: session, paused: true));
    await tester.pump();
    platform.views.last.create();
    await tester.pump();
    expect(platform.log, containsAllInOrder(['pause', 'load $_home']));
  });

  testWidgets('the title is the one of the page on screen', (tester) async {
    final session = await open(tester);
    params().onTitleChanged!(controller(), 'Top songs');
    expect(session.state.title, 'Top songs');
    params().onLoadStart!(controller(), WebUri('https://b.test/'));
    expect(session.state.title, isNull);
  });

  group('clearing data', () {
    const channel = MethodChannel('hilody/web_data');
    void native(WidgetTester tester, Object? Function() reply) => tester
        .binding
        .defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          platform.log.add(call.method);
          return reply();
        });

    testWidgets('destroys the view first', (tester) async {
      native(tester, () => true);
      final session = await open(tester);
      await settle(tester, session.closeAndClearData());
      expect(platform.log, [
        'stopLoading',
        'load about:blank',
        'dispose',
        'clear',
      ]);
    });

    testWidgets('falls back to the package; no cookie is not a failure', (
      tester,
    ) async {
      native(tester, () => false);
      platform.cookiesRemoved = false;
      final session = await open(tester);
      await settle(tester, session.closeAndClearData());
      expect(platform.log.sublist(3), [
        'clear',
        'deleteAllCookies',
        'deleteAllData',
        'clearAllCache',
      ]);
    });

    testWidgets('does not wait for ever', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) => Completer<Object?>().future,
      );
      final session = await open(tester);
      Object? error;
      unawaited(
        session.closeAndClearData().catchError((Object e) => error = e),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      expect(error, isA<TimeoutException>());
    });

    testWidgets('reports a failure', (tester) async {
      native(tester, () => throw PlatformException(code: 'failed'));
      final session = await open(tester);
      await settle(
        tester,
        expectLater(
          session.closeAndClearData(),
          throwsA(isA<PlatformException>()),
        ),
      );
    });
  });

  testWidgets('the web page exists on Android and iOS', (tester) async {
    expect(webViewSupportedOn('android'), isTrue);
    expect(webViewSupportedOn('ios'), isTrue);
    expect(webViewSupportedOn('linux'), isFalse);

    final container = ProviderContainer(
      overrides: [webViewSupportedProvider.overrideWithValue(true)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) => Text(
            '${ref.watch(webViewSupportedProvider)}',
            textDirection: TextDirection.ltr,
          ),
        ),
      ),
    );
    expect(find.text('true'), findsOneWidget);
  });
}
