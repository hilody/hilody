import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/data/mpv_options.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:logging/logging.dart';

import '../support/fake_mpv_console.dart';

class _ThrowingSetMpv extends FakeMpvConsole {
  _ThrowingSetMpv(this.name, this.error);
  final String name;
  final Object error;

  @override
  Future<void> set(String name, String value) async {
    sets.add((name, value));
    if (name == this.name) throw error;
    return super.set(name, value);
  }
}

class _ScriptedMpv implements MpvConsole {
  final commands = <List<String>>[];
  final props = <String, String>{'keep-open': 'yes'};
  final ids = <int>[];
  int playingPos = -1;
  bool idle = true;
  bool eofReached = false;
  double? durationSeconds = 180.0;

  /// Where `time-pos` stands at the end; null is unreadable.
  double? endSeconds;

  bool dropAppends = false;
  bool unreadableAppendId = false;
  bool goIdleOnAppend = false;
  bool advanceOnAppend = false;
  bool eofOnAppend = false;

  int _nextId = 10;

  @override
  Future<void> command(List<String> args) async {
    commands.add(args);
    switch (args) {
      case ['loadfile', _, 'replace']:
        ids
          ..clear()
          ..add(_nextId++);
        playingPos = 0;
        idle = false;
        eofReached = false;
      case ['loadfile', _, 'append']:
        if (goIdleOnAppend) {
          ids.add(_nextId++);
          playingPos = -1;
          idle = true;
          return;
        }
        if (dropAppends) return;
        ids.add(_nextId++);
        if (eofOnAppend) eofReached = true;
        if (advanceOnAppend && playingPos >= 0) {
          playingPos++;
          eofReached = false;
        }
      case ['playlist-remove', final idxStr]:
        final idx = int.parse(idxStr);
        ids.removeAt(idx);
        if (idx < playingPos) playingPos--;
      case ['playlist-clear']:
        ids.clear();
        playingPos = -1;
      case ['playlist-next']:
        if (playingPos + 1 < ids.length) {
          playingPos++;
          eofReached = false;
        }
      case ['stop']:
        ids.clear();
        playingPos = -1;
        idle = true;
        eofReached = false;
    }
  }

  @override
  Future<String> get(String name) async {
    switch (name) {
      case 'playlist-playing-pos':
        return '$playingPos';
      case 'playlist-count':
        return '${ids.length}';
      case 'idle-active':
        return idle ? 'yes' : 'no';
      case 'eof-reached':
        return eofReached ? 'yes' : 'no';
      case 'time-pos':
        final t = endSeconds;
        if (t == null) throw StateError('time-pos unavailable');
        return '$t';
      case 'duration':
        final d = durationSeconds;
        if (d == null) throw StateError('duration unavailable');
        return '$d';
    }
    final m = RegExp(r'^playlist/(\d+)/id$').firstMatch(name);
    if (m != null) {
      final i = int.parse(m.group(1)!);
      if (unreadableAppendId && i > playingPos) {
        throw StateError('unreadable id at $i');
      }
      if (i < 0 || i >= ids.length) throw StateError('index out of range: $i');
      return '${ids[i]}';
    }
    final v = props[name];
    if (v == null) throw StateError('property unavailable: $name');
    return v;
  }

  @override
  Future<void> set(String name, String value) async {
    props[name] = value;
  }
}

EngineMedia _media(int id, String name, {int handoff = 1}) => EngineMedia(
  EngineToken(entryId: id, generation: 1, handoff: handoff),
  '/music/$name',
);

