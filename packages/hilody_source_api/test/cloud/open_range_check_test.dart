import 'dart:math' show min;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';

const _bytes = [1, 2, 3, 4, 5, 6, 7, 8];

enum _Fault { none, total, short, start, gzip, status416, uncut, endless }

class _Memory implements StorageProvider {
  _Memory(this.fault);
  final _Fault fault;

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    final pastEnd = start >= _bytes.length;
    if (pastEnd && fault != _Fault.status416) {
      return const Err(SourceError(SourceErrorKind.protocol, statusCode: 416));
    }
    final from = fault == _Fault.start && start > 0 ? start - 1 : start;
    final last = _bytes.length - 1;
    final asked = endInclusive ?? last;
    final to = fault == _Fault.uncut ? asked : min(asked, last);
    final total = _bytes.length + (fault == _Fault.total ? 1 : 0);
    var body = pastEnd ? <int>[] : _bytes.sublist(from, min(to, last) + 1);
    if (fault == _Fault.short) body = body.sublist(0, body.length - 1);
    return Ok(
      SourceStreamResponse(
        status: pastEnd ? 416 : 206,
        headers: {
          'content-range': 'bytes $from-$to/$total',
          if (fault == _Fault.gzip) 'content-encoding': 'gzip',
        },
        body: fault == _Fault.endless
            ? Stream.periodic(Duration.zero, (_) => body)
            : Stream.value(body),
        close: () {},
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a provider that keeps the contract passes', () async {
    await checkOpenRange(_Memory(_Fault.none), 'a', _bytes);
  });

  for (final (fault, message) in [
    (_Fault.total, 'got "bytes 0-7/9"'),
    (_Fault.short, 'body has 7 bytes, wanted 8'),
    (_Fault.start, 'got "bytes 3-7/8"'),
    (_Fault.gzip, 'Content-Encoding gzip'),
    (_Fault.status416, 'an Ok has status 200 or 206, got 416'),
    (_Fault.uncut, 'got "bytes 4-9/8"'),
    (_Fault.endless, 'body is longer than asked'),
  ]) {
    test('a ${fault.name} fault is named', () async {
      await expectLater(
        checkOpenRange(_Memory(fault), 'a', _bytes),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    });
  }
}
