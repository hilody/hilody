import 'package:flutter_test/flutter_test.dart';

import 'support/proxy_rig.dart';
import 'support/rig_checks.dart';
import 'support/sniff_bytes.dart';

void main() {
  late ProxyRig rig;
  final logs = RigLogs();
  final body = mp3Stream(10000);

  setUp(logs.start);
  tearDown(() => logs.stopAndCheck(rig));

  String pathOf(
    Uri u, {
    String? token,
    String kind = 'source-plugin',
    String? gen,
    List<String>? replace,
  }) {
    final s = u.pathSegments.toList();
    if (token != null) s[0] = token;
    s[1] = kind;
    if (gen != null) s[3] = gen;
    return '/${(replace ?? s).join('/')}';
  }

  group('refusals (before any upstream byte)', () {
    setUp(() async => rig = await ProxyRig.start(body: body));

    test(
      'a wrong Host, a missing Host and forwarded headers are 404',
      () async {
        final u = await openedUrl(rig);
        final good = '127.0.0.1:${rig.port}';
        for (final (host, extra) in <(String?, List<String>)>[
          ('evil.example', const []),
          ('localhost:${rig.port}', const []),
          ('127.0.0.1', const []),
          (null, const []),
          ('evil.example', ['X-Forwarded-Host: $good']),
          (good, ['X-Forwarded-Host: $good']),
          (good, ['x-forwarded-for: 1.2.3.4']),
        ]) {
          final a = await rig.raw(u.path, host: host, extra: extra);
          expectRefusal(a, 404);
        }
        // The same request with the right Host is served.
        expect((await rig.raw(u.path, host: good)).status, 200);
      },
    );

    test('an absolute-form target and a //host target are 404', () async {
      final u = await openedUrl(rig);
      final good = '127.0.0.1:${rig.port}';
      expectRefusal(await rig.raw('http://$good${u.path}', host: good), 404);
      expectRefusal(
        await rig.raw('http://evil.example${u.path}', host: good),
        404,
      );
      expectRefusal(await rig.raw('//evil.example${u.path}', host: good), 404);
    });

    test('other methods are 405 without CORS headers', () async {
      final u = await openedUrl(rig);
      final good = '127.0.0.1:${rig.port}';
      for (final m in ['POST', 'PUT', 'OPTIONS', 'DELETE']) {
        expectRefusal(await rig.raw(u.path, host: good, method: m), 405);
      }
    });

    test('a bad, short or extended token is 404', () async {
      final u = await openedUrl(rig);
      final good = '127.0.0.1:${rig.port}';
      final t = rig.w.token.value;
      for (final bad in [
        'x' * 43,
        t.substring(1),
        '${t}a',
        t.toUpperCase(),
        '',
      ]) {
        final path = bad.isEmpty
            ? pathOf(u, replace: u.pathSegments.skip(1).toList())
            : pathOf(u, token: bad);
        expectRefusal(await rig.raw(path, host: good), 404);
      }
    });

    test('other shapes of path are 404', () async {
      final u = await openedUrl(rig);
      final good = '127.0.0.1:${rig.port}';
      final s = u.pathSegments;
      final paths = [
        '/${s.sublist(0, 4).join('/')}',
        '/${[...s, 'extra'].join('/')}',
        pathOf(u, kind: 'other-kind'),
        '${u.path}?x=1',
        '${u.path}?',
        pathOf(u, gen: '${rig.w.gen + 1}'),
        pathOf(u, gen: '0${rig.w.gen}'),
        '${u.path}/',
      ];
      for (final p in paths) {
        expectRefusal(await rig.raw(p, host: good), 404);
      }
    });

    test(
      'a URL that was never opened is 404, and nothing is recorded',
      () async {
        final u = rig.url(item: 'never');
        final before = rig.w.fixture.requests.length;
        expectRefusal(await rig.get(u), 404);
        expectRefusal(await rig.get(u, method: 'HEAD'), 404);
        expect(rig.w.fixture.requests.length, before);
        expect(rig.w.failureOf(u), isNull);
      },
    );

    test('escapes are normalised before the matcher: one identity', () async {
      final u = await openedUrl(rig, item: 'a/b');
      final good = '127.0.0.1:${rig.port}';
      expect(u.path, contains('%2F'));
      // A literal slash makes six segments.
      expectRefusal(
        await rig.raw(u.path.replaceAll('%2F', '/'), host: good),
        404,
      );
      // dart:io writes `%2f` as `%2F` and `%2D` as `-` before the matcher
      // sees the path, so these name the same item, not another one. A path
      // that re-encodes differently is refused by the matcher itself
      // (`proxy_paths_test.dart`, built from decoded segments).
      for (final spelled in [
        u.path.replaceAll('%2F', '%2f'),
        u.path.replaceFirst('source-plugin', 'source%2Dplugin'),
      ]) {
        expect((await rig.raw(spelled, host: good)).status, 200);
      }
      // The id of another item is not that item.
      expectRefusal(
        await rig.raw(u.path.replaceAll('b', 'c'), host: good),
        404,
      );
    });
  });
}
