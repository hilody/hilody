/// The WebView's cookie jar and site storage ([WebCookieStore]).
library;

import 'dart:io';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';

import '../domain/web_cookies.dart';
import 'web_data_channel.dart';

/// One line of [webCookieLines]. Android keeps the raw line because the package
/// drops `Partitioned` and `SameSite`, without which a write misses the cookie
/// or weakens it.
WebCookie _parseLine(String line) {
  final [pair, ...attributes] = line.split(';');
  final at = pair.indexOf('=');
  final name = at < 0 ? '' : pair.substring(0, at).trim();
  final value = pair.substring(at + 1).trim();
  // Chromium always reports at least the domain and path when it reports any.
  if (attributes.isEmpty) return WebCookie(name, value);
  String? domain, path, sameSite;
  var secure = false;
  var httpOnly = false;
  final extras = <String>[];
  for (final attribute in attributes.map((a) => a.trim())) {
    final eq = attribute.indexOf('=');
    final key = (eq < 0 ? attribute : attribute.substring(0, eq)).toLowerCase();
    final text = attribute.substring(eq + 1);
    switch (key) {
      case 'domain':
        domain = text;
      case 'path':
        path = text;
      case 'samesite':
        sameSite = text;
      case 'secure':
        secure = true;
      case 'httponly':
        httpOnly = true;
      case '':
        break;
      default:
        extras.add(attribute);
    }
  }
  return WebCookie(
    name,
    value,
    domain: domain,
    path: path,
    isSecure: secure,
    isHttpOnly: httpOnly,
    sameSite: sameSite,
    extras: extras,
  );
}

/// A `Domain` makes a domain cookie even of a plain host name.
String? _domainAttribute(String? domain) =>
    domain != null && domain.startsWith('.') ? 'Domain=$domain' : null;

String _setLine(WebCookie c) => [
  '${c.name}=${c.value}',
  ?_domainAttribute(c.domain),
  'Path=${c.path ?? '/'}',
  if (c.expiresDate case final ms?)
    'Expires=${HttpDate.format(DateTime.fromMillisecondsSinceEpoch(ms))}',
  if (c.isSecure ?? false) 'Secure',
  if (c.isHttpOnly ?? false) 'HttpOnly',
  if (c.sameSite case final sameSite?) 'SameSite=$sameSite',
  ...c.extras,
].join('; ');

/// Expires the cookie with this identity. `Secure` and `HttpOnly` so a
/// `__Host-` or `__Secure-` name is not refused; `Partitioned` is part of which
/// cookie it is.
String _deleteLine(WebCookie c) => [
  '${c.name}=',
  ?_domainAttribute(c.domain),
  'Path=${c.path ?? '/'}',
  'Max-Age=-1',
  'Secure',
  'HttpOnly',
  if (c.extras.any((a) => a.toLowerCase() == 'partitioned')) 'Partitioned',
].join('; ');

/// The package on iOS; raw lines over `hilody/web_data` on Android.
class WebViewCookieStore implements WebCookieStore {
  const WebViewCookieStore();

  PlatformCookieManager get _cookies =>
      PlatformCookieManager(const PlatformCookieManagerCreationParams());

  @override
  Future<List<WebCookie>> get(Uri url) async {
    if (!Platform.isIOS) {
      return [for (final line in await webCookieLines(url)) _parseLine(line)];
    }
    return [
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
  }

  @override
  Future<void> set(Uri url, WebCookie cookie) async {
    if (!Platform.isIOS) return setWebCookieLine(url, _setLine(cookie));
    await _cookies.setCookie(
      url: WebUri.uri(url),
      name: cookie.name,
      value: cookie.value,
      domain: cookie.domain,
      path: cookie.path ?? '/',
      expiresDate: cookie.expiresDate,
      isSecure: cookie.isSecure,
      isHttpOnly: cookie.isHttpOnly,
      sameSite: HTTPCookieSameSitePolicy.fromNativeValue(cookie.sameSite),
    );
  }

  @override
  Future<void> delete(Uri url, WebCookie cookie) async {
    if (!Platform.isIOS) return setWebCookieLine(url, _deleteLine(cookie));
    // The package refuses a nameless cookie; reading back reports it.
    if (cookie.name.isEmpty) return;
    await _cookies.deleteCookie(
      url: WebUri.uri(url),
      name: cookie.name,
      // Without it the package guesses from the first cookie of the jar.
      domain: cookie.domain ?? url.host,
      path: cookie.path ?? '/',
    );
  }

  @override
  Future<bool> clearSite(Uri url) async {
    if (!Platform.isIOS) return clearWebSite(url);
    final storage = PlatformWebStorageManager(
      const PlatformWebStorageManagerCreationParams(),
    );
    final types = {WebsiteDataType.WKWebsiteDataTypeLocalStorage};
    // iOS names a record by the registrable domain.
    final records = [
      for (final r in await storage.fetchDataRecords(dataTypes: types))
        if (r.displayName case final name?
            when url.host == name || url.host.endsWith('.$name'))
          r,
    ];
    await storage.removeDataFor(dataTypes: types, dataRecords: records);
    return true;
  }
}
