/// The cookies of one site in the in-app web page, in plain Dart.
///
/// Cookie values are secrets: nothing here puts one in a log or a message.
library;

/// One cookie. Attributes the system does not report are null.
class WebCookie {
  const WebCookie(
    this.name,
    this.value, {
    this.domain,
    this.path,
    this.expiresDate,
    this.isSecure,
    this.isHttpOnly,
    this.sameSite,
    this.extras = const [],
  });

  final String name;
  final String value;

  /// Starts with `.` for a domain cookie; a host name or null otherwise.
  final String? domain;
  final String? path;

  /// Milliseconds since the epoch; null for a session cookie or when unknown.
  final int? expiresDate;
  final bool? isSecure;
  final bool? isHttpOnly;

  /// `Lax`, `Strict` or `None`, in the case the system writes it.
  final String? sameSite;

  /// Android only: the attributes not read into a field above, as the system
  /// wrote them (`expires=…`, `partitioned`, …), so a write gives them back.
  final List<String> extras;

  /// An old Android WebView reports the name and the value only.
  bool get hasAttributes => domain != null || path != null || isSecure != null;

  /// This cookie with another value or domain, held to the rules of the
  /// `__Host-` and `__Secure-` name prefixes.
  WebCookie copy({String? value, String? Function()? domain}) {
    final prefix = name.toLowerCase();
    final host = prefix.startsWith('__host-');
    final secure = host || prefix.startsWith('__secure-');
    return WebCookie(
      name,
      value ?? this.value,
      domain: host
          ? null
          : domain == null
          ? this.domain
          : domain(),
      path: host ? '/' : path,
      expiresDate: expiresDate,
      isSecure: secure ? true : isSecure,
      isHttpOnly: isHttpOnly,
      sameSite: sameSite,
      extras: extras,
    );
  }

  @override
  String toString() => 'WebCookie($name)';
}

/// The system's cookie jar and site storage. `platform/data` implements it
/// over the WebView package; tests replace it.
abstract interface class WebCookieStore {
  /// Every cookie the system would hand to [url], unfiltered.
  Future<List<WebCookie>> get(Uri url);

  Future<void> set(Uri url, WebCookie cookie);

  /// Removes the cookie with this name, domain (null = host only) and path.
  Future<void> delete(Uri url, WebCookie cookie);

  /// Removes the site data of [url] in one go: all of it, cookies included, on
  /// Android (the whole registrable domain), the localStorage on iOS. False,
  /// with nothing removed, when the system cannot.
  Future<bool> clearSite(Uri url);
}

/// The cookies of [cookies] that belong to [url]. The system's own filter is
/// not enough: iOS matches the domain by plain suffix.
List<WebCookie> siteCookies(Uri url, List<WebCookie> cookies) {
  final host = url.host.toLowerCase();
  final path = url.path.isEmpty ? '/' : url.path;
  bool onDomain(String? domain) {
    if (domain == null) return true;
    final d = domain.toLowerCase();
    return d == host || d.startsWith('.') && '.$host'.endsWith(d);
  }

  bool onPath(String? cookiePath) =>
      cookiePath == null ||
      path == cookiePath ||
      path.startsWith(cookiePath.endsWith('/') ? cookiePath : '$cookiePath/');

  return [
    for (final c in cookies)
      if (onDomain(c.domain) && onPath(c.path)) c,
  ];
}

/// `name=value; name=value`, the text the user edits.
String formatCookies(List<WebCookie> cookies) => [
  for (final c in cookies)
    if (c.name.isNotEmpty) '${c.name}=${c.value}',
].join('; ');

final _control = RegExp(r'[\x00-\x1f\x7f]');

/// The pairs of an edited or pasted text (a `Cookie:` prefix, line breaks and
/// spare `;` are fine), or null when a part is not `name=value`.
List<(String, String)>? parseCookies(String text) {
  final pairs = <(String, String)>[];
  final body = text.trim().replaceFirst(
    RegExp('^cookie:', caseSensitive: false),
    '',
  );
  for (final part in body.split(RegExp(r'[;\r\n]'))) {
    final pair = part.trim();
    if (pair.isEmpty) continue;
    // The value may hold `=` too.
    final at = pair.indexOf('=');
    if (at < 1 || _control.hasMatch(pair)) return null;
    final name = pair.substring(0, at).trim();
    pairs.add((name, pair.substring(at + 1).trim()));
  }
  return pairs;
}

