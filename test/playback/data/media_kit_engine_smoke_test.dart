import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/data/mpv_append.dart';
import 'package:hilody/src/playback/data/mpv_log_filter.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/replay_gain.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../../support/async_settle.dart';
import '../support/remote_loopback.dart';

/// Opt-in: loads libmpv. Run with `HILODY_MPV_SMOKE=1 flutter test <file>`.
/// `ao=null`: nothing is played aloud.
final _enabled = Platform.environment['HILODY_MPV_SMOKE'] == '1';

Uint8List _wav(int seconds) {
  const rate = 8000;
  final n = rate * seconds;
  final b = ByteData(44 + n);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + n, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate, Endian.little);
  b.setUint16(32, 1, Endian.little);
  b.setUint16(34, 8, Endian.little);
  tag(36, 'data');
  b.setUint32(40, n, Endian.little);
  for (var i = 0; i < n; i++) {
    b.setUint8(44 + i, 128 + (i % 40));
  }
  return b.buffer.asUint8List();
}

void main() {
  late Directory dir;

  setUpAll(() {
    if (!_enabled) return;
    MediaKit.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('hilody_smoke');
    File('${dir.path}/a.wav').writeAsBytesSync(_wav(3));
    File('${dir.path}/b.wav').writeAsBytesSync(_wav(3));
  });
  tearDownAll(() {
    if (_enabled) dir.deleteSync(recursive: true);
  });

  EngineMedia m(int id, String f, {double? speed}) => EngineMedia(
    EngineToken(entryId: id, generation: 1, handoff: id),
    '${dir.path}/$f',
    speed: speed,
  );

  Future<MediaKitEngine> newEngine() async {
    final e = MediaKitEngine(
      player: Player(configuration: const PlayerConfiguration()),
    );
    await e.set('ao', 'null');
    return e;
  }

  test('start position, gapless advance, two entries, options', () async {
    final engine = await newEngine();
    addTearDown(engine.dispose);
    final events = <EngineEvent>[];
    engine.events.listen(events.add);
    final sw = Stopwatch()..start();
    await engine.load(
      m(1, 'a.wav'),
      next: m(2, 'b.wav'),
      play: true,
      start: const Duration(seconds: 1),
    );
    // The first tick is near the start offset, not near zero.
    final first = await engine.position
        .firstWhere((p) => p > Duration.zero)
        .timeout(const Duration(seconds: 5));
    expect(first, greaterThanOrEqualTo(const Duration(milliseconds: 900)));
    // A 3 s file started at 1 s ends after about 2 s: the advance proves the
    // start was honoured (from zero it would take 3 s).
    await engine.events
        .firstWhere((e) => e is EngineAdvanced)
        .timeout(const Duration(seconds: 10));
    expect(sw.elapsed, lessThan(const Duration(milliseconds: 2900)));
    // The next entry starts at its own beginning, not at the resume offset.
    expect(double.tryParse(await engine.get('time-pos')) ?? 0, lessThan(1.0));
    expect(events.whereType<EngineFailed>(), isEmpty);
    expect(int.parse(await engine.get('playlist-count')), 1);
    expect(await engine.get('sub-auto'), 'no');
    expect(await engine.get('keep-open'), 'yes');
  }, skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv');

  test('ReplayGain options are set in mpv and read back', () async {
    final engine = await newEngine();
    addTearDown(engine.dispose);
    await engine.setReplayGain(
      const ReplayGainOptions(mode: 'album', preampDb: -3, clip: 'yes'),
    );
    expect(await engine.get('replaygain'), 'album');
    expect(double.parse(await engine.get('replaygain-preamp')), -3.0);
    expect(await engine.get('replaygain-clip'), 'yes');
    await engine.setReplayGain(ReplayGainOptions.engineDefault);
    expect(await engine.get('replaygain'), 'no');
    expect(await engine.get('replaygain-clip'), 'no');
  }, skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv');

  test('the equalizer stays in af across a seek and the next entry', () async {
    final engine = await newEngine();
    addTearDown(engine.dispose);
    final errors = <String>[];
    final sub = Logger.root.onRecord.listen((r) {
      if (r.level >= Level.WARNING) errors.add(r.message);
    });
    addTearDown(sub.cancel);
    await engine.setEqualizer(
      EqualizerState(enabled: true, gains: EqualizerPreset.rock.gains),
    );
    await engine.load(m(1, 'a.wav'), next: m(2, 'b.wav'), play: true);
    await engine.position
        .firstWhere((p) => p > Duration.zero)
        .timeout(const Duration(seconds: 5));
    final af = await engine.get('af');
    debugPrint('af read back: $af');
    expect(af, contains('equalizer@pre='));
    expect(af, contains('equalizer@b9='));
    await engine.seek(const Duration(milliseconds: 2400));
    expect(await engine.get('af'), af);
    await engine.events
        .firstWhere((e) => e is EngineAdvanced)
        .timeout(const Duration(seconds: 5));
    await engine.position
        .firstWhere((p) => p > Duration.zero)
        .timeout(const Duration(seconds: 5));
    expect(await engine.get('af'), af);
    expect(errors, isEmpty);
    await engine.setEqualizer(EqualizerState());
    expect(await engine.get('af'), isEmpty);
  }, skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv');

  test(
    'local speed and pitch correction on load, seek, next and stop',
    () async {
      final engine = await newEngine();
      addTearDown(engine.dispose);
      Future<double> speed() async => double.parse(await engine.get('speed'));
      await engine.setSpeed(1.25);
      await engine.load(
        m(1, 'a.wav', speed: 1.25),
        next: m(2, 'b.wav'),
        play: true,
      );
      await engine.events
          .firstWhere((e) => e is EngineLoaded)
          .timeout(const Duration(seconds: 5));
      expect(await speed(), 1.25);
      expect(await engine.get('audio-pitch-correction'), 'yes');
      // A load of another file.
      await engine.load(m(3, 'b.wav', speed: 1.25), play: true);
      await engine.position
          .firstWhere((p) => p > Duration.zero)
          .timeout(const Duration(seconds: 5));
      expect(await speed(), 1.25);
      // A change while playing, then the gapless advance.
      await engine.setSpeed(2);
      expect(await speed(), 2.0);
      await engine.load(
        m(1, 'a.wav', speed: 2),
        next: m(2, 'b.wav', speed: 0.75),
        play: true,
      );
      await engine.position
          .firstWhere((p) => p > Duration.zero)
          .timeout(const Duration(seconds: 5));
      expect(await speed(), 2);
      await engine.seek(const Duration(milliseconds: 2400));
      expect(await speed(), 2);
      await engine.events
          .firstWhere((e) => e is EngineAdvanced)
          .timeout(const Duration(seconds: 5));
      expect(await speed(), 0.75);
      await engine.stop();
      // An idle player can still report the previous file's rate. Check the
      // next file itself, which has no explicit speed.
      final loaded = engine.events.firstWhere(
        (e) => e is EngineLoaded && e.token.entryId == 4,
      );
      await engine.load(m(4, 'a.wav'), play: true);
      await loaded.timeout(const Duration(seconds: 5));
      expect(await speed(), 1);
      await engine.stop();
      await engine.setSpeed(0.5);
      expect(await speed(), 0.5);
    },
    skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv',
  );

  test(
    'local speed across a gapless join has the expected PCM length',
    () async {
      final engine = await newEngine();
      addTearDown(engine.dispose);
      final pcm = File('${dir.path}/joined.pcm');
      await engine.set('ao', 'pcm');
      await engine.set('ao-pcm-file', pcm.path);
      await engine.set('ao-pcm-waveheader', 'no');
      await engine.set('audio-format', 's16');
      await engine.set('audio-samplerate', '48000');
      await engine.set('audio-channels', 'stereo');
      final ended = engine.events.firstWhere((e) => e is EngineEnded);
      await engine.load(
        m(1, 'a.wav', speed: 1),
        next: m(2, 'b.wav', speed: 2),
        play: false,
      );
      await engine.play();
      final end =
          await ended.timeout(const Duration(seconds: 10)) as EngineEnded;
      expect(end.token.entryId, 2);
      await engine.dispose();
      // Two channels of signed 16-bit samples at 48 kHz.
      final seconds = pcm.lengthSync() / (48000 * 4);
      debugPrint('Joined PCM length: $seconds s');
      expect(seconds, closeTo(3 + 3 / 2, 0.05));
    },
    skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv',
  );

  test('a reload while playing does not fail', () async {
    final engine = await newEngine();
    addTearDown(engine.dispose);
    final events = <EngineEvent>[];
    engine.events.listen(events.add);
    await engine.load(m(1, 'a.wav'), play: true);
    await engine.position
        .firstWhere((p) => p > Duration.zero)
        .timeout(const Duration(seconds: 5));
    final loaded = engine.events
        .firstWhere((e) => e is EngineLoaded && e.token.entryId == 2)
        .timeout(const Duration(seconds: 5));
    await engine.load(m(2, 'b.wav'), play: true);
    await loaded;
    expect(events.whereType<EngineFailed>(), isEmpty);
  }, skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv');

  test('the end is reported once; a late next advances and stays paused if asked', () async {
    final engine = await newEngine();
    addTearDown(engine.dispose);
    final events = <EngineEvent>[];
    engine.events.listen(events.add);
    await engine.load(
      m(1, 'a.wav'),
      play: true,
      start: const Duration(milliseconds: 2400),
    );
    await engine.events
        .firstWhere((e) => e is EngineEnded)
        .timeout(const Duration(seconds: 10));
    await engine.pause(); // what the controller does at the end of the queue
    await engine.setNext(m(2, 'b.wav'));
    await engine.events
        .firstWhere((e) => e is EngineAdvanced)
        .timeout(const Duration(seconds: 5));
    expect(events.whereType<EngineEnded>(), hasLength(1));
    expect(events.whereType<EngineFailed>(), isEmpty);
    expect(
      await engine.get('pause'),
      'yes',
      reason: 'paused entry stays paused',
    );
    expect(
      await engine.get('playlist-pos'),
      '0',
      reason: 'finished entry trimmed',
    );
    expect(await engine.get('path'), endsWith('b.wav'));
    // Play now: the appended entry plays from its start; the finished one
    // does not come back.
    await engine.play();
    // Read at once: a loaded machine can stretch any wait past the file length.
    expect(await engine.get('pause'), 'no');
    expect(await engine.get('path'), endsWith('b.wav'));
    expect(await engine.get('playlist-pos'), '0');
    expect(double.tryParse(await engine.get('time-pos')) ?? 0, lessThan(1.5));
  }, skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv');

  _remoteLoopbackGroup(() => dir);
}

/// What an extra `on_load` hook (registered after the engine's own, so it runs
/// after it) reads back for one file: the raw strings mpv returns.
typedef _HookRead = Map<String, String>;

const _hookProps = [
  'path',
  'file-local-options/demuxer-lavf-format',
  'file-local-options/demuxer-lavf-o',
  'file-local-options/start',
  'stream-open-filename',
];

class _Rig {
  _Rig(this.engine, this.rec, this.hooks);
  final MediaKitEngine engine;
  final EngineRecorder rec;
  final List<_HookRead> hooks;

  _HookRead? hookFor(bool Function(String path) test) {
    for (final h in hooks) {
      if (test(h['path'] ?? '')) return h;
    }
    return null;
  }
}

/// Real libmpv behind [MediaKitEngine] with a loopback server standing in for
/// the proxy and a test-only port (no proxy exists yet).
void _remoteLoopbackGroup(Directory Function() tempDir) {
  group('remote loopback', () {
    const skipMsg = 'set HILODY_MPV_SMOKE=1 to load libmpv';
    late LoopbackServer server;
    late LoopbackServer big;
    late DateTime groupStart;
    final tokens = <String>[];
    final appLogs = <String>[];
    final mpvLines = <String>[];
    StreamSubscription<LogRecord>? logSub;
    final oldLevel = Logger.root.level;

    String red(String s) =>
        tokens.fold(s, (a, t) => a.replaceAll(t, '<token>'));
    void note(String s) => debugPrint('[smoke] ${red(s)}');
    String newToken() {
      final t = newProxyToken();
      tokens.add(t);
      return t;
    }

    EngineMedia local(int id, String f) => EngineMedia(
      EngineToken(entryId: id, generation: 1, handoff: id),
      '${tempDir().path}/$f',
    );
    EngineMedia remote(int id, String url, {double? speed}) =>
        EngineMedia.remote(
          EngineToken(entryId: id, generation: 1, handoff: id),
          url,
          speed: speed,
        );

    Future<_Rig> newRig(
      SmokeRemotePort port, {
      MPVLogLevel level = MPVLogLevel.warn,
      List<String>? sink,
    }) async {
      final player = Player(
        configuration: PlayerConfiguration(logLevel: level),
      );
      final engine = MediaKitEngine(player: player, remote: port);
      final hooks = <_HookRead>[];
      final native = player.platform as NativePlayer;
      native.onLoadHooks.add(() async {
        final r = <String, String>{};
        for (final p in _hookProps) {
          try {
            r[p] = await native.getProperty(p);
          } on Object catch (e) {
            r[p] = '<${e.runtimeType}>';
          }
        }
        hooks.add(r);
      });
      player.stream.log.listen(
        (l) => (sink ?? mpvLines).add('${l.level} [${l.prefix}] ${l.text}'),
      );
      await engine.set('ao', 'null');
      addTearDown(engine.dispose);
      return _Rig(engine, EngineRecorder(engine.events), hooks);
    }

    Future<Duration> timed(Future<void> Function() f) async {
      final sw = Stopwatch()..start();
      await f();
      return sw.elapsed;
    }

    setUpAll(() async {
      if (!_enabled) return;
      groupStart = DateTime.now();
      final mp3 = File('integration_test/fixtures/music/none.mp3')
          .readAsBytesSync();
      server = await LoopbackServer.start(mp3);
      // ~20 MiB of MP3 frames: the fixture repeated.
      final copies = (20 * 1024 * 1024 / mp3.length).ceil();
      final bytes = BytesBuilder(copy: false);
      for (var i = 0; i < copies; i++) {
        bytes.add(mp3);
      }
      big = await LoopbackServer.start(bytes.takeBytes());
      Logger.root.level = Level.ALL;
      logSub = Logger.root.onRecord.listen(
        (r) => appLogs.add('${r.loggerName}: ${r.message} ${r.error ?? ''}'),
      );
    });
    tearDownAll(() async {
      if (!_enabled) return;
      await logSub?.cancel();
      Logger.root.level = oldLevel;
      await server.close();
      await big.close();
    });

    test(
      '1. local -> remote (appended) -> local: pins read back, local untouched',
      () async {
        final port = SmokeRemotePort();
        final url = server.urlOf(newToken(), 'shape-of-you');
        port.allow(url);
        final rig = await newRig(port);
        final sw = Stopwatch()..start();
        await rig.engine.load(
          local(1, 'a.wav'),
          next: remote(2, url),
          play: true,
          start: const Duration(seconds: 1),
        );
        await rig.rec.waitFor<EngineAdvanced>(
          (e) => e.token.entryId == 2,
          what: 'advance to the remote entry',
        );
        await rig.rec.waitFor<EngineLoaded>(
          (e) => e.token.entryId == 2,
          what: 'remote loaded',
        );
        note('case 1: remote loaded ${sw.elapsedMilliseconds} ms after load()');
        await rig.engine.setNext(local(3, 'b.wav'));
        await rig.rec.waitFor<EngineAdvanced>(
          (e) => e.token.entryId == 3,
          what: 'advance back to a local entry',
        );
        note('case 1: back on local ${sw.elapsedMilliseconds} ms after load()');

        for (final h in rig.hooks) {
          note('case 1 hook read-back: ${jsonEncode(h)}');
        }
        expect(rig.rec.of<EngineFailed>(), isEmpty);
        final r = rig.hookFor((p) => p == url)!;
        expect(r['file-local-options/demuxer-lavf-format'], 'mp3');
        expect(
          r['file-local-options/demuxer-lavf-o']!.replaceAll(
            RegExp('[\\[\\]]'),
            '',
          ),
          'protocol_whitelist=none,usetoc=1',
        );
        expect(r['stream-open-filename'], isNot('hilody-refused://'));
        // An unset start reads back as the string `none` on mpv 0.41 (the docs
        // say so); the phone's mpv 0.35 is recorded by the device run.
        expect(r['file-local-options/start'], 'none');
        for (final f in ['a.wav', 'b.wav']) {
          final h = rig.hookFor((p) => p.endsWith(f))!;
          expect(h['file-local-options/demuxer-lavf-format'], '', reason: f);
          expect(h['stream-open-filename'], isNot('hilody-refused://'));
        }
        expect(server.hitsOf(url), greaterThan(0));
      },
      skip: _enabled ? false : skipMsg,
    );

    test(
      '2. remote as current from 2 s; a local open still works after it',
      () async {
        final port = SmokeRemotePort();
        final url = server.urlOf(newToken(), 'blinding-lights');
        port.allow(url);
        final rig = await newRig(port);
        final sw = Stopwatch()..start();
        await rig.engine.load(
          remote(1, url),
          play: true,
          start: const Duration(seconds: 2),
        );
        await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 1);
        note('case 2: loaded ${sw.elapsedMilliseconds} ms after load()');
        final pos = double.tryParse(await rig.engine.get('time-pos')) ?? -1;
        final h = rig.hookFor((p) => p == url)!;
        note('case 2: time-pos $pos; hook read-back ${jsonEncode(h)}');
        expect(pos, greaterThanOrEqualTo(1.9), reason: 'started near 2 s');
        expect(
          double.tryParse(h['file-local-options/start']!) ?? 0,
          closeTo(2, 0.01),
        );

        await rig.engine.load(local(2, 'a.wav'), play: true);
        await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 2);
        expect(await rig.engine.get('path'), endsWith('a.wav'));
        expect(rig.rec.of<EngineFailed>(), isEmpty);
      },
      skip: _enabled ? false : skipMsg,
    );

    test(
      '3. format hls is refused: 0 requests, code, next local entry plays',
      () async {
        final port = SmokeRemotePort();
        final url = server.urlOf(newToken(), 'levitating');
        port.allow(url, 'hls');
        final rig = await newRig(port);
        final sw = Stopwatch()..start();
        await rig.engine.load(
          local(1, 'a.wav'),
          next: remote(2, url),
          play: true,
          start: const Duration(seconds: 2),
        );
        final failed = await rig.rec.waitFor<EngineFailed>(
          (e) => e.token.entryId == 2,
          what: 'the refused entry failing',
        );
        note(
          'case 3: EngineFailed after ${sw.elapsedMilliseconds} ms, '
          'code ${failed.code}, message "${failed.message}"',
        );
        final h = rig.hookFor((p) => p == url)!;
        note('case 3 hook read-back: ${jsonEncode(h)}');
        expect(failed.code, 'options-not-applied');
        expect(h['stream-open-filename'], 'hilody-refused://');
        expect(
          server.hitsOf(url),
          0,
          reason: 'a refused entry sends no request',
        );

        // What the controller does after a failure: load the following entry.
        await rig.engine.load(local(3, 'b.wav'), play: true);
        await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 3);
        expect(await rig.engine.get('path'), endsWith('b.wav'));
        expect(server.hitsOf(url), 0);
      },
      skip: _enabled ? false : skipMsg,
    );

    test('4. a URL that was never handed out is refused', () async {
      final port = SmokeRemotePort();
      final url = server.urlOf(newToken(), 'not-handed-out');
      final rig = await newRig(port);
      await rig.engine.load(
        local(1, 'a.wav'),
        play: true,
        start: const Duration(seconds: 2),
      );
      final id = int.parse(await rig.engine.get('playlist/0/id'));
      final appended = await appendEntry(rig.engine, url, currentId: id);
      expect(appended, isNotNull);
      await until(
        () => rig.hookFor((p) => p == url) != null,
        what: 'the hook to see the appended URL',
      );
      final h = rig.hookFor((p) => p == url)!;
      note('case 4 hook read-back: ${jsonEncode(h)}');
      expect(h['stream-open-filename'], 'hilody-refused://');
      expect(server.hitsOf(url), 0);
      expect(port.calls, isEmpty);
    }, skip: _enabled ? false : skipMsg);

    test(
      '5. nothing freezes while an open waits; a 10 s first byte plays',
      () async {
        final port = SmokeRemotePort()..gate = Completer<void>();
        final url = server.urlOf(newToken(), 'held-open');
        port.allow(url);
        final rig = await newRig(port);
        // Pre-start so the first command is not the one that pays for init.
        await rig.engine.load(local(9, 'b.wav'), play: false);
        await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 9);

        await rig.engine.load(remote(1, url), play: true);
        await until(
          () => port.calls.isNotEmpty,
          what: 'openOptionsFor to be called',
        );
        expect(port.calls, [url]);
        final t = <String, Duration>{};
        t['pause'] = await timed(rig.engine.pause);
        t['seek'] = await timed(
          () => rig.engine.seek(const Duration(seconds: 1)),
        );
        t['setVolume'] = await timed(() => rig.engine.setVolume(80));
        t['setNext(local)'] = await timed(
          () => rig.engine.setNext(local(2, 'b.wav')),
        );
        t['load(local)'] = await timed(
          () => rig.engine.load(local(3, 'a.wav'), play: true),
        );
        note(
          'case 5: during a held open, ms: '
          '${t.entries.map((e) => '${e.key}=${e.value.inMilliseconds}').join(' ')}',
        );
        for (final e in t.entries) {
          expect(e.value, lessThan(const Duration(seconds: 1)), reason: e.key);
        }
        await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 3);
        expect(await rig.engine.get('path'), endsWith('a.wav'));
        expect(await rig.engine.get('pause'), 'no');
        expect(server.hitsOf(url), 0, reason: 'the held URL got no request');
        expect(port.abandoned[url], isTrue, reason: 'abandoned completed');
        port.gate!.complete();

        // First byte held 10 s after the options were given.
        final slow = server.urlOf(newToken(), 'slow-first-byte');
        port.gate = null;
        port.allow(slow);
        server.holdFirstByte[Uri.parse(slow).path] = const Duration(
          seconds: 10,
        );
        final sw = Stopwatch()..start();
        await rig.engine.load(remote(4, slow), play: true);
        await rig.rec.waitFor<EngineLoaded>(
          (e) => e.token.entryId == 4,
          timeout: const Duration(seconds: 30),
          what: 'the slow stream to open',
        );
        note(
          'case 5: 10 s first byte, loaded after ${sw.elapsedMilliseconds} ms',
        );
        expect(sw.elapsed, greaterThan(const Duration(seconds: 9)));
        expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
        expect(rig.rec.of<EngineFailed>(), isEmpty);
      },
      skip: _enabled ? false : skipMsg,
      timeout: const Timeout(Duration(seconds: 90)),
    );

    test('6. no token in logs or temp files', () async {
      final port = SmokeRemotePort();
      final token = newToken();
      final url = server.urlOf(token, 'shape-of-you');
      port.allow(url);
      // Verbose: mpv prints the URL it opens at this level (never at warn), so
      // the log can really contain the token if the code leaked it.
      final verbose = <String>[];
      final rig = await newRig(port, level: MPVLogLevel.v, sink: verbose);
      await rig.engine.load(remote(1, url), play: true);
      await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 1);
      // reuse-ok: test-real-sleep: negative-wait: real mpv keeps logging after load; the leak check below needs its lines to have arrived
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(verbose, isNotEmpty, reason: 'the verbose log must have lines');
      expect(
        verbose.any((l) => l.contains('127.0.0.1:${server.port}')),
        isTrue,
        reason: 'control: mpv names the loopback host, so URLs can be seen',
      );
      note(
        'case 6: ${verbose.length} verbose mpv lines captured, '
        '${verbose.where((l) => l.contains(token)).length} carry the raw token',
      );
      for (final l in verbose.where((l) => l.contains('127.0.0.1'))) {
        note('case 6 mpv line with the host: $l');
      }

      final leaks = <String>[];
      for (final t in tokens) {
        leaks.addAll(
          appLogs.where((l) => l.contains(t)).map((l) => 'app log: ${red(l)}'),
        );
        leaks.addAll(
          mpvLines.where((l) => l.contains(t)).map((l) => 'mpv log: ${red(l)}'),
        );
        // The raw verbose lines carry the URL (see the count above); what the
        // app would log from them goes through `scrubPaths` and must not.
        leaks.addAll(
          verbose
              .map(scrubPaths)
              .where((l) => l.contains(t))
              .map((l) => 'redacted mpv line: ${red(l)}'),
        );
      }
      // The raw verbose lines hold the token (mpv prints the URL); the app
      // logs only warn lines, scrubbed. Scrubbing them must remove it.
      expect(
        verbose.any((l) => l.contains(token)),
        isTrue,
        reason: 'control: the raw verbose line carries the token',
      );
      for (final l in verbose) {
        if (scrubPaths(l).contains(token)) leaks.add('scrubbed: ${red(l)}');
      }
      note(
        'case 6: scanned ${appLogs.length} app log records, '
        '${mpvLines.length} mpv lines for ${tokens.length} tokens',
      );

      // Files created in the system temp folder during the group (the music
      // fixtures of this test excepted).
      final own = tempDir().path;
      var scanned = 0;
      void scan(FileSystemEntity e, int depth) {
        if (e.path == own) return;
        try {
          if (e is File) {
            if (e.statSync().modified.isBefore(groupStart) ||
                e.lengthSync() > 5 * 1024 * 1024) {
              return;
            }
            scanned++;
            final text = latin1.decode(e.readAsBytesSync());
            for (final t in tokens) {
              if (text.contains(t)) leaks.add('temp file ${e.path}');
            }
          } else if (e is Directory && depth < 3) {
            for (final c in e.listSync(followLinks: false)) {
              scan(c, depth + 1);
            }
          }
        } on FileSystemException {
          // not readable (another user's file): not ours
        }
      }

      // Control: the scan must find a token it is given, or "no leak" proves
      // nothing.
      final control = Directory.systemTemp.createTempSync('hilody_scan_ctl')
        ..createSync();
      File('${control.path}/c.txt').writeAsStringSync('x${tokens.first}y');
      final before = leaks.length;
      scan(control, 1);
      control.deleteSync(recursive: true);
      expect(leaks.length, before + 1, reason: 'the scan sees a planted token');
      leaks.removeRange(before, leaks.length);

      scan(Directory.systemTemp, 0);
      note('case 6: scanned $scanned temp files created since the group began');
      expect(leaks, isEmpty);
    }, skip: _enabled ? false : skipMsg);

    test('8. the speed survives a raw remote loadfile', () async {
      final port = SmokeRemotePort();
      final url = server.urlOf(newToken(), 'shape-of-you');
      port.allow(url);
      final rig = await newRig(port);
      await rig.engine.setSpeed(1.5);
      await rig.engine.load(remote(1, url, speed: 1.5), play: true);
      await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 1);
      expect(double.parse(await rig.engine.get('speed')), 1.5);
      expect(await rig.engine.get('audio-pitch-correction'), 'yes');
      // A second remote open replaces the first: still the same speed.
      await rig.engine.load(remote(2, url, speed: 1.5), play: true);
      await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 2);
      expect(double.parse(await rig.engine.get('speed')), 1.5);
      expect(rig.rec.of<EngineFailed>(), isEmpty);
    }, skip: _enabled ? false : skipMsg);

    test('7. mpv cache numbers for a loopback stream', () async {
      final port = SmokeRemotePort();
      final url = big.urlOf(newToken(), 'blinding-lights');
      port.allow(url);
      final rig = await newRig(port);
      await rig.engine.load(remote(1, url), play: true);
      await rig.rec.waitFor<EngineLoaded>((e) => e.token.entryId == 1);
      // reuse-ok: test-real-sleep: clock-under-test: real mpv fills its demuxer cache over wall time; the cache properties read below are what is measured
      await Future<void>.delayed(const Duration(seconds: 5));
      final props = [
        'demuxer-cache-state',
        'demuxer-cache-duration',
        'demuxer-cache-time',
        'demuxer-cache-idle',
        'cache-speed',
        'demuxer-donate-buffer',
        'cache',
        'cache-secs',
        'cache-buffering-state',
        'time-pos',
        'demuxer-max-bytes',
        'demuxer-readahead-secs',
      ];
      for (final p in props) {
        String v;
        try {
          v = await rig.engine.get(p);
        } on Object catch (e) {
          v = '<${e.runtimeType}>';
        }
        note('case 7: $p = "$v"');
      }
      note(
        'case 7: server requests ${big.hitsOf(url)}, '
        'ranges ${big.ranges[Uri.parse(url).path]}',
      );
      expect(rig.rec.of<EngineFailed>(), isEmpty);
    }, skip: _enabled ? false : skipMsg);
  });
}
