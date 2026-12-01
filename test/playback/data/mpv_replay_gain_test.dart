import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/replay_gain.dart';

import '../support/fake_mpv_console.dart';

const _names = {'replaygain-preamp', 'replaygain-clip', 'replaygain'};

/// A console that stores the ReplayGain names, can fail them, and can hold
/// `loadfile` open.
class _Mpv extends FakeMpvConsole {
  _Mpv() : super(accepted: {..._names});

  /// Fails every ReplayGain set while true.
  bool failing = false;

  /// When set, `loadfile` waits for it.
  Future<void>? loadGate;

  List<(String, String)> get rgSets => [
    for (final s in sets)
      if (_names.contains(s.$1)) s,
  ];

  @override
  Future<void> set(String name, String value) async {
    if (failing && _names.contains(name)) throw StateError('set refused');
    await super.set(name, value);
  }

  @override
  Future<void> command(List<String> args) async {
    await super.command(args);
    if (args.first == 'loadfile') await loadGate;
  }
}

const _track = ReplayGainOptions(mode: 'track', preampDb: 3, clip: 'no');
const _album = ReplayGainOptions(mode: 'album', preampDb: 3, clip: 'no');

void main() {
  late _Mpv mpv;
  late MediaKitEngine engine;

  setUp(() {
    mpv = _Mpv();
    engine = MediaKitEngine(mpv: mpv);
  });
  tearDown(() => engine.dispose());

  test('the start value is the engine default: it sends nothing', () async {
    await engine.setReplayGain(ReplayGainOptions.engineDefault);
    expect(mpv.rgSets, isEmpty);
  });

  test('sets preamp, then clip, then mode', () async {
    await engine.setReplayGain(_track);
    expect(mpv.rgSets, [
      ('replaygain-preamp', '3.00'),
      ('replaygain-clip', 'no'),
      ('replaygain', 'track'),
    ]);
    expect(mpv.props['replaygain'], 'track');
  });

  test('the same options again send nothing', () async {
    await engine.setReplayGain(_track);
    mpv.sets.clear();
    await engine.setReplayGain(_track);
    expect(mpv.rgSets, isEmpty);
  });

  test('a change sends all three again, in order', () async {
    await engine.setReplayGain(_track);
    mpv.sets.clear();
    await engine.setReplayGain(_album);
    expect(mpv.rgSets.map((s) => s.$1), [
      'replaygain-preamp',
      'replaygain-clip',
      'replaygain',
    ]);
    expect(mpv.props['replaygain'], 'album');
  });

  test('a failed set is not thrown and is tried again next time', () async {
    mpv.failing = true;
    await engine.setReplayGain(_track);
    expect(mpv.props.containsKey('replaygain'), isFalse);

    mpv.failing = false;
    await engine.setReplayGain(_track);
    expect(mpv.props['replaygain'], 'track');
    expect(mpv.props['replaygain-preamp'], '3.00');
  });

  test('back to the default after a failure sends nothing', () async {
    mpv.failing = true;
    await engine.setReplayGain(_track);
    mpv.failing = false;
    await engine.setReplayGain(ReplayGainOptions.engineDefault);
    expect(mpv.rgSets, isEmpty);
  });

  test('a set is not held behind a slow pending command', () async {
    final gate = Completer<void>();
    mpv.loadGate = gate.future;
    final load = engine.load(
      const EngineMedia(
        EngineToken(entryId: 1, generation: 1, handoff: 1),
        '/music/a.flac',
      ),
      play: true,
    );
    await pumpEventQueue();
    expect(mpv.commands.where((c) => c.first == 'loadfile'), isNotEmpty);

    await engine.setReplayGain(_track).timeout(const Duration(seconds: 2));
    expect(mpv.props['replaygain'], 'track');

    gate.complete();
    await load;
  });

  test('a set after dispose does nothing', () async {
    await engine.dispose();
    await engine.setReplayGain(_track);
    expect(mpv.rgSets, isEmpty);
  });
}
