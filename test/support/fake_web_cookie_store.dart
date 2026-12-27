import 'package:hilody/src/platform/domain/web_cookies.dart';

/// A cookie jar with the browser's identity rule: name, domain and path. A
/// write or delete under another domain leaves the cookie alone, silently.
class FakeWebCookieStore implements WebCookieStore {
  FakeWebCookieStore([List<WebCookie> cookies = const []])
    : cookies = [...cookies];

  final List<WebCookie> cookies;

  /// What an old Android WebView does: names and values only.
  bool hidesAttributes = false;

  /// Deletes are accepted and do nothing.
  bool deleteFails = false;

  /// Writes throw an error that carries the value, as a channel error may.
  bool throwsValue = false;

  /// An old Android WebView cannot remove the data of one site.
  bool clearsSite = true;

  /// Reads wait for this, as the first one does while Chromium loads.
  Future<void>? hold;

  /// Called when the site is about to be cleared.
  void Function()? onClearSite;

  int reads = 0;

  final writes = <WebCookie>[];
  final deletes = <WebCookie>[];
  final clearedStorage = <Uri>[];

  /// The real domain of a cookie the system reports without one, by name.
  final hiddenDomains = <String, String>{};

  String _key(Uri url, String name, String? domain, String? path) =>
      '$name|${domain ?? url.host}|${path ?? '/'}';

  int _find(Uri url, WebCookie c) => cookies.indexWhere(
    (o) =>
        _key(url, o.name, hiddenDomains[o.name] ?? o.domain, o.path) ==
        _key(url, c.name, c.domain, c.path),
  );

  @override
  Future<List<WebCookie>> get(Uri url) async {
    reads++;
    await hold;
    return [
      for (final c in cookies) hidesAttributes ? WebCookie(c.name, c.value) : c,
    ];
  }

  @override
  Future<void> set(Uri url, WebCookie cookie) async {
    if (throwsValue) throw StateError('rejected ${cookie.value}');
    writes.add(cookie);
    final at = _find(url, cookie);
    if (at < 0) {
      cookies.add(cookie);
    } else {
      cookies[at] = cookie;
    }
  }

  @override
  Future<void> delete(Uri url, WebCookie cookie) async {
    deletes.add(cookie);
    final at = _find(url, cookie);
    if (at >= 0 && !deleteFails) {
      hiddenDomains.remove(cookie.name);
      cookies.removeAt(at);
    }
  }

  @override
  Future<bool> clearSite(Uri url) async {
    onClearSite?.call();
    if (clearsSite) clearedStorage.add(url);
    return clearsSite;
  }
}
