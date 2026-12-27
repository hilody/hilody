import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/web_session_cookies.dart';
import '../domain/web_cookies.dart';

/// Whether an operating system name (`Platform.operatingSystem`) has the
/// in-app web page.
@visibleForTesting
bool webViewSupportedOn(String operatingSystem) =>
    operatingSystem == 'android' || operatingSystem == 'ios';

/// Whether the running platform has the in-app web page. Tests override it.
final webViewSupportedProvider = Provider<bool>(
  (ref) => webViewSupportedOn(Platform.operatingSystem),
);

/// The WebView's cookies and site storage. Read it only where
/// [webViewSupportedProvider] is true; tests override it.
final webCookieStoreProvider = Provider<WebCookieStore>(
  (ref) => const WebViewCookieStore(),
);

/// The cookies of one site; invalidate it after they may have changed.
final siteCookiesProvider = FutureProvider.autoDispose
    .family<List<WebCookie>, Uri>(
      (ref, url) => readSiteCookies(ref.watch(webCookieStoreProvider), url),
    );
