import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

/// A WebView engine without a native view. [install] puts it in the place of
/// the platform's; tests drive the page through [FakeWebView.params].
class FakeWebViewPlatform extends InAppWebViewPlatform {
  /// Calls in the order they were made, over all views.
  final log = <String>[];
  final views = <FakeWebView>[];

  /// Whether loading `about:blank` reports that it finished.
  var finishesBlank = true;
  var cookiesRemoved = true;
  var hasWebView = true;

  /// Whether Android manages to keep a view out of full screen.
  var blocksFullscreen = true;

  static FakeWebViewPlatform install() {
    final platform = FakeWebViewPlatform();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('hilody/web_view'), (
          call,
        ) async {
          platform.log.add('${call.method} ${call.arguments}');
          if (call.method == 'terminateRenderer') return true;
          if (!platform.blocksFullscreen) {
            throw PlatformException(code: 'no_view');
          }
          return null;
        });
    return InAppWebViewPlatform.instance = platform;
  }

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    final view = FakeWebView(this, params);
    views.add(view);
    return view;
  }

  @override
  PlatformCookieManager createPlatformCookieManager(
    PlatformCookieManagerCreationParams params,
  ) => _FakeCookies(this, params);

  @override
  PlatformWebStorageManager createPlatformWebStorageManager(
    PlatformWebStorageManagerCreationParams params,
  ) => _FakeStorage(this, params);

  @override
  PlatformInAppWebViewController createPlatformInAppWebViewControllerStatic() =>
      FakeWebController._(this);
}

class FakeWebView extends PlatformInAppWebViewWidget {
  FakeWebView(this.platform, super.params) : super.implementation();

  final FakeWebViewPlatform platform;
  late final controller = FakeWebController._(platform, this);
  var disposed = false;

  /// Touches that reached the page.
  var touches = 0;

  /// What the engine does once the native view exists.
  void create() => params.onWebViewCreated!(controller);

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (_) => touches++,
    child: const SizedBox.expand(),
  );

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      controller as T;

  @override
  void dispose() {
    disposed = true;
    platform.log.add('dispose');
  }
}

class FakeWebController extends PlatformInAppWebViewController {
  FakeWebController._(this.platform, [this.view])
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 0),
      );

  final FakeWebViewPlatform platform;
  final FakeWebView? view;
  var back = false;
  var forward = false;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    final url = '${urlRequest.url}';
    platform.log.add('load $url');
    if (url == 'about:blank' && platform.finishesBlank) {
      view!.params.onLoadStop!(this, urlRequest.url);
    }
  }

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async => platform.log.add('js $source');

  @override
  Future<void> stopLoading() async => platform.log.add('stopLoading');

  @override
  Future<void> goBack() async => platform.log.add('goBack');

  @override
  Future<bool> canGoBack() async => back;

  @override
  Future<void> goForward() async => platform.log.add('goForward');

  @override
  Future<bool> canGoForward() async => forward;

  @override
  Future<void> reload() async => platform.log.add('reload');

  @override
  Future<void> pause() async => platform.log.add('pause');

  @override
  Future<void> resume() async => platform.log.add('resume');

  @override
  Future<void> setAllMediaPlaybackSuspended({required bool suspended}) async =>
      platform.log.add('media suspended $suspended');

  @override
  Future<WebViewPackageInfo?> getCurrentWebViewPackage() async =>
      platform.hasWebView ? WebViewPackageInfo() : null;

  @override
  Future<void> clearAllCache({bool includeDiskFiles = true}) async =>
      platform.log.add('clearAllCache');
}

class _FakeCookies extends PlatformCookieManager {
  _FakeCookies(this.platform, super.params) : super.implementation();

  final FakeWebViewPlatform platform;

  @override
  Future<bool> deleteAllCookies() async {
    platform.log.add('deleteAllCookies');
    return platform.cookiesRemoved;
  }
}

class _FakeStorage extends PlatformWebStorageManager {
  _FakeStorage(this.platform, super.params) : super.implementation();

  final FakeWebViewPlatform platform;

  @override
  Future<void> deleteAllData() async => platform.log.add('deleteAllData');
}
