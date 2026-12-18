import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/load_failure_guard.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:logging/logging.dart';

EngineMedia _media(int id) => EngineMedia(
  EngineToken(entryId: id, generation: 1, handoff: id),
  '/music/$id.mp3',
);

void main() {
  test('a body that completes emits nothing', () async {
    final events = <EngineEvent>[];
    var failed = false;
    await guardLoad(
      current: _media(1),
      emit: events.add,
      onFailed: () => failed = true,
      body: () async {},
    );
    expect(events, isEmpty);
    expect(failed, isFalse);
  });

  test(
    'a throwing body fails the current token and resets the engine',
    () async {
      final events = <EngineEvent>[];
      var failed = false;
      final cur = _media(1);
      await guardLoad(
        current: cur,
        emit: events.add,
        onFailed: () => failed = true,
        body: () async => throw StateError('open failed'),
      );
      expect(failed, isTrue);
      expect((events.single as EngineFailed).token, cur.token);
    },
  );

  test(
    'logs only the error type without leaking paths or credentials',
    () async {
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(sub.cancel);

      final err = Exception(
        'open /storage/emulated/0/Music/a.mp3 via '
        'https://music.example/rest/stream?u=x&t=SECRET',
      );
      await guardLoad(
        current: _media(1),
        emit: (_) {},
        onFailed: () {},
        body: () async => throw err,
      );

      final guardLogs = records
          .where((r) => r.loggerName == 'LoadFailureGuard')
          .toList();
      expect(guardLogs, hasLength(1));
      expect(guardLogs.single.message, isNot(contains('/storage/emulated')));
      expect(guardLogs.single.message, isNot(contains('SECRET')));
      expect(guardLogs.single.message, contains('${err.runtimeType}'));
      expect(guardLogs.single.error, same(err));
    },
  );
}
