import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:logging/logging.dart';

import 'server.dart';

void main() {
  late Server s;
  late CancelToken cancel;
  setUp(() {
    s = Server();
    cancel = CancelToken();
  });
  test('login pins a salted token and restored sessions POST forms', () async {
    await s.start((r) {
      if (r.uri.path.endsWith('Extensions.view')) {
        r.response.write(
          File('test/fixtures/subsonic/gonic/getOpenSubsonicExtensions.json')
              .readAsStringSync(),
        );
      } else {
        respond(r, data: {'type': 'gonic', 'serverVersion': '0.22'});
      }
    });
    final info = await s.client.connect(cancel);
    expect(info.serverName, 'gonic');
    expect(info.serverVersion, '0.22');
    expect(s.requests.first.uri.path, '/music/rest/ping.view');
    final salt = s.params.first['s']!;
    expect(salt, matches(RegExp(r'^[0-9a-f]{32}$')));
    final base = {
      'u': 'A+B',
      'c': 'Hilody',
      'v': '1.16.1',
      'f': 'json',
      's': salt,
      't': md5.convert(utf8.encode('päss$salt')).toString(),
    };
    expect(s.params, [base, base]);
    expect(info.auth, {'mode': 'token', 's': salt, 't': base['t']});
    expect(info.toString(), isNot(contains(salt)));
    expect(info.toString(), isNot(contains(base['t']!)));
    final config = s.client.config;
    expect(config['auth'], {'mode': 'token', 's': salt, 't': base['t']});
    expect(config['open_subsonic'], true);
    final restored = SubsonicClient.restore(s.http, s.address, 'A+B', config);
    expect(restored.songLyrics, true);
    await restored.api('getAlbum', args: {'id': 'a +&'}, cancel: cancel);
    expect(s.requests.last.method, 'POST');
    expect(s.requests.last.uri.hasQuery, false);
    expect(
      s.requests.last.headers.contentType?.mimeType,
      'application/x-www-form-urlencoded',
    );
    expect(s.params.last, {...base, 'id': 'a +&'});
  });
  test('separate logins use different salts', () async {
    await s.start((r) => respond(r));
    await s.client.connect(cancel);
    final first = s.params.first['s']!;
    final second = SubsonicClient.login(s.http, s.address, 'A+B', 'päss');
    await second.connect(cancel);
    expect(s.params.last['s']!, isNot(first));
  });
  test('ping error 40 never retries with an encoded password', () async {
    await s.start((r) => respond(r, code: s.requests.length == 1 ? 40 : null));
    await expectLater(
      s.client.connect(cancel),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.authFailed,
        ),
      ),
    );
    expect(s.params, hasLength(1));
    expect(s.params.single, isNot(contains('p')));
  });
  test('only LDAP rejection retries with encoded UTF-8 password', () async {
    await s.start((r) => respond(r, code: s.requests.length == 1 ? 41 : null));
    final info = await s.client.connect(cancel);
    expect(info.auth, {'mode': 'password', 'p': 'enc:70c3a47373'});
    expect(s.params.first.containsKey('p'), false);
    expect(s.params[1]['p'], 'enc:70c3a47373');
    expect(s.params[1].keys, isNot(contains('t')));
    expect(s.params.last, s.params[1]);
    expect(s.client.config['auth'], {
      'mode': 'password',
      'p': 'enc:70c3a47373',
    });
  });
  for (final code in [40, 50, 401, 403, 404, 200]) {
    test(
      'ping failure $code classified without credential leakage or retry',
      () async {
        final logs = <String>[];
        final level = Logger.root.level;
        Logger.root.level = Level.ALL;
        final sub = Logger.root.onRecord.listen(
          (r) => logs.add('${r.message} ${r.error}'),
        );
        addTearDown(() {
          Logger.root.level = level;
          return sub.cancel();
        });
        await s.start((r) {
          if (code < 100) {
            respond(r, code: code);
          } else {
            r.response
              ..statusCode = code
              ..write('<html>t=secret</html>');
          }
        });
        await expectLater(
          s.client.connect(cancel),
          throwsA(
            isA<SourceError>().having(
              (e) => e.kind,
              'kind',
              code == 404 || code == 200
                  ? SourceErrorKind.notThisProtocol
                  : SourceErrorKind.authFailed,
            ),
          ),
        );
        expect(s.requests, hasLength(1));
        expect(logs.join(), contains('ping'));
        for (final secret in [
          't=',
          'p=',
          's=',
          'u=',
          'päss',
          s.params.first['t']!,
          s.params.first['s']!,
        ]) {
          expect(logs.join(), isNot(contains(secret)));
        }
      },
    );
  }
  test("classic server without extension endpoint keeps GET", () async {
    await s.start((r) {
      if (r.uri.path.endsWith("Extensions.view")) {
        r.response.statusCode = 404;
      } else {
        respond(r);
      }
    });
    await s.client.connect(cancel);
    await s.client.api("getAlbum", cancel: cancel);
    expect(s.requests.last.method, "GET");
    expect(s.client.openSubsonic, false);
    expect(s.client.songLyrics, false);
  });
}