Future<List<WebCookie>> readSiteCookies(WebCookieStore store, Uri url) async =>
    siteCookies(url, await store.get(url));

/// Where a cookie may live: its own domain, or, when the system does not say,
/// host only and every parent domain of two labels or more. Deleting with the
/// wrong domain does nothing and reports nothing.
List<String?> _domainsOf(Uri url, WebCookie cookie) {
  if (cookie.domain != null) return [cookie.domain];
  if (cookie.name.toLowerCase().startsWith('__host-')) return [null];
  final labels = url.host.split('.');
  return [
    null,
    for (var i = 0; i + 2 <= labels.length; i++) '.${labels.skip(i).join('.')}',
  ];
}

Future<void> _delete(WebCookieStore store, Uri url, WebCookie cookie) async {
  for (final domain in _domainsOf(url, cookie)) {
    await store.delete(url, cookie.copy(domain: () => domain));
  }
}

List<String> _sorted(Iterable<(String, String)> pairs, String name) => [
  for (final (n, v) in pairs)
    if (n == name) v,
]..sort();

/// Writes what the user changed from [before] (the pairs the box showed) to
/// [after], name by name; untouched names are left alone. A changed cookie
/// keeps its attributes, a new one is host only, `/`, `Secure`, for a year.
///
/// [tried] collects the names written; pass the same set to the next save after
/// a failed one, so a text put back to [before] is written back too.
///
/// False when the system, read back, does not hold what was asked.
Future<bool> saveSiteCookies(
  WebCookieStore store,
  Uri url, {
  required List<(String, String)> before,
  required List<(String, String)> after,
  required DateTime now,
  Set<String>? tried,
}) async {
  final current = await readSiteCookies(store, url);
  WebCookie fresh(String name, String value) => WebCookie(
    name,
    value,
    path: '/',
    isSecure: true,
    expiresDate: now.add(const Duration(days: 365)).millisecondsSinceEpoch,
  ).copy();

  final changed = (tried ?? <String>{})
    ..addAll([
      for (final name in {
        for (final (n, _) in before) n,
        for (final (n, _) in after) n,
      })
        if (_sorted(before, name).join(';') != _sorted(after, name).join(';'))
          name,
    ]);
  final deletes = <WebCookie>[];
  final writes = <WebCookie>[];
  for (final name in changed) {
    // In text order, to pair with the jar in the order the box showed it.
    final values = [
      for (final (n, v) in after)
        if (n == name) v,
    ];
    final old = [
      for (final c in current)
        if (c.name == name) c,
    ];
    final kept = <WebCookie>[];
    old.removeWhere((c) {
      final keep = values.remove(c.value);
      if (keep) kept.add(c);
      return keep;
    });
    var deleted = false;
    for (final c in old) {
      // Without attributes the write below would not reach the old cookie.
      if (values.isEmpty || !c.hasAttributes) {
        deletes.add(c);
        deleted = true;
      }
      if (values.isNotEmpty) {
        final value = values.removeAt(0);
        writes.add(c.hasAttributes ? c.copy(value: value) : fresh(name, value));
      }
    }
    writes.addAll([for (final value in values) fresh(name, value)]);
    // A delete tries several domains and may take a kept one with it.
    if (deleted) {
      writes.addAll([
        for (final c in kept) c.hasAttributes ? c : fresh(name, c.value),
      ]);
    }
  }
  for (final c in deletes) {
    await _delete(store, url, c);
  }
  for (final c in writes) {
    await store.set(url, c.copy());
  }
  final stored = [
    for (final c in await readSiteCookies(store, url)) (c.name, c.value),
  ];
  return changed.every(
    (name) => _sorted(stored, name).join(';') == _sorted(after, name).join(';'),
  );
}

/// Removes the site's cookies and storage. False when the system cannot remove
/// the storage or cookies are left.
Future<bool> clearSiteData(WebCookieStore store, Uri url) async {
  final whole = await store.clearSite(url);
  // What the call above left: every cookie on iOS and on an old WebView.
  for (final cookie in await readSiteCookies(store, url)) {
    await _delete(store, url, cookie);
  }
  return whole && (await readSiteCookies(store, url)).isEmpty;
}
