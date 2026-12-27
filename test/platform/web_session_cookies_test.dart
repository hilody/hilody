import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/web_session_cookies.dart';
import 'package:hilody/src/platform/domain/web_cookies.dart';

import '../support/fake_web_cookie_store.dart';

final _url = Uri.parse('https://music.youtube.com/');
final _now = DateTime.utc(2027);
final _year = _now.add(const Duration(days: 365)).millisecondsSinceEpoch;

List<String> _names(Uri url, List<WebCookie> cookies) => [
  for (final c in siteCookies(url, cookies)) c.name,
];

WebCookie _c(String name, String value, {String? domain, String path = '/'}) =>
    WebCookie(
      name,
      value,
      domain: domain,
      path: path,
      expiresDate: 123,
      isSecure: true,
      isHttpOnly: true,
      sameSite: 'Lax',
    );

/// Saves [text] over what the store shows now.
Future<bool> _save(FakeWebCookieStore store, String text) async =>
    saveSiteCookies(
      store,
      _url,
      before: parseCookies(formatCookies(await readSiteCookies(store, _url)))!,
      after: parseCookies(text)!,
      now: _now,
    );

String _jar(FakeWebCookieStore store) =>
    [for (final c in store.cookies) '${c.name}=${c.value}@${c.domain}']
        .join(' ');

/// The Android side of the channel: answers [lines] for `cookies` and records
/// every written line. `clearSite` empties [lines] a little later, or answers
/// false when [clearsSite] is off.
List<String> _android(List<String> lines, {bool clearsSite = true}) {
  const channel = MethodChannel('hilody/web_data');
  final written = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'cookies') return lines;
    if (call.method == 'clearSite') {
      await Future<void>.delayed(Duration.zero);
      if (clearsSite) lines.clear();
      return clearsSite;
    }
    if (call.method == 'setCookie') {
      written.add((call.arguments as Map)['line'] as String);
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return written;
}

/// As Chromium writes it: lower case, a leading dot only on a domain cookie.
const _expires = 'expires=Sat, 01 Jan 2028 00:00:00 GMT';
const _sid =
    'SID=x; domain=.youtube.com; path=/; $_expires; secure; httponly; '
    'partitioned; samesite=none; priority=high';
