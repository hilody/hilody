import '../../domain/background_task.dart';

/// Linux, iOS and other systems: there is no such task.
class UnsupportedBackgroundTasks implements BackgroundTasks {
  final _tasks = <String, BackgroundTask>{};

  @override
  bool get supported => false;

  @override
  BackgroundTask task(String id, {required BackgroundWork work}) =>
      _tasks.putIfAbsent(id, _UnsupportedTask.new);

  @override
  Future<bool> askForNotices() async => false;
}

class _UnsupportedTask implements BackgroundTask {
  @override
  Future<bool> show(BackgroundNotice notice) async => false;

  @override
  Future<void> end({BackgroundNotice? last}) async {}

  @override
  Stream<BackgroundTaskEvent> get events => const Stream.empty();
}
