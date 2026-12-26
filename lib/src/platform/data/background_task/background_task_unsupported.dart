import '../../domain/background_task.dart';

/// Linux, iOS and other systems: there is no such task.
class UnsupportedBackgroundTask implements BackgroundTask {
  const UnsupportedBackgroundTask();

  @override
  bool get supported => false;

  @override
  Future<bool> show(BackgroundNotice notice) async => false;

  @override
  Future<void> end({BackgroundNotice? last}) async {}

  @override
  Future<bool> askForNotices() async => false;

  @override
  Stream<BackgroundTaskEvent> get events => const Stream.empty();
}