const _hostSid = 'SID=h; domain=music.youtube.com; path=/; samesite=strict';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('android channel', () {
    const store = WebViewCookieStore();

    test('a changed value keeps every attribute the system wrote', () async {
      final written = _android([_sid, _hostSid]);
      final cookies = await store.get(_url);
      expect(
        [for (final c in cookies) (c.name, c.value, c.domain)],
        [('SID', 'x', '.youtube.com'), ('SID', 'h', 'music.youtube.com')],
      );
      for (final c in cookies) {
        await store.set(_url, c.copy(value: 'new'));
      }
      expect(written, [
        'SID=new; Domain=.youtube.com; Path=/; Secure; HttpOnly; '
            'SameSite=none; $_expires; partitioned; priority=high',
        'SID=new; Path=/; SameSite=strict',
      ]);
    });

    test('a delete names the domain, path and partition', () async {
      final written = _android([_sid, _hostSid]);
      for (final c in await store.get(_url)) {
        await store.delete(_url, c);
      }
      expect(written, [
        'SID=; Domain=.youtube.com; Path=/; Max-Age=-1; Secure; HttpOnly; '
            'Partitioned',
        'SID=; Path=/; Max-Age=-1; Secure; HttpOnly',
      ]);
    });

    test('a WebView without cookie info gives names and values only', () async {
      final written = _android(['a=1==', 'bare']);
      final cookies = await store.get(_url);
      expect(
        [for (final c in cookies) (c.name, c.value, c.hasAttributes)],
        [('a', '1==', false), ('', 'bare', false)],
      );
      await store.set(
        _url,
        WebCookie('n', '1', expiresDate: _now.millisecondsSinceEpoch),
      );
      expect(written, ['n=1; Path=/; Expires=Fri, 01 Jan 2027 00:00:00 GMT']);
    });
  });

  group('android clear all', () {
    test('removes the whole site and reads back after it is done', () async {
      final written = _android([_sid, _hostSid]);
      expect(await clearSiteData(const WebViewCookieStore(), _url), isTrue);
      expect(written, isEmpty);
    });

    test('is not done on a WebView that cannot remove a site', () async {
      final lines = <String>[];
      _android(lines, clearsSite: false);
      expect(await clearSiteData(const WebViewCookieStore(), _url), isFalse);
    });
  });

  group('filter', () {
    test('a suffix of the host name is not its domain', () {
      final url = Uri.parse('https://evilyoutube.com/');
      expect(
        _names(url, const [
          WebCookie('dotted', '', domain: '.youtube.com'),
          WebCookie('bare', '', domain: 'youtube.com'),
        ]),
        isEmpty,
      );
    });

    test('a sub domain takes only the dotted cookies of its parent', () {
      expect(
        _names(_url, const [
          WebCookie('dotted', '', domain: '.YouTube.com'),
          WebCookie('bare', '', domain: 'youtube.com'),
          WebCookie('own', '', domain: 'music.youtube.com'),
          WebCookie('unknown', ''),
          WebCookie('child', '', domain: '.a.music.youtube.com'),
        ]),
        ['dotted', 'own', 'unknown'],
      );
    });

    test('the path matches at a slash only', () {
      final url = Uri.parse('https://a.com/foobar/x');
      expect(
        _names(url, const [
          WebCookie('foo', '', path: '/foo'),
          WebCookie('dir', '', path: '/foobar'),
          WebCookie('slash', '', path: '/foobar/'),
          WebCookie('exact', '', path: '/foobar/x'),
          WebCookie('root', '', path: '/'),
          WebCookie('none', ''),
        ]),
        ['dir', 'slash', 'exact', 'root', 'none'],
      );
    });
  });

  group('parse', () {
    test('takes a pasted header line', () {
      expect(parseCookies(' Cookie: a=1==;\n b = two words ;;\r\n c=; '), [
        ('a', '1=='),
        ('b', 'two words'),
        ('c', ''),
      ]);
      expect(parseCookies('  '), isEmpty);
    });

    test('refuses a part that is not name=value', () {
      expect(parseCookies('no-equals-sign'), isNull);
      expect(parseCookies('a=1; rest'), isNull);
      expect(parseCookies('=v'), isNull);
      expect(parseCookies('a=1\tb'), isNull);
    });

    test('a cookie never prints its value', () {
      expect('${const WebCookie('SID', 'secret')}', isNot(contains('secret')));
    });
  });

  group('save', () {
    test('an unchanged text writes nothing', () async {
      final store = FakeWebCookieStore([
        _c('a', '1'),
        _c('a', '2', domain: '.youtube.com'),
      ]);
      expect(await _save(store, 'a=2; a=1'), isTrue);
      expect(store.writes, isEmpty);
      expect(store.deletes, isEmpty);
    });

    test('a name the user left alone keeps what the site set since', () async {
      final store = FakeWebCookieStore([_c('a', 'rotated'), _c('b', '2')]);
      expect(
        await saveSiteCookies(
          store,
          _url,
          before: const [('a', 'old'), ('b', '2')],
          after: const [('a', 'old'), ('b', '9')],
          now: _now,
        ),
        isTrue,
      );
      expect(_jar(store), 'a=rotated@null b=9@null');
    });

    test('a changed value keeps every attribute', () async {
      final store = FakeWebCookieStore([
        _c('a', '1', domain: '.youtube.com'),
        _c('b', '2'),
      ]);
      expect(await _save(store, 'a=9; b=2'), isTrue);
      final written = store.writes.single;
      expect(
        (
          written.value,
          written.domain,
          written.path,
          written.expiresDate,
          written.isSecure,
          written.isHttpOnly,
          written.sameSite,
        ),
        ('9', '.youtube.com', '/', 123, true, true, 'Lax'),
      );
      expect(store.deletes, isEmpty);
    });

    test('a new cookie is host only, root, secure, for a year', () async {
      final store = FakeWebCookieStore();
      expect(await _save(store, 'n=1'), isTrue);
      final c = store.writes.single;
      expect(
        (c.domain, c.path, c.isSecure, c.expiresDate),
        (null, '/', true, _year),
      );
    });

    test('a name gone from the text is deleted', () async {
      final store = FakeWebCookieStore([
        _c('a', '1', domain: '.youtube.com'),
        _c('b', '2'),
      ]);
      expect(await _save(store, 'b=2'), isTrue);
      expect(_jar(store), 'b=2@null');
    });

    test('an unreported domain is tried on the host and its parents', () async {
      final store = FakeWebCookieStore([const WebCookie('a', '1')])
        ..hiddenDomains['a'] = '.youtube.com'
        ..hidesAttributes = true;
      expect(await _save(store, ''), isTrue);
      expect(store.cookies, isEmpty);
      expect(
        [for (final c in store.deletes) c.domain],
        [null, '.music.youtube.com', '.youtube.com'],
      );
    });

    test('without attributes the old cookie goes before the new', () async {
      final store = FakeWebCookieStore([const WebCookie('a', '1')])
        ..hiddenDomains['a'] = '.youtube.com'
        ..hidesAttributes = true;
      expect(await _save(store, 'a=2'), isTrue);
      expect(_jar(store), 'a=2@null');
    });

    test('two cookies of one name keep their places', () async {
      final store = FakeWebCookieStore([
        _c('a', '1'),
        _c('a', '2', domain: '.youtube.com'),
      ]);
      expect(await _save(store, 'a=9; a=3'), isTrue);
      expect(_jar(store), 'a=9@null a=3@.youtube.com');
    });

    test('the other cookie of the same name survives a delete', () async {
      final store = FakeWebCookieStore([
        const WebCookie('a', 'host', path: '/', isSecure: false),
        _c('a', 'dom', domain: '.youtube.com'),
      ]);
      expect(await _save(store, 'a=dom'), isTrue);
      expect(_jar(store), 'a=dom@.youtube.com');
    });

    test('a delete the system ignores is reported', () async {
      final store = FakeWebCookieStore([_c('a', '1')])..deleteFails = true;
      expect(await _save(store, ''), isFalse);
    });

    test('__Host- has no domain, both prefixes are secure', () async {
      final store = FakeWebCookieStore([
        const WebCookie(
          '__Host-a',
          '1',
          domain: 'music.youtube.com',
          path: '/',
          isSecure: false,
        ),
      ]);
      await saveSiteCookies(
        store,
        _url,
        before: const [('__Host-a', '1')],
        after: const [('__Host-a', '2'), ('__Secure-b', '3')],
        now: _now,
      );
      expect(
        [for (final c in store.writes) (c.name, c.domain, c.path, c.isSecure)],
        [('__Host-a', null, '/', true), ('__Secure-b', null, '/', true)],
      );
    });
  });

  group('clear', () {
    test('takes the cookies and the storage of this site only', () async {
      final store = FakeWebCookieStore([
        _c('a', '1', domain: '.youtube.com'),
        _c('other', '1', domain: '.example.com'),
      ]);
      expect(await clearSiteData(store, _url), isTrue);
      expect(_jar(store), 'other=1@.example.com');
      expect(store.clearedStorage, [_url]);
    });

    test('a system that cannot clear a site is not done', () async {
      final store = FakeWebCookieStore([
        _c('a', '1'),
        _c('other', '1', domain: '.example.com'),
      ])..clearsSite = false;
      expect(await clearSiteData(store, _url), isFalse);
      expect(_jar(store), 'other=1@.example.com');
    });

    test('cookies left behind are reported', () async {
      final store = FakeWebCookieStore([_c('a', '1')])..deleteFails = true;
      expect(await clearSiteData(store, _url), isFalse);
    });
  });
}
