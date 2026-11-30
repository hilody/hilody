import 'package:shelf/shelf.dart';

import 'media_sniff.dart' show contentTypeOf;

/// shelf writes the body as it comes instead of collecting it.
const _noBuffer = {'shelf.io.buffer_output': false};

/// An answer with no body and no header a browser could use.
Response emptyAnswer(int status) =>
    Response(status, headers: const {'cache-control': 'no-store'});

/// `416` for a body of [total] bytes.
Response unsatisfiableAnswer(int total) => Response(
  416,
  headers: {
    'content-range': 'bytes */$total',
    'content-length': '0',
    'accept-ranges': 'bytes',
    'cache-control': 'no-store',
  },
);

/// The headers of a served range. The type comes from the sniff, never from
/// the upstream; `content-length` is always sent, so a body that ends short
/// is a broken response and not a clean end.
Map<String, String> mediaHeaders({
  required String format,
  required int start,
  required int end,
  required int total,
  required bool partial,
}) => {
  'content-type': contentTypeOf(format),
  'content-length': '${end - start + 1}',
  'accept-ranges': 'bytes',
  if (partial) 'content-range': 'bytes $start-$end/$total',
  'cache-control': 'no-store',
};

/// A served range: [body] null answers a `HEAD`. The empty stream (not an
/// empty body) keeps the `content-length` of the range.
Response mediaAnswer(
  int status,
  Map<String, String> headers,
  Stream<List<int>>? body,
) => Response(
  status,
  headers: headers,
  body: body ?? const Stream<List<int>>.empty(),
  context: _noBuffer,
);
