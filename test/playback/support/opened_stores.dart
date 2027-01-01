import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';

/// The stream stores a container opened (pass it in `observers`). A container
/// closes its store without waiting and closing still writes, so a test waits
/// for [close] before it deletes the folder.
final class OpenedStores extends ProviderObserver {
  final _stores = <StreamStore>[];

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    if (value is StreamStore) _stores.add(value);
  }

  Future<void> close() async {
    for (final store in _stores) {
      await store.close();
    }
  }
}
