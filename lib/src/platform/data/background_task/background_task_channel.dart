import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../domain/background_task.dart';

final _log = Logger('platform.background_task');

/// Android: the method channel `hilody/background_task` and its `/events`
/// channel (`BackgroundTaskChannel.kt`, `BackgroundTaskService.kt`). A refusing
/// or missing native side answers false.
class ChannelBackgroundTask implements BackgroundTask {
  ChannelBackgroundTask({MethodChannel? channel, EventChannel? eventChannel})
    : _channel = channel ?? const MethodChannel('hilody/background_task'),
      _eventChannel =
          eventChannel ?? const EventChannel('hilody/background_task/events');

  final MethodChannel _channel;
  final EventChannel _eventChannel;

  @override
  bool get supported => true;

  @override
  Future<bool> show(BackgroundNotice notice) => _ask('show', _map(notice));

  @override
  Future<void> end({BackgroundNotice? last}) async {
    await _ask('end', {'last': last == null ? null : _map(last)});
  }

  @override
  Future<bool> askForNotices() => _ask('askForNotices');

  // One stream for all listeners: a second receiveBroadcastStream would take
  // the native handler from the first.
  @override
  late final Stream<BackgroundTaskEvent> events = _eventChannel
      .receiveBroadcastStream()
      .map((name) => BackgroundTaskEvent.values.asNameMap()[name])
      .where((event) => event != null)
      .cast<BackgroundTaskEvent>();

  Future<bool> _ask(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<bool>(method, arguments) ?? false;
    } on PlatformException catch (e) {
      _log.fine('$method failed: ${e.code}');
    } on MissingPluginException {
      _log.fine('$method unavailable');
    }
    return false;
  }

  static Map<String, Object?> _map(BackgroundNotice notice) => {
    'channel': notice.channel,
    'title': notice.title,
    'text': notice.text,
    'progress': notice.progress,
    'busy': notice.busy,
    'action': notice.action,
  };
}
