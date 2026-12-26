import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_key_store.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:logging/logging.dart';

import '../../../support/async_settle.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_upstream.dart';

String _toHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

class _ThrowingHttpClient extends PluginHttpClient {
  @override
  PluginHttpSession newSession(
    PluginHttpRequest request, {
    void Function()? onSending,
  }) {
    throw StateError('boom');
  }
}

void main() {
  late HlsUpstream up;
  late List<LogRecord> records;
  late StreamSubscription<LogRecord> logSub;

  final keyBytes = Uint8List.fromList([
    0xde,
    0xad,
    0xbe,
    0xef,
    0xca,
    0xfe,
    0xba,
    0xbe,
    0x01,
    0x23,
    0x45,
    0x67,
    0x89,
    0xab,
    0xcd,
    0xef,
  ]);
  final keyUri = Uri.parse(
    'https://stream.example.test/secret-key-path?tok=KeySecretToken',
  );

  setUp(() async {
    up = await HlsUpstream.start();
    records = [];
    Logger.root.level = Level.ALL;
    logSub = Logger.root.onRecord.listen(records.add);
  });

  tearDown(() async {
    await logSub.cancel();
    await up.close();
  });

  HlsKeyStore makeStore([ProxyLimits limits = const ProxyLimits()]) =>
      HlsKeyStore(
        client: up.client,
        limits: limits,
        clock: const SystemOpenClock(),
      );

  Future<KeyRead> fetch(
    HlsKeyStore store, {
    Uri? uri,
    CancelToken? cancel,
    Map<String, String> headers = const {'cookie': 'domand_bid=secret'},
    bool Function()? takeRequest,
  }) => store.get(
    uri ?? keyUri,
    headers: headers,
    headerOrigin: 'https://stream.example.test',
    site: testView.site,
    cancel: cancel ?? CancelToken(),
    takeRequest: takeRequest,
  );

  test('concurrent demands share one upstream key fetch', () async {
    up.put('/secret-key-path', keyBytes);
    up.holds['/secret-key-path'] = Completer<void>();
    final store = makeStore();
    var taken = 0;

    final pending = [
      for (var i = 0; i < 5; i++) fetch(store, takeRequest: () => ++taken > 0),
    ];
    await until(
      () => up.hits('/secret-key-path') == 1,
      what: 'single upstream key request',
    );
    up.holds['/secret-key-path']!.complete();

    final results = await Future.wait(pending);
    for (final r in results) {
      expect(r, isA<KeyOk>());
      expect((r as KeyOk).bytes, keyBytes);
    }
    expect(up.hits('/secret-key-path'), 1);
    expect(taken, 1);

    // Subsequent demand is served from cache without another request.
    final cached = await fetch(store, takeRequest: () => ++taken > 0);
    expect((cached as KeyOk).bytes, keyBytes);
    expect(up.hits('/secret-key-path'), 1);
    expect(taken, 1);
  });

  test('15-byte and 17-byte keys are refused as bad-answer', () async {
    final store = makeStore();
    up.put('/key15', Uint8List(15));
    final r15 = await fetch(
      store,
      uri: Uri.parse('https://stream.example.test/key15'),
    );
    expect((r15 as KeyFailed).failure.code, 'bad-answer');

    up.put('/key17', Uint8List(17));
    final r17 = await fetch(
      store,
      uri: Uri.parse('https://stream.example.test/key17'),
    );
    expect((r17 as KeyFailed).failure.code, 'bad-answer');

    final badKeyLogs = records
        .map((r) => r.message)
        .where((m) => m.startsWith('hls bad-key (${testView.installId})'));
    expect(badKeyLogs.length, 2);
  });

  test(
    'key fetch caps requests at 64 bytes and refuses 65-byte bodies',
    () async {
      final store = makeStore();
      up.put('/key65', Uint8List(65));
      final r65 = await fetch(
        store,
        uri: Uri.parse('https://stream.example.test/key65'),
      );
      expect((r65 as KeyFailed).failure.code, 'bad-answer');
      final keyReq = up.requests.lastWhere((r) => r.path == '/key65');
      expect(keyReq.range, 'bytes=0-63');
    },
  );

  test('403 answers with http-403 failure', () async {
    up.answer('/secret-key-path', 403);
    final store = makeStore();
    final r = await fetch(store);
    expect((r as KeyFailed).failure.code, 'http-403');
  });

  test('failures are not cached so the next demand fetches again', () async {
    up.failures['/secret-key-path'] = [503];
    up.put('/secret-key-path', keyBytes);
    final store = makeStore();

    final first = await fetch(store);
    expect((first as KeyFailed).failure.code, 'http-503');
    expect(up.hits('/secret-key-path'), 1);

    final second = await fetch(store);
    expect((second as KeyOk).bytes, keyBytes);
    expect(up.hits('/secret-key-path'), 2);
  });

  test(
    'waiter retries when the first caller cancels the shared fetch',
    () async {
      up.put('/secret-key-path', keyBytes);
      final hold = Completer<void>();
      up.holds['/secret-key-path'] = hold;
      final store = makeStore();
      final cancel1 = CancelToken();
      final cancel2 = CancelToken();

      final first = fetch(store, cancel: cancel1);
      final second = fetch(store, cancel: cancel2);
      await until(
        () => up.hits('/secret-key-path') == 1,
        what: 'first key fetch started',
      );
      // Remove the hold so the retry completes immediately once started.
      up.holds.remove('/secret-key-path');
      cancel1.cancel();
      hold.complete();

      expect(await first, isA<KeyCancelled>());
      final r2 = await second;
      expect(r2, isA<KeyOk>());
      expect((r2 as KeyOk).bytes, keyBytes);
      expect(up.hits('/secret-key-path'), 2);
    },
  );

  test('logs and toString never leak key bytes or key URL', () async {
    up.put('/secret-key-path', keyBytes);
    final store = makeStore();
    final ok = await fetch(store) as KeyOk;
    up.put('/bad-key-path', Uint8List(15));
    await fetch(
      store,
      uri: Uri.parse('https://stream.example.test/bad-key-path?tok=BadTok'),
    );
    up.answer('/forbid-key-path', 403);
    await fetch(
      store,
      uri: Uri.parse('https://stream.example.test/forbid-key-path?tok=ForbTok'),
    );

    final hex = _toHex(keyBytes);
    final b64 = base64.encode(keyBytes);
    final decimalList = keyBytes.toString();
    final decimalCsv = keyBytes.join(', ');
    final decimalCompact = keyBytes.join(',');
    final allText = [
      store.toString(),
      ok.toString(),
      for (final r in records) r.message,
    ];
    for (final text in allText) {
      final lower = text.toLowerCase();
      expect(lower, isNot(contains(hex)));
      expect(text, isNot(contains(b64)));
      expect(text, isNot(contains(decimalList)));
      expect(text, isNot(contains(decimalCsv)));
      expect(text, isNot(contains(decimalCompact)));
      expect(text, isNot(contains('secret-key-path')));
      expect(text, isNot(contains('KeySecretToken')));
      expect(text, isNot(contains('bad-key-path')));
      expect(text, isNot(contains('forbid-key-path')));
      expect(text, isNot(contains('stream.example.test')));
    }
  });

  test('an unexpected throw in the key fetch completes with error instead of hanging', () async {
    final store = HlsKeyStore(
      client: _ThrowingHttpClient(),
      limits: const ProxyLimits(),
      clock: const SystemOpenClock(),
    );
    await expectLater(
      fetch(store).timeout(const Duration(seconds: 2)),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'forget drops the cached key only when given the same key instance',
    () async {
      up.put('/secret-key-path', keyBytes);
      final store = makeStore();

      final first = await fetch(store) as KeyOk;
      expect(first.bytes, keyBytes);
      expect(up.hits('/secret-key-path'), 1);

      final copy = Uint8List.fromList(first.bytes);
      expect(identical(copy, first.bytes), isFalse);
      store.forget(keyUri, copy);

      final stillCached = await fetch(store) as KeyOk;
      expect(identical(stillCached.bytes, first.bytes), isTrue);
      expect(up.hits('/secret-key-path'), 1);

      store.forget(keyUri, first.bytes);
      final refetched = await fetch(store) as KeyOk;
      expect(refetched.bytes, keyBytes);
      expect(up.hits('/secret-key-path'), 2);
    },
  );
}
