import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/body_pump.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../online/proxy/support/pump_harness.dart';

/// The record is written before the response ends short, so a client that
/// sees the end and asks `failureOf` always finds it.
void main() {
  final pr = PumpHarness();

  setUp(() => pr.start(limits: stallLimits));
  tearDown(pr.close);

  /// Drains [pump] and returns what `failureOf` held at the first error or
  /// done event, read synchronously in the listener.
  Future<RemoteFailure?> failureAtEnd(Uri u, BodyPump pump) {
    final seen = Completer<RemoteFailure?>();
    void ended() {
      if (!seen.isCompleted) seen.complete(pr.w.failureOf(u));
    }

    pump.stream.listen((_) {}, onError: (Object _) => ended(), onDone: ended);
    return seen.future;
  }

  test('a stall cut is recorded before the body ends', () async {
    final u = await pr.opened();
    pr.w.fixture.stallAfter = 100;
    final f = await failureAtEnd(u, pr.pumpOf(u));
    expect(f?.code, 'stall');
    expect(f?.kind, RemoteFailureKind.busy);
  });

  test('a dropped upstream cut is recorded before the body ends', () async {
    final u = await pr.opened();
    pr.w.fixture.failStatus(503);
    final f = await failureAtEnd(u, pr.pumpOf(u));
    expect(f?.code, 'http-503');
  });

  test('a body that reaches the end of the file clears an older cut', () async {
    final u = await pr.opened();
    pr.w.fixture.stallAfter = 100;
    final cutBody = await pr.drain(pr.pumpOf(u));
    expect(cutBody.cut, isTrue);
    expect(pr.w.failureOf(u), isNotNull);
    pr.w.fixture.stallAfter = null;
    final tail = pr.pumpOf(u, from: pr.body.length - 2048);
    final got = await pr.drain(tail);
    expect(got.cut, isFalse);
    expect(got.bytes, Uint8List.sublistView(pr.body, pr.body.length - 2048));
    expect(pr.w.failureOf(u), isNull);
  });

  test('a body that stops short of the last byte clears nothing', () async {
    final u = await pr.opened();
    pr.w.fixture.stallAfter = 100;
    await pr.drain(pr.pumpOf(u));
    pr.w.fixture.stallAfter = null;
    final got = await pr.drain(pr.pumpOf(u, from: 5000, end: 6999));
    expect(got.cut, isFalse);
    expect(pr.w.failureOf(u), isNotNull);
  });
}
