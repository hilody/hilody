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

  group('answers', () {
    setUp(() async => rig = await ProxyRig.start(body: body));

    test('no Range: 200 with the whole body and its length', () async {
      final a = await rig.get(await openedUrl(rig));
      expect(a.status, 200);
      expect(a.body, body);
      expect(a.headers['content-length'], '10000');
      expect(a.headers['accept-ranges'], 'bytes');
      expect(a.headers['content-type'], 'audio/mpeg');
      expect(a.headers['cache-control'], 'no-store');
      expect(a.headers.containsKey('content-range'), isFalse);
      expect(a.hasHeaderStartingWith('access-control-'), isFalse);
    });

    test('bytes=0- is 206 0-(total-1)/total', () async {
      final a = await rig.get(await openedUrl(rig), range: 'bytes=0-');
      expect(a.status, 206);
      expect(a.headers['content-range'], 'bytes 0-9999/10000');
      expect(a.body, body);
    });

    test('bytes=100-199 is exactly those bytes', () async {
      final a = await rig.get(await openedUrl(rig), range: 'bytes=100-199');
      expect(a.status, 206);
      expect(a.headers['content-range'], 'bytes 100-199/10000');
      expect(a.headers['content-length'], '100');
      expect(a.body, body.sublist(100, 200));
    });

    test('a range across the head and the chunks', () async {
      final a = await rig.get(await openedUrl(rig), range: 'bytes=500-9000');
      expect(a.body, body.sublist(500, 9001));
    });

    test('a suffix range', () async {
      final a = await rig.get(await openedUrl(rig), range: 'bytes=-50');
      expect(a.status, 206);
      expect(a.headers['content-range'], 'bytes 9950-9999/10000');
      expect(a.body, body.sublist(9950));
    });

    test('past the end is 416 bytes */total', () async {
      final a = await rig.get(await openedUrl(rig), range: 'bytes=10000-');
      expect(a.status, 416);
      expect(a.headers['content-range'], 'bytes */10000');
      expect(a.body, isEmpty);
    });

    test('several ranges are 416 without an upstream request', () async {
      final u = await openedUrl(rig);
      final before = rig.w.fixture.requests.length;
      final a = await rig.get(u, range: 'bytes=0-1,5-6');
      expect(a.status, 416);
      expect(a.headers['content-range'], 'bytes */10000');
      expect(rig.w.fixture.requests.length, before);
    });

    test(
      'HEAD has the headers of the GET, no body, no upstream request',
      () async {
        final u = await openedUrl(rig);
        final before = rig.w.fixture.requests.length;
        final head = await rig.get(u, method: 'HEAD', range: 'bytes=10-19');
        final get = await rig.get(u, range: 'bytes=10-19');
        expect(head.status, 206);
        expect(head.body, isEmpty);
        for (final h in ['content-type', 'content-length', 'content-range']) {
          expect(head.headers[h], get.headers[h]);
        }
        expect(head.headers['content-length'], '10');
        final plain = await rig.get(u, method: 'HEAD');
        expect(plain.status, 200);
        expect(plain.headers['content-length'], '10000');
        // Only the GET reached upstream: the bytes 10-19 are in the head.
        expect(rig.w.fixture.requests.length, before);
      },
    );

    test(
      'the type comes from the sniff, not from the plugin or upstream',
      () async {
        rig.w.scriptStream(mime: 'audio/mp4');
        final a = await rig.get(await openedUrl(rig));
        expect(a.headers['content-type'], 'audio/mpeg');
      },
    );

    test(
      'a GET with a Range header is 206 even when it asks for all',
      () async {
        final a = await rig.get(await openedUrl(rig), range: 'bytes=0-9999');
        expect(a.status, 206);
      },
    );
  });

  group('logs', () {
    setUp(() async => rig = await ProxyRig.start(body: body));

    test('the lines carry the install id, status and counts only', () async {
      final u = await openedUrl(rig);
      await rig.get(u, range: 'bytes=0-9');
      await rig.raw(u.path, host: 'evil.example');
      await rig.get(u, range: 'bytes=99999-');
      final lines = logs.messages;
      expect(lines, contains('GET ${rig.w.installId} 206 0-9/10000'));
      expect(lines, contains('GET ${rig.w.installId} 416 */10000'));
    });
  });
}
