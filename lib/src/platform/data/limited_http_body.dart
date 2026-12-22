import 'dart:io';

/// Release the connection without consuming the body.
Future<void> discardBody(HttpClientResponse response) async {
  final sub = response.listen((_) {}, onError: (_) {});
  await sub.cancel();
}

/// Both consumers cancel on the first error. Mapping keeps pause, resume and
/// cancellation connected to the socket even during a backpressured file write.
Stream<List<int>> limitedHttpBody(
  HttpClientResponse response,
  int maxBytes,
  Object tooLarge,
) {
  if (response.contentLength > maxBytes) {
    return Stream.fromFuture(
      discardBody(response).then<List<int>>((_) => throw tooLarge),
    );
  }
  var remaining = maxBytes;
  return response.map((chunk) {
    remaining -= chunk.length;
    if (remaining < 0) throw tooLarge;
    return chunk;
  });
}
