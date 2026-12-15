import 'dart:typed_data';

/// A hit supplies consecutive bytes starting at the requested offset.
/// Keys identify one playthrough and never contain the upstream URL.
abstract interface class StreamCache {
  Uint8List? lookup(Object key, int offset);
  void offer(Object key, int offset, Uint8List bytes);
}

class NoStreamCache implements StreamCache {
  const NoStreamCache();

  @override
  Uint8List? lookup(Object key, int offset) => null;

  @override
  void offer(Object key, int offset, Uint8List bytes) {}
}
