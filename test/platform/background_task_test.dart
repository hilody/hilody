import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/background_task/background_task_channel.dart';
import 'package:hilody/src/platform/data/background_task/background_task_unsupported.dart';
import 'package:hilody/src/platform/domain/background_task.dart';
import 'package:hilody/src/platform/state/background_task_provider.dart';

const _notice = (
  channel: 'Work',
  title: 'Working',
  text: null,
  progress: 0.5,
  busy: false,
  action: 'Stop',
);

const _sent = {
  'channel': 'Work',
  'title': 'Working',
  'text': null,
  'progress': 0.5,
  'busy': false,
  'action': 'Stop',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const method = MethodChannel('hilody/background_task');
  const events = EventChannel('hilody/background_task/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void answer(Future<Object?> Function(MethodCall call)? handler) {
    messenger.setMockMethodCallHandler(
      method,
      handler == null
          ? null
          : (call) {
              calls.add(call);
              return handler(call);
            },
    );
  }

  tearDown(() {
    calls.clear();
    answer(null);
    messenger.setMockStreamHandler(events, null);
  });

  test('sends the notice and gives back the native answer', () async {
    answer((_) async => true);
    final task = ChannelBackgroundTask();

    expect(await task.show(_notice), isTrue);
    await task.end(last: _notice);
    await task.end();
    expect(await task.askForNotices(), isTrue);

    expect(calls.map((c) => c.method), ['show', 'end', 'end', 'askForNotices']);
    expect(calls[0].arguments, _sent);
    expect(calls[1].arguments, {'last': _sent});
    expect(calls[2].arguments, {'last': null});
  });

  test('false when the native side refuses, fails or is missing', () async {
    final task = ChannelBackgroundTask();
    for (final handler in <Future<Object?> Function(MethodCall)?>[
      (_) async => false,
      (_) async => throw PlatformException(code: 'bad_arguments'),
      null,
    ]) {
      answer(handler);
      expect(await task.show(_notice), isFalse);
      expect(await task.askForNotices(), isFalse);
      await task.end();
    }
  });

  test('events by name; unknown names are dropped', () async {
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          for (final name in ['action', 'nonsense', 'opened', 'timedOut']) {
            sink.success(name);
          }
          sink.endOfStream();
        },
      ),
    );

    expect(
      await ChannelBackgroundTask().events.toList(),
      BackgroundTaskEvent.values,
    );
  });

  test('only Android has the task', () async {
    expect(backgroundTaskFor('android'), isA<ChannelBackgroundTask>());
    for (final os in ['linux', 'ios', 'windows']) {
      final task = backgroundTaskFor(os);
      expect(task, isA<UnsupportedBackgroundTask>(), reason: os);
      expect(task.supported, isFalse);
      expect(await task.show(_notice), isFalse);
      expect(await task.askForNotices(), isFalse);
      await task.end(last: _notice);
      expect(await task.events.toList(), isEmpty);
    }
  });
}
