import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../domain/background_task.dart';

final _log = Logger('platform.background_task');

/// Android: the method channel `hilody/background_task` and its `/events`
/// channel (`BackgroundTaskChannel.kt`, `BackgroundTaskService.kt`). A refusing
/// or missing native side answers false.
class ChannelBackgroundTasks implements BackgroundTasks {
  ChannelBackgroundTasks({MethodChannel? channel, EventChannel? eventChannel})
    : _channel = channel ?? const MethodChannel('hilody/background_task'),
      _eventChannel =
          eventChannel ?? const EventChannel('hilody/background_task/events');

  final MethodChannel _channel;
  final EventChannel _eventChannel;
  final _tasks = <String, _ChannelTask>{};

  // Tasks whose notice was tapped while nobody listened to them.
  final _unheardOpened = <String>{};
  bool _listening = false;

  @override
  bool get supported => true;

  @override
  BackgroundTask task(String id, {required BackgroundWork work}) {
    final task = _tasks.putIfAbsent(id, () => _ChannelTask(this, id, work));
    assert(task._work == work, 'Task $id already does ${task._work.name}');
    return task;
  }

  @override
  Future<bool> askForNotices() => _ask('askForNotices');

  // One native stream for all tasks: a second receiveBroadcastStream would take
  // the native handler from the first.
  void _listen() {
    if (_listening) return;
    _listening = true;
    _eventChannel.receiveBroadcastStream().listen(_dispatch);
  }

  void _dispatch(Object? data) {
    if (data case {'task': final String id, 'event': final String name}) {
      final event = BackgroundTaskEvent.values.asNameMap()[name];
      if (event == null) return;
      final events = _tasks[id]?._events;
      if (events != null && events.hasListener) {
        events.add(event);
      } else if (event == BackgroundTaskEvent.opened) {
        _unheardOpened.add(id);
      }
    }
  }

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
}

class _ChannelTask implements BackgroundTask {
  _ChannelTask(this._tasks, this._id, this._work);

  final ChannelBackgroundTasks _tasks;
  final String _id;
  final BackgroundWork _work;

  // Lives as long as the app, like the task itself.
  late final StreamController<BackgroundTaskEvent> _events =
      StreamController.broadcast(
        onListen: () {
          _tasks._listen();
          if (_tasks._unheardOpened.remove(_id)) {
            _events.add(BackgroundTaskEvent.opened);
          }
        },
      );

  @override
  Stream<BackgroundTaskEvent> get events => _events.stream;

  @override
  Future<bool> show(BackgroundNotice notice) =>
      _tasks._ask('show', {'id': _id, 'work': _work.name, ..._map(notice)});

  @override
  Future<void> end({BackgroundNotice? last}) async {
    await _tasks._ask('end', {
      'id': _id,
      'last': last == null ? null : _map(last),
    });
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