void main() {
  late _ScriptedMpv mpv;
  late MediaKitEngine engine;
  late List<EngineEvent> events;

  setUp(() {
    mpv = _ScriptedMpv();
    engine = MediaKitEngine(mpv: mpv);
    events = <EngineEvent>[];
    engine.events.listen(events.add);
  });

  tearDown(() async {
    await engine.dispose();
  });

  test(
    'local speeds match plain paths and escaped file URIs on either side',
    () async {
      final a = _media(1, 'bài một.flac');
      final b = _media(2, 'b 2.flac', handoff: 2);
      for (final encoded in [false, true]) {
        await engine.load(
          EngineMedia(a.token, encoded ? a.uri : a.path, speed: 0.75),
          next: EngineMedia(b.token, encoded ? b.uri : b.path, speed: 1.25),
          play: true,
        );
        for (final (file, speed) in [(a, '0.75'), (b, '1.25')]) {
          for (final path in [file.path, file.uri, file.uri.substring(7)]) {
            mpv.props.remove('file-local-options/speed');
            mpv.props['path'] = path;
            await engine.runLoadHookForTest();
            expect(mpv.props['file-local-options/speed'], speed, reason: path);
          }
        }
      }
      await engine.stop();
      mpv.props.remove('file-local-options/speed');
      await engine.runLoadHookForTest();
      expect(mpv.props['file-local-options/speed'], isNull);
    },
  );

  test('rejected append during load keeps current playing and reports ended at eof', () async {
    mpv.dropAppends = true;
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    await pumpEventQueue();

    expect(events, [
      isA<EngineLoaded>()
          .having((e) => e.token.entryId, 'entryId', 1)
          .having((e) => e.duration, 'duration', const Duration(seconds: 180)),
    ]);
    expect(mpv.ids, [10]);
    expect(mpv.props['pause'], 'no');

    // When the current file reaches EOF, the engine emits EngineEnded
    // instead of waiting for a gapless advance that never registered.
    mpv.eofReached = true;
    await engine.poll();
    await pumpEventQueue();

    expect(events.last, isA<EngineEnded>());
    expect((events.last as EngineEnded).token.entryId, 1);
    expect(mpv.commands.where((c) => c.first == 'playlist-next'), isEmpty);
  });

  test('failed append on setNext removes stale and unverified entries after playingPos', () async {
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    expect(mpv.ids, [10, 11]);

    // Replace next with c.flac, whose append lands (id 12) but cannot be
    // verified: both the unverified entry (index 2) and the previous next
    // (index 1) must be removed so mpv cannot advance untracked.
    mpv.unreadableAppendId = true;
    await engine.setNext(_media(3, 'c.flac', handoff: 3));
    await pumpEventQueue();

    expect(mpv.ids, [10]);
    expect(events.whereType<EngineFailed>(), isEmpty);

    // Reaching EOF now reports EngineEnded rather than advancing to a stale next.
    mpv.eofReached = true;
    await engine.poll();
    await pumpEventQueue();

    expect(events.whereType<EngineEnded>(), hasLength(1));
    expect(mpv.commands.where((c) => c.first == 'playlist-next'), isEmpty);
  });

  test('a current that never opened fails and no next is appended', () async {
    mpv.durationSeconds = null;

    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    expect(mpv.ids, [10], reason: 'the next waits for the current to open');
    mpv.idle = true;
    mpv.playingPos = -1;
    mpv.ids.clear();
    await engine.poll();
    await pumpEventQueue();

    expect(mpv.commands.where((c) => c.last == 'append'), isEmpty);
    expect(events, [
      isA<EngineFailed>().having((e) => e.token.entryId, 'entryId', 1),
    ]);
  });

  test('the held next is appended once the current has a length', () async {
    mpv.durationSeconds = null;
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    expect(mpv.ids, [10]);

    mpv.durationSeconds = 180;
    await engine.poll();
    await pumpEventQueue();

    expect(mpv.ids, [10, 11]);
  });

  test('a current without a length that played hands over once', () async {
    mpv.durationSeconds = null;
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    engine.coreIdleForTest('no');

    mpv.eofReached = true;
    await engine.poll();
    await engine.poll();
    await pumpEventQueue();

    expect(events.whereType<EngineEnded>(), isEmpty);
    expect(events.whereType<EngineFailed>(), isEmpty);
    expect(events.whereType<EngineLoaded>().map((e) => e.token.entryId), [1]);
    expect(events.whereType<EngineAdvanced>().map((e) => e.token.entryId), [2]);
  });

  test('a current without a length gets its next at its end', () async {
    mpv.durationSeconds = null;
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );

    mpv.eofReached = true;
    await engine.poll();
    await pumpEventQueue();

    expect(mpv.commands.where((c) => c.last == 'append'), hasLength(1));
  });

  test('a next replaced or stopped while held is never appended', () async {
    mpv.durationSeconds = null;
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    await engine.setNext(_media(3, 'c.flac', handoff: 3));
    mpv.durationSeconds = 180;
    await engine.poll();
    final appended = mpv.commands.where((c) => c.last == 'append');
    expect(appended.single[1], endsWith('c.flac'));

    mpv.durationSeconds = null;
    mpv.commands.clear();
    await engine.load(
      _media(4, 'd.flac'),
      next: _media(5, 'e.flac', handoff: 2),
      play: true,
    );
    await engine.stop();
    mpv.durationSeconds = 180;
    await engine.poll();

    expect(mpv.commands.where((c) => c.last == 'append'), isEmpty);
  });

  test('idle during setNext after current loaded clears playlist and does not fail next', () async {
    await engine.load(_media(1, 'a.flac'), play: true);
    await pumpEventQueue();
    expect(events.single, isA<EngineLoaded>());

    mpv.goIdleOnAppend = true;
    await engine.setNext(_media(2, 'b.flac', handoff: 2));
    await pumpEventQueue();

    expect(mpv.commands, contains(equals(['playlist-clear'])));
    expect(mpv.ids, isEmpty);
    expect(events.whereType<EngineFailed>(), isEmpty);
  });

  test('replacing next appends the new entry before removing the old one and advances cleanly', () async {
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    expect(mpv.ids, [10, 11]);

    await engine.setNext(_media(3, 'c.flac', handoff: 3));
    expect(mpv.ids, [10, 12]);

    // Simulate mpv gaplessly advancing to entry 12 at index 1.
    mpv.playingPos = 1;
    mpv.durationSeconds = 210.0;
    await engine.poll();
    await pumpEventQueue();

    expect(mpv.ids, [12], reason: 'finished entry at index 0 is trimmed');
    expect(events.whereType<EngineAdvanced>().single.token.entryId, 3);
    expect(
      events.whereType<EngineLoaded>().last.duration,
      const Duration(seconds: 210),
    );
  });

  test('advancing to next during append in setNext promotes it cleanly and registers the new next', () async {
    await engine.load(
      _media(1, 'a.flac'),
      next: _media(2, 'b.flac', handoff: 2),
      play: true,
    );
    expect(mpv.ids, [10, 11]);

    // While appending c.flac, mpv moves from a.flac (pos 0) to b.flac (pos 1).
    mpv.advanceOnAppend = true;
    await engine.setNext(_media(3, 'c.flac', handoff: 3));
    await pumpEventQueue();

    // b.flac must be promoted to current, emitting EngineAdvanced.
    expect(events.whereType<EngineAdvanced>().single.token.entryId, 2);
    // c.flac was appended (id 12) and not removed as stale.
    expect(mpv.ids, [10, 11, 12]);
    expect(mpv.commands.where((c) => c.first == 'playlist-remove'), isEmpty);

    // Next poll trims finished a.flac (pos 0).
    await engine.poll();
    await pumpEventQueue();
    expect(mpv.ids, [11, 12]);

    // Later, b.flac finishes and mpv advances to c.flac (id 12).
    mpv.playingPos = 1;
    await engine.poll();
    await pumpEventQueue();

    expect(events.whereType<EngineAdvanced>().map((e) => e.token.entryId), [
      2,
      3,
    ]);
  });

  test('pause and setVolume rethrow transport errors without breaking later commands', () async {
    final console = FakeMpvConsole(throwOnSet: {'pause', 'volume'});
    final failing = MediaKitEngine(mpv: console);
    addTearDown(failing.dispose);

    await expectLater(failing.pause(), throwsA(isA<StateError>()));
    await expectLater(failing.setVolume(50), throwsA(isA<StateError>()));

    await failing.play();
    expect(console.sets, contains(('pause', 'no')));
  });

  test(
    'eof observed during setNext moves on to that next, not reporting an end',
    () async {
      await engine.load(_media(1, 'a.flac'), play: true);
      await pumpEventQueue();
      expect(engine.afterEndForTest, isFalse);

      mpv.eofOnAppend = true;
      await engine.setNext(_media(2, 'b.flac', handoff: 2));
      await pumpEventQueue();

      await engine.poll();
      await pumpEventQueue();

      expect(
        mpv.commands.where((c) => c.first == 'playlist-next'),
        hasLength(1),
      );
      expect(events.whereType<EngineAdvanced>().single.token.entryId, 2);
      expect(events.whereType<EngineEnded>(), isEmpty);
      expect(engine.afterEndForTest, isTrue);
    },
  );

  test(
    'poke arriving between poll loop exit and completion still polls again',
    () async {
      final console = FakeMpvConsole();
      final poked = MediaKitEngine(mpv: console);
      addTearDown(poked.dispose);

      var repoked = false;
      poked.afterPollLoopForTest = () {
        if (repoked) return;
        repoked = true;
        poked.pokeForTest();
      };

      poked.pokeForTest();
      await pumpEventQueue();

      expect(
        console.gets.where((g) => g == 'playlist-playing-pos'),
        hasLength(2),
      );
    },
  );

  test('failing engine command logs only the error type without leaking paths or credentials', () async {
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(sub.cancel);

    final err = Exception(
      'open /storage/emulated/0/Music/a.mp3 via '
      'https://music.example/rest/stream?u=x&t=SECRET',
    );
    final failing = MediaKitEngine(mpv: _ThrowingSetMpv('volume', err));
    addTearDown(failing.dispose);

    await expectLater(failing.setVolume(50), throwsA(same(err)));

    final engineLogs = records
        .where((r) => r.loggerName == 'MediaKitEngine')
        .toList();
    expect(engineLogs, hasLength(1));
    expect(engineLogs.single.message, isNot(contains('/storage/emulated')));
    expect(engineLogs.single.message, isNot(contains('SECRET')));
    expect(engineLogs.single.message, contains('${err.runtimeType}'));
    expect(engineLogs.single.error, same(err));
  });

  test('a current without a length that played and went idle ends', () async {
    mpv.durationSeconds = null;
    await engine.load(_media(1, 'a.flac'), play: true);
    engine.coreIdleForTest('no');
    mpv
      ..idle = true
      ..playingPos = -1
      ..ids.clear();
    await engine.poll();
    await engine.poll();

    expect(events.whereType<EngineEnded>(), hasLength(1));
  });

  group('end of the last file', () {
    /// [body] on the test's fake clock, with an engine made inside it.
    void tail(String name, Future<void> Function(WidgetTester tester) body) {
      testWidgets(name, (tester) async {
        engine = MediaKitEngine(mpv: mpv);
        events = <EngineEvent>[];
        engine.events.listen(events.add);
        await body(tester);
        await engine.dispose();
      });
    }

    Future<void> endWith({required int heardMs}) async {
      await engine.load(_media(1, 'a.flac'), play: true);
      engine.heardForTest(Duration(milliseconds: heardMs));
      // mpv's jump to the end, which is not a heard position.
      engine.heardForTest(const Duration(seconds: 180));
      mpv
        ..endSeconds = 180
        ..eofReached = true;
      await engine.poll();
      // The report is queued behind the poll: let it start its wait.
      await engine.poll();
    }

    Future<void> wait(WidgetTester tester, int ms) =>
        tester.pump(Duration(milliseconds: ms));

    Iterable<EngineEvent> ended() => events.whereType<EngineEnded>();

    tail('is reported only once the tail is out', (tester) async {
      await endWith(heardMs: 179600);
      await wait(tester, 150);
      expect(ended(), isEmpty);
      expect(mpv.props['pause'], 'no');
      await wait(tester, 400);
      expect(ended(), hasLength(1));
    });

    tail('counts as sounding until the end is reported', (tester) async {
      final sounding = <bool>[];
      engine.sounding.listen(sounding.add);
      await engine.load(_media(1, 'a.flac'), play: true);
      engine
        ..coreIdleForTest('no')
        ..heardForTest(const Duration(milliseconds: 179100));
      mpv
        ..endSeconds = 180
        ..eofReached = true;
      // mpv says it is idle before the engine has seen the end.
      engine.coreIdleForTest('yes');
      await engine.poll();
      await engine.poll();
      engine.coreIdleForTest('yes');
      await wait(tester, 800);
      expect(sounding.last, isTrue);
      expect(ended(), isEmpty);
      await wait(tester, 200);
      expect(ended(), hasLength(1));
      expect(sounding.last, isFalse);
    });

    tail('takes longer at a slower speed', (tester) async {
      mpv.props['speed'] = '0.5';
      await endWith(heardMs: 179700);
      await wait(tester, 400);
      expect(ended(), isEmpty);
      await wait(tester, 300);
      expect(ended(), hasLength(1));
    });

    tail('is not waited for longer than the limit', (tester) async {
      await endWith(heardMs: 100000);
      await wait(tester, 700);
      expect(ended(), isEmpty);
      await wait(tester, 500);
      expect(ended(), hasLength(1));
    });

    for (final (name, command) in <(String, Future<void> Function())>[
      ('a load', () => engine.load(_media(2, 'b.flac'), play: true)),
      (
        'a seek',
        () {
          mpv.eofReached = false;
          return engine.seek(Duration.zero);
        },
      ),
      ('a stop', () => engine.stop()),
      ('dispose', () => engine.dispose()),
      ('an added song', () => engine.setNext(_media(2, 'b.flac', handoff: 2))),
    ]) {
      tail('is dropped by $name during the tail', (tester) async {
        await endWith(heardMs: 179700);
        await command();
        await wait(tester, 500);
        expect(ended(), isEmpty);
      });
    }

    tail('an end read before a seek took effect is not reported', (
      tester,
    ) async {
      await endWith(heardMs: 179700);
      // `eof-reached` still says yes when the seek's own poll reads it.
      await engine.seek(Duration.zero);
      await engine.poll();
      mpv.eofReached = false;
      await wait(tester, 1500);
      expect(ended(), isEmpty);
    });

    final flush = equals(['seek', '100', 'absolute-percent+exact']);

    /// What mpv does on the flushing seek: it leaves the end and reaches it
    /// again.
    Future<void> endAgain() async {
      mpv.eofReached = false;
      await engine.poll();
      mpv.eofReached = true;
      await engine.poll();
    }

    tail('a pause after the report stops the output, silently', (tester) async {
      await endWith(heardMs: 179700);
      await wait(tester, 400);
      await engine.pause();
      expect(mpv.commands.last, flush);
      await endAgain();
      await wait(tester, 1500);
      expect(ended(), hasLength(1));
    });

    tail('a pause during the tail stops the output and reports', (
      tester,
    ) async {
      await endWith(heardMs: 179700);
      await engine.pause();
      expect(mpv.commands.last, flush);
      expect(ended(), hasLength(1));
      await endAgain();
      await wait(tester, 1500);
      expect(ended(), hasLength(1));
    });

    tail('a pause already queued when the end is seen reports it', (
      tester,
    ) async {
      await engine.load(_media(1, 'a.flac'), play: true);
      mpv
        ..endSeconds = 180
        ..eofReached = true;
      final poll = engine.poll();
      final pause = engine.pause();
      await poll;
      await pause;
      await endAgain();
      await wait(tester, 1500);
      expect(ended(), hasLength(1));
    });

    tail('a pause in the middle of a file seeks nowhere', (tester) async {
      await engine.load(_media(1, 'a.flac'), play: true);
      await engine.pause();
      expect(mpv.commands, isNot(contains(flush)));
    });

    tail('a seek back after the flush reports the next end', (tester) async {
      await endWith(heardMs: 179700);
      await engine.pause();
      await engine.seek(const Duration(seconds: 100));
      await endAgain();
      await wait(tester, 1500);
      expect(ended(), hasLength(2));
    });

    tail('a song added after the flush is moved on to', (tester) async {
      await endWith(heardMs: 179700);
      await engine.pause();
      await engine.setNext(_media(2, 'b.flac', handoff: 2));
      await engine.poll();
      expect(mpv.commands, contains(equals(['playlist-next'])));
      expect(events.whereType<EngineAdvanced>(), hasLength(1));
      expect(mpv.props['pause'], 'yes');
    });

    tail('a seek that lands on the end reports it again', (tester) async {
      await endWith(heardMs: 179700);
      await engine.seek(const Duration(seconds: 180));
      await wait(tester, 1200);
      expect(ended(), hasLength(1));
    });
  });
}
