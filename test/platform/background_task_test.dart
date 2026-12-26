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

  BackgroundTask task(BackgroundTasks tasks, String id) =>
      tasks.task(id, work: BackgroundWork.transfer);

  test('each task sends its id and gives back the native answer', () async {
    answer((_) async => true);
    final tasks = ChannelBackgroundTasks();
    final a = task(tasks, 'a');
    final b = task(tasks, 'b');

    expect(task(tasks, 'a'), same(a));
    expect(b, isNot(same(a)));
    expect(
      () => tasks.task('a', work: BackgroundWork.serve),
      throwsAssertionError,
    );

    expect(await a.show(_notice), isTrue);
    expect(await b.show(_notice), isTrue);
    await a.end(last: _notice);
    await b.end();
    expect(await tasks.askForNotices(), isTrue);

    expect(calls.map((c) => c.method), [
      'show',
      'show',
      'end',
      'end',
      'askForNotices',
    ]);
    expect(calls[0].arguments, {'id': 'a', 'work': 'transfer', ..._sent});
    expect(calls[1].arguments, {'id': 'b', 'work': 'transfer', ..._sent});
    expect(calls[2].arguments, {'id': 'a', 'last': _sent});
    expect(calls[3].arguments, {'id': 'b', 'last': null});
  });

  test('false when the native side refuses, fails or is missing', () async {
    final tasks = ChannelBackgroundTasks();
    for (final handler in <Future<Object?> Function(MethodCall)?>[
      (_) async => false,
      (_) async => throw PlatformException(code: 'bad_arguments'),
      null,
    ]) {
      answer(handler);
      expect(await task(tasks, 'a').show(_notice), isFalse);
      expect(await tasks.askForNotices(), isFalse);
      await task(tasks, 'a').end();
    }
  });

  group('events', () {
    late MockStreamHandlerEventSink sink;
    var listens = 0;

    // What the native side holds until Dart listens.
    void native(List<(String, String)> held) {
      listens = 0;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (_, s) {
            listens++;
            sink = s;
            for (final (id, name) in held) {
              s.success({'task': id, 'event': name});
            }
          },
        ),
      );
    }

    test('reach their task only; unknown ones are dropped', () async {
      native([]);
      final tasks = ChannelBackgroundTasks();
      final a = <BackgroundTaskEvent>[];
      final b = <BackgroundTaskEvent>[];
      task(tasks, 'a').events.listen(a.add);
      task(tasks, 'b').events.listen(b.add);
      await pumpEventQueue();

      sink.success('opened');
      sink.success({'task': 'a', 'event': 'nonsense'});
      sink.success({'task': 'a', 'event': 'action'});
      sink.success({'task': 'b', 'event': 'timedOut'});
      sink.success({'task': 'a', 'event': 'opened'});
      await pumpEventQueue();

      expect(a, [BackgroundTaskEvent.action, BackgroundTaskEvent.opened]);
      expect(b, [BackgroundTaskEvent.timedOut]);
      expect(listens, 1);
    });

    test('opened waits for its own task, once', () async {
      native([('b', 'opened'), ('b', 'action'), ('c', 'action')]);
      final tasks = ChannelBackgroundTasks();
      final a = <BackgroundTaskEvent>[];
      task(tasks, 'a').events.listen(a.add);
      await pumpEventQueue();
      expect(a, isEmpty);

      final b = <BackgroundTaskEvent>[];
      final first = task(tasks, 'b').events.listen(b.add);
      await pumpEventQueue();
      expect(b, [BackgroundTaskEvent.opened]);

      await first.cancel();
      task(tasks, 'b').events.listen(b.add);
      await pumpEventQueue();
      expect(b, [BackgroundTaskEvent.opened]);

      // A press nobody heard is dropped, not turned into a tap.
      final c = <BackgroundTaskEvent>[];
      task(tasks, 'c').events.listen(c.add);
      await pumpEventQueue();
      expect(c, isEmpty);
    });
  });

  test('only Android has the tasks', () async {
    expect(backgroundTasksFor('android'), isA<ChannelBackgroundTasks>());
    for (final os in ['linux', 'ios', 'windows']) {
      final tasks = backgroundTasksFor(os);
      expect(tasks, isA<UnsupportedBackgroundTasks>(), reason: os);
      expect(tasks.supported, isFalse);
      final a = task(tasks, 'a');
      expect(task(tasks, 'a'), same(a));
      expect(await a.show(_notice), isFalse);
      expect(await tasks.askForNotices(), isFalse);
      await a.end(last: _notice);
      expect(await a.events.toList(), isEmpty);
    }
  });
}
