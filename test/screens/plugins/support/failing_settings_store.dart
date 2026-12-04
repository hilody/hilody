import '../../../support/memory_settings_store.dart';

/// A store whose write of [failKey] throws, and that can run [beforeWrite]
/// (an edit made by someone else) just before a given write is saved.
class FailingSettingsStore extends MemorySettingsStore {
  FailingSettingsStore({this.failKey, this.beforeWrite});

  String? failKey;
  final Future<void> Function(String key, Object? value)? beforeWrite;

  @override
  Future<void> write(String key, Object? value) async {
    await beforeWrite?.call(key, value);
    if (key == failKey) throw StateError('store write failed');
    await super.write(key, value);
  }
}
