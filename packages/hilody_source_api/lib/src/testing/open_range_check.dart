import '../../hilody_source_api.dart';

/// Reads [locator] through every case of the `openRange` contract and throws a
/// [StateError] that names the broken rule. [bytes] is the whole file, at
/// least 4 bytes.
Future<void> checkOpenRange(
  StorageProvider provider,
  String locator,
  List<int> bytes,
) async {
  final total = bytes.length;
  for (final (start, end) in [
    (0, null),
    (total ~/ 2, null),
    (total ~/ 4, total ~/ 2),
    (total ~/ 2, total + 1),
    (total, null),
  ]) {
    await _checkRange(provider, locator, bytes, start, end);
  }
}

Future<void> _checkRange(
  StorageProvider provider,
  String locator,
  List<int> bytes,
  int start,
  int? end,
) async {
  final asked = 'bytes=$start-${end ?? ''}';
  Never broken(String rule) => throw StateError('openRange $asked: $rule');
  final total = bytes.length;
  final pastEnd = start >= total;
  final result = await provider.openRange(
    locator,
    start: start,
    endInclusive: end,
    cancel: CancelToken(),
  );
  switch (result) {
    case Err(:final error):
      if (pastEnd && error.statusCode == 416) return;
      broken('Err(${error.kind.name}, status ${error.statusCode})');
    case Ok(value: final response):
      var read = false;
      try {
        final status = response.status;
        if (status != 200 && status != 206) {
          broken('an Ok has status 200 or 206, got $status');
        }
        if (pastEnd && status != 200) {
          broken('past the end must be Err 416 or a 200, got $status');
        }
        final encoding = response.headers['content-encoding'];
        if (encoding != null && encoding.toLowerCase() != 'identity') {
          broken('Content-Encoding $encoding');
        }
        final last = end == null || end >= total ? total - 1 : end;
        if (status == 206) {
          final range = response.headers['content-range'];
          final wanted = 'bytes $start-$last/$total';
          if (range != wanted) {
            broken('Content-Range must be "$wanted", got "$range"');
          }
        }
        read = true;
        final wanted = status == 200 ? bytes : bytes.sublist(start, last + 1);
        final body = <int>[];
        await for (final chunk in response.body) {
          body.addAll(chunk);
          if (body.length > wanted.length) broken('body is longer than asked');
        }
        if (body.length != wanted.length) {
          broken('body has ${body.length} bytes, wanted ${wanted.length}');
        }
        for (var i = 0; i < wanted.length; i++) {
          if (body[i] != wanted[i]) broken('body differs at byte $i');
        }
      } finally {
        if (!read) response.close();
      }
  }
}
