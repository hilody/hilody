import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/data/mpv_options.dart';
import 'package:kanaru/src/playback/data/mpv_seek_hold.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';

import '../../support/async_settle.dart';

/// mpv with a duration that appears when the test says the file has loaded.
class _Mpv implements MpvConsole {
  final props = <String, String>{};
  final commands = <List<String>>[];

  List<List<String>> get seeks =>
      commands.where((c) => c.first == 'seek').toList();

  void loaded([String duration = '200.0']) => props['duration'] = duration;

  @override
  Future<void> command(List<String> args) async {
    commands.add(args);
    if (args.first == 'loadfile') {
      props.remove('duration'); // a new file: not open yet
      props['playlist/0/id'] = '${commands.length}';
      props['playlist-playing-pos'] = '0';
    }
  }

  @override
  Future<String> get(String name) async {
    final v = props[name];
    if (v == null) throw StateError('unavailable: $name');
    return v;
  }

  @override
  Future<void> set(String name, String value) async => props[name] = value;
}

const _tick = Duration(milliseconds: 120);

/// Real time for the hold's polls (every 1 ms here) to run: for the checks
/// that something is NOT sent, or sent only once; a send that is expected is
/// waited for with `until`.
Future<void> _polls() =>
    // reuse-ok: test-real-sleep: negative-wait: a wrong send would need time to land, nothing positive to wait for (120 ms is over 100 polls of 1 ms)
    Future<void>.delayed(_tick);

void main() {
  group('SeekHold', () {
    late _Mpv mpv;
    late int gen;
    late bool disposed;
    late List<Duration> sent;
    late SeekHold hold;

    var entry = 1;
    int? current = 1;

    SeekHold make(Duration limit) => SeekHold(
      mpv: mpv,
      generation: () => gen,
      disposed: () => disposed,
      run: (task) => task(),
      send: (p) async => sent.add(p),
      pollEvery: const Duration(milliseconds: 1),
      entry: () async => entry,
      current: () => current,
      limit: limit,
    );

    setUp(() {
      mpv = _Mpv();
      gen = 1;
      disposed = false;
      sent = [];
      entry = 1;
      current = 1;
      hold = make(const Duration(milliseconds: 500));
    });

    test('a held seek is sent once the file has loaded', () async {
      await hold.hold(const Duration(seconds: 90));
      await _polls();
      expect(sent, isEmpty);
      mpv.loaded();
      await until(() => sent.isNotEmpty, what: 'the held seek sent');
      expect(sent, [const Duration(seconds: 90)]);
    });

    test('two seeks before the load: the latest wins, sent once', () async {
      await hold.hold(const Duration(seconds: 10));
      await hold.hold(const Duration(seconds: 70));
      mpv.loaded();
      await _polls();
      expect(sent, [const Duration(seconds: 70)]);
    });

    test('a new file drops the seek of the old one', () async {
      await hold.hold(const Duration(seconds: 90));
      gen++;
      mpv.loaded();
      await _polls();
      expect(sent, isEmpty);
      // The new file can hold its own.
      mpv.props.remove('duration');
      await hold.hold(const Duration(seconds: 5));
      mpv.loaded();
      await until(() => sent.isNotEmpty, what: 'the new file seek sent');
      expect(sent, [const Duration(seconds: 5)]);
    });

    test('another playing entry drops the held seek', () async {
      await hold.hold(const Duration(seconds: 90));
      entry = 2; // the failed file left, the appended next plays
      mpv.loaded();
      await _polls();
      expect(sent, isEmpty);
    });

    test('no loaded entry at hold time: nothing is held', () async {
      current = null;
      await hold.hold(const Duration(seconds: 90));
      mpv.loaded();
      await _polls();
      expect(sent, isEmpty);
    });

    test(
      'a file that never opens is given up, then a new hold works',
      () async {
        hold = make(const Duration(milliseconds: 3));
        await hold.hold(const Duration(seconds: 90));
        await _polls();
        mpv.loaded();
        await _polls();
        expect(sent, isEmpty);
        await hold.hold(const Duration(seconds: 5));
        await until(() => sent.isNotEmpty, what: 'the new hold sent');
        expect(sent, [const Duration(seconds: 5)]);
      },
    );

    test('a seek made after the load replaces the held one', () async {
      await hold.hold(const Duration(seconds: 90));
      hold.drop();
      mpv.loaded();
      await _polls();
      expect(sent, isEmpty);
    });

    test(
      'nothing is sent after dispose or when the file never opens',
      () async {
        await hold.hold(const Duration(seconds: 90));
        disposed = true;
        mpv.loaded();
        await _polls();
        expect(sent, isEmpty);
      },
    );
  });

  group('MediaKitEngine.seek', () {
    late _Mpv mpv;
    late MediaKitEngine engine;
    late List<EngineEvent> events;

    setUp(() {
      mpv = _Mpv();
      engine = MediaKitEngine(mpv: mpv);
      events = [];
      engine.events.listen(events.add);
    });

    tearDown(() => engine.dispose());

    /// A file is loading: mpv has the entry, no duration yet.
    Future<void> loading() => engine.load(
      EngineMedia(
        const EngineToken(entryId: 1, generation: 1, handoff: 1),
        '/music/a.mp3',
      ),
      play: false,
    );

    test('a seek before the file loads is held, then applied', () async {
      await loading();
      await engine.seek(const Duration(seconds: 42));
      expect(mpv.seeks, isEmpty);
      expect(events.whereType<EngineSeeked>(), hasLength(1));
      mpv.loaded();
      await until(() => mpv.seeks.isNotEmpty, what: 'the held seek applied');
      expect(mpv.seeks, [
        ['seek', '42.000', 'absolute'],
      ]);
    });

    test('two seeks before the load: only the latest lands', () async {
      await loading();
      await engine.seek(const Duration(seconds: 10));
      await engine.seek(const Duration(seconds: 70));
      mpv.loaded();
      await _polls();
      expect(mpv.seeks, [
        ['seek', '70.000', 'absolute'],
      ]);
    });

    test('a seek after the load is sent at once', () async {
      mpv.loaded();
      await engine.seek(const Duration(seconds: 30));
      expect(mpv.seeks, [
        ['seek', '30.000', 'absolute'],
      ]);
    });

    test('a seek after the load beats a held one', () async {
      await loading();
      await engine.seek(const Duration(seconds: 10));
      mpv.loaded();
      await engine.seek(const Duration(seconds: 50));
      await _polls();
      expect(mpv.seeks, [
        ['seek', '50.000', 'absolute'],
      ]);
    });

    test('mpv moving to the appended next drops the held seek', () async {
      await loading();
      await engine.seek(const Duration(seconds: 90));
      mpv.props['playlist/0/id'] = '999'; // current failed, next plays
      mpv.loaded();
      await _polls();
      expect(mpv.seeks, isEmpty);
    });

    test('a new file clears the seek held for the old one', () async {
      await engine.seek(const Duration(seconds: 90));
      await engine.load(
        EngineMedia(
          const EngineToken(entryId: 1, generation: 1, handoff: 1),
          '/music/b.mp3',
        ),
        play: false,
      );
      mpv.loaded();
      await _polls();
      expect(mpv.seeks, isEmpty);
    });
  });
}
