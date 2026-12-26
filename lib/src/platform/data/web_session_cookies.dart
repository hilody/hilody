/// The WebView's cookie jar and site storage ([WebCookieStore]).
library;

import 'dart:io';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';

import '../domain/web_cookies.dart';

class WebViewCookieStore implements WebCookieStore {
  const WebViewCookieStore();

  PlatformCookieManager get _cookies =>
      PlatformCookieManager(const PlatformCookieManagerCreationParams());

  @override
  Future<List<WebCookie>> get(Uri url) async => [
    for (final c in await _cookies.getCookies(url: WebUri.uri(url)))
      WebCookie(
        c.name,
        '${c.value ?? ''}',
        domain: c.domain,
        path: c.path,
        expiresDate: c.expiresDate,
        isSecure: c.isSecure,
        isHttpOnly: c.isHttpOnly,
        sameSite: c.sameSite?.toNativeValue(),
      ),
  ];

  /// Android writes a `Set-Cookie` line, where a `Domain` makes a domain
  /// cookie even of a plain host name.
  String? _domain(String? domain) =>
      Platform.isIOS || (domain?.startsWith('.') ?? false) ? domain : null;

  @override
  Future<void> set(Uri url, WebCookie cookie) => _cookies.setCookie(
    url: WebUri.uri(url),
    name: cookie.name,
    value: cookie.value,
    domain: _domain(cookie.domain),
    path: cookie.path ?? '/',
    expiresDate: cookie.expiresDate,
    isSecure: cookie.isSecure,
    isHttpOnly: cookie.isHttpOnly,
    sameSite: HTTPCookieSameSitePolicy.fromNativeValue(cookie.sameSite),
  );

  @override
  Future<void> delete(Uri url, WebCookie cookie) async {
    if (Platform.isIOS) {
      await _cookies.deleteCookie(
        url: WebUri.uri(url),
        name: cookie.name,
        domain: cookie.domain,
        path: cookie.path ?? '/',
      );
      return;
    }
    // Not `deleteCookie`: it sends no `Secure`, without which a `__Host-` or
    // `__Secure-` cookie stays.
    await _cookies.setCookie(
      url: WebUri.uri(url),
      name: cookie.name,
      value: '',
      domain: _domain(cookie.domain),
      path: cookie.path ?? '/',
      maxAge: -1,
      isSecure: true,
    );
  }

  @override
  Future<void> clearSiteStorage(Uri url) async {
    final storage = PlatformWebStorageManager(
      const PlatformWebStorageManagerCreationParams(),
    );
    if (!Platform.isIOS) {
      await storage.deleteOrigin(origin: url.origin);
      return;
    }
    const types = {WebsiteDataType.WKWebsiteDataTypeLocalStorage};
    // iOS names a record by the registrable domain.
    final records = [
      for (final r in await storage.fetchDataRecords(dataTypes: types))
        if (r.displayName case final name?
            when url.host == name || url.host.endsWith('.$name'))
          r,
    ];
    await storage.removeDataFor(dataTypes: types, dataRecords: records);
  }
}
