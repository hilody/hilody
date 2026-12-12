import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:kanaru/src/platform/data/system_audio/android_system_audio.dart';
import 'package:kanaru/src/platform/data/system_audio/no_system_audio.dart';
import 'package:kanaru/src/platform/domain/system_audio.dart';
import 'package:kanaru/src/platform/state/system_audio_provider.dart';

Map<String, Object?> message({
  int index = 7,
  int min = 0,
  int max = 15,
  bool muted = false,
  bool fixed = false,
  Object? output = const {'kind': 'speaker'},
}) => {
  'index': index,
  'min': min,
  'max': max,
  'muted': muted,
  'fixed': fixed,
  'output': output,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const method = MethodChannel('kanaru/system_audio');
  const events = EventChannel('kanaru/system_audio/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> calls;
  late int listens;
  late int cancels;
  MockStreamHandlerEventSink? sink;
  Map<String, Object?> initial = message();
  late AndroidSystemAudio audio;

  void answer(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(method, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  setUp(() {
    calls = [];
    listens = 0;
    cancels = 0;
    sink = null;
    initial = message();
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          listens++;
          sink = events;
          events.success(initial);
        },
        onCancel: (arguments) {
          cancels++;
          sink = null;
        },
      ),
    );
    audio = AndroidSystemAudio();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(method, null);
    messenger.setMockStreamHandler(events, null);
  });

  group('state mapping', () {
    test('every output kind', () {
      const expected = {
        'speaker': SystemAudioOutputKind.speaker,
        'wired': SystemAudioOutputKind.wired,
        'bluetooth': SystemAudioOutputKind.bluetooth,
        'usb': SystemAudioOutputKind.usb,
        'hdmi': SystemAudioOutputKind.hdmi,
        'other': SystemAudioOutputKind.other,
        'something new': SystemAudioOutputKind.other,
      };
      expected.forEach((name, kind) {
        final state = systemAudioStateOf(message(output: {'kind': name}));
        expect(state!.output.kind, kind, reason: name);
      });
      expect(
        systemAudioStateOf(message(output: {'kind': null}))!.output.kind,
        SystemAudioOutputKind.other,
      );
    });

    test('fields and a trimmed name', () {
      final state = systemAudioStateOf(
        message(
          index: 3,
          min: 1,
          max: 25,
          muted: true,
          fixed: true,
          output: {'kind': 'bluetooth', 'name': '  Buds  '},
        ),
      );
      expect(
        state,
        const SystemAudioState(
          index: 3,
          min: 1,
          max: 25,
          muted: true,
          fixed: true,
          output: SystemAudioOutput(
            kind: SystemAudioOutputKind.bluetooth,
            name: 'Buds',
          ),
        ),
      );
    });

    test('an empty name is no name', () {
      expect(
        systemAudioStateOf(message(output: {'kind': 'wired', 'name': '  '}))!
            .output
            .name,
        isNull,
      );
    });

    test('malformed messages give null', () {
      final bad = <Object?>[
        null,
        'x',
        42,
        <String, Object?>{},
        message()..remove('index'),
        message()..['index'] = '7',
        message()..['max'] = null,
        message()..['muted'] = 1,
        message()..['fixed'] = null,
        message(output: null),
        message(output: 'speaker'),
        message(output: {'kind': 'wired', 'name': 5}),
        message(min: 5, max: 2),
      ];
      for (final m in bad) {
        expect(systemAudioStateOf(m), isNull, reason: '$m');
      }
    });

    test('an index outside min..max is clamped', () {
      expect(systemAudioStateOf(message(index: 0, min: 1))!.index, 1);
      expect(systemAudioStateOf(message(index: 40))!.index, 15);
      expect(systemAudioStateOf(message(index: 15))!.index, 15);
    });

    test('states compare by value', () {
      expect(systemAudioStateOf(message()), systemAudioStateOf(message()));
      expect(
        systemAudioStateOf(message()).hashCode,
        systemAudioStateOf(message()).hashCode,
      );
      expect(
        systemAudioStateOf(message()),
        isNot(systemAudioStateOf(message(index: 8))),
      );
    });
  });

  group('commands', () {
    test('send the arguments and return the state read back', () async {
      answer((call) async => message(index: 9));
      expect((await audio.setVolume(12))!.index, 9);
      expect(calls.last.method, 'setVolume');
      expect(calls.last.arguments, {'index': 12});

      answer((call) async => message(index: 4, muted: true));
      final stepped = await audio.step(-1);
      expect(stepped!.index, 4);
      expect(stepped.muted, isTrue);
      expect(calls.last.method, 'step');
      expect(calls.last.arguments, {'delta': -1});

      await audio.setMuted(false);
      expect(calls.last.method, 'setMuted');
      expect(calls.last.arguments, {'muted': false});
    });

    test('a failure keeps the last state, null when there was none', () async {
      answer((_) async => throw PlatformException(code: 'denied'));
      expect(await audio.setVolume(3), isNull);
      answer((_) async => message(index: 5));
      expect((await audio.setVolume(5))!.index, 5);
      answer((_) async => throw PlatformException(code: 'denied'));
      expect((await audio.step(1))!.index, 5);
      answer((_) async => 'garbage');
      expect((await audio.setMuted(true))!.index, 5);
      messenger.setMockMethodCallHandler(method, null);
      expect((await audio.setMuted(true))!.index, 5);
    });

    test('panel and switcher never throw', () async {
      answer((_) async => true);
      await audio.showVolumePanel();
      expect(calls.last.method, 'showVolumePanel');
      expect(await audio.openOutputSwitcher(), isTrue);
      answer((_) async => null);
      expect(await audio.openOutputSwitcher(), isFalse);
      answer((_) async => throw PlatformException(code: 'x'));
      await audio.showVolumePanel();
      expect(await audio.openOutputSwitcher(), isFalse);
      messenger.setMockMethodCallHandler(method, null);
      await audio.showVolumePanel();
      expect(await audio.openOutputSwitcher(), isFalse);
    });
  });

  group('watch', () {
    test('delivers the state on listen and every change', () async {
      final seen = <SystemAudioState>[];
      final sub = audio.watch().listen(seen.add);
      await pumpEventQueue();
      sink!.success(message(index: 8));
      await pumpEventQueue();
      expect(seen.map((s) => s.index), [7, 8]);
      await sub.cancel();
    });

    test('equal consecutive states and malformed ones are dropped', () async {
      final seen = <SystemAudioState>[];
      final sub = audio.watch().listen(seen.add);
      await pumpEventQueue();
      sink!.success(message());
      sink!.success('garbage');
      sink!.success(message(index: 8));
      sink!.success(message(index: 8));
      sink!.success(message(index: 7));
      await pumpEventQueue();
      expect(seen.map((s) => s.index), [7, 8, 7]);
      await sub.cancel();
    });

    test('a second listener gets the current state at once', () async {
      final first = <SystemAudioState>[];
      final second = <SystemAudioState>[];
      final a = audio.watch().listen(first.add);
      await pumpEventQueue();
      sink!.success(message(index: 11));
      await pumpEventQueue();
      final b = audio.watch().listen(second.add);
      await pumpEventQueue();
      expect(second.map((s) => s.index), [11]);
      expect(listens, 1);
      sink!.success(message(index: 12));
      await pumpEventQueue();
      expect(first.map((s) => s.index), [7, 11, 12]);
      expect(second.map((s) => s.index), [11, 12]);
      await a.cancel();
      await b.cancel();
    });

    test('the native side is cancelled after the last listener', () async {
      final a = audio.watch().listen((_) {});
      final b = audio.watch().listen((_) {});
      await pumpEventQueue();
      await a.cancel();
      await pumpEventQueue();
      expect(cancels, 0);
      await b.cancel();
      await pumpEventQueue();
      expect(cancels, 1);
    });

    test('a listener after a full cancel starts from fresh state', () async {
      final a = audio.watch().listen((_) {});
      await pumpEventQueue();
      sink!.success(message(index: 2));
      await pumpEventQueue();
      await a.cancel();
      await pumpEventQueue();

      initial = message(index: 14);
      final seen = <SystemAudioState>[];
      final b = audio.watch().listen(seen.add);
      await pumpEventQueue();
      expect(seen.map((s) => s.index), [14]);
      expect(listens, 2);
      await b.cancel();
    });

    test('a native error does not end the stream', () async {
      final seen = <SystemAudioState>[];
      final sub = audio.watch().listen(seen.add);
      await pumpEventQueue();
      sink!.error(code: 'boom', message: 'Pixel Buds');
      sink!.success(message(index: 1));
      await pumpEventQueue();
      expect(seen.map((s) => s.index), [7, 1]);
      await sub.cancel();
    });

    test('listening again right after a cancel works', () async {
      final a = audio.watch().listen((_) {});
      await pumpEventQueue();
      initial = message(index: 3);
      final seen = <SystemAudioState>[];
      final cancelled = a.cancel();
      final b = audio.watch().listen(seen.add);
      await cancelled;
      await pumpEventQueue();
      expect(seen.map((s) => s.index), [3]);
      sink!.success(message(index: 4));
      await pumpEventQueue();
      expect(seen.map((s) => s.index), [3, 4]);
      await b.cancel();
    });

    test('no log record holds a device name', () async {
      final records = <LogRecord>[];
      final previous = Logger.root.level;
      Logger.root.level = Level.ALL;
      final logs = Logger.root.onRecord.listen(records.add);
      addTearDown(() {
        logs.cancel();
        Logger.root.level = previous;
      });
      final sub = audio.watch().listen((_) {});
      await pumpEventQueue();
      sink!.error(code: 'boom', message: 'Pixel Buds');
      sink!.success(
        message(output: {'kind': 'bluetooth', 'name': 'Pixel Buds', 'x': 1})
          ..['index'] = 'bad',
      );
      answer(
        (_) async =>
            throw PlatformException(code: 'denied', message: 'Pixel Buds'),
      );
      await audio.setVolume(3);
      answer(
        (_) async =>
            message(output: {'kind': 'bluetooth', 'name': 'Pixel Buds'})
              ..['max'] = null,
      );
      await audio.step(1);
      await pumpEventQueue();
      expect(records, isNotEmpty);
      for (final r in records) {
        expect(
          '${r.message} ${r.error} ${r.stackTrace}',
          isNot(contains('Pixel Buds')),
        );
      }
      await sub.cancel();
    });
  });

  group('platform choice', () {
    test('only android has system audio', () {
      expect(systemAudioFor('android'), isA<AndroidSystemAudio>());
      for (final os in ['linux', 'ios', 'macos', 'windows', 'fuchsia']) {
        expect(systemAudioFor(os), isA<NoSystemAudio>(), reason: os);
      }
    });

    test('NoSystemAudio is not available and calls nothing', () async {
      answer((_) async => message());
      const none = NoSystemAudio();
      expect(none.available, isFalse);
      expect(await none.watch().toList(), isEmpty);
      expect(await none.setVolume(3), isNull);
      expect(await none.step(1), isNull);
      expect(await none.setMuted(true), isNull);
      await none.showVolumePanel();
      expect(await none.openOutputSwitcher(), isFalse);
      expect(calls, isEmpty);
      expect(listens, 0);
    });

    test('the provider gives NoSystemAudio under flutter test', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final audio = container.read(systemAudioProvider);
      expect(audio, isA<NoSystemAudio>());
      expect(audio.available, isFalse);
    });
  });
}
