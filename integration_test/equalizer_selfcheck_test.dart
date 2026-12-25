import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

/// The equalizer through the libmpv the app ships, which on Android is older
/// and has fewer filters than the desktop one. mpv renders into a file
/// (`ao=pcm`), so nothing is heard and the levels can be measured.
///
/// Prints `[eq] ...` lines for the report.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('hilody_eq');
    // -6 dBFS: room for a boost of 6 dB, none for 12.
    File('${dir.path}/tone.wav').writeAsBytesSync(_tone(1000, 0.5, seconds: 4));
    File('${dir.path}/long.wav')
        .writeAsBytesSync(_tone(1000, 0.5, seconds: 60));
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  EngineMedia media(int id, String name) => EngineMedia(
    EngineToken(entryId: id, generation: 1, handoff: id),
    '${dir.path}/$name',
  );

  List<double> only1k(double db) => [
    for (final f in equalizerFrequencies) f == 1000 ? db : 0,
  ];

  /// Peak and level (RMS, dBFS) of the tone after [state].
  Future<({double peak, double rms})> render(EqualizerState state) async {
    final out = File('${dir.path}/out.pcm');
    final engine = MediaKitEngine();
    try {
      await engine.set('ao', 'pcm');
      await engine.set('ao-pcm-file', out.path);
      await engine.set('ao-pcm-waveheader', 'no');
      await engine.set('audio-format', 's16');
      await engine.set('audio-samplerate', '48000');
      await engine.set('audio-channels', 'stereo');
      await engine.setEqualizer(state);
      final ended = engine.events.firstWhere((e) => e is EngineEnded);
      await engine.load(media(1, 'tone.wav'), play: true);
      await ended.timeout(const Duration(seconds: 20));
    } finally {
      await engine.dispose();
    }
    final all = Int16List.sublistView(out.readAsBytesSync());
    // The first second holds the filters settling.
    final body = Int16List.sublistView(all, 48000 * 2, all.length - 9600);
    var peak = 0;
    var sum = 0.0;
    for (final s in body) {
      peak = math.max(peak, s.abs());
      sum += s * s.toDouble();
    }
    double db(double v) => 20 * math.log(v / 32768) / math.ln10;
    return (peak: db(peak.toDouble()), rms: db(math.sqrt(sum / body.length)));
  }

  testWidgets('levels of a 1 kHz tone', (tester) async {
    await tester.runAsync(() async {
      final flat = await render(EqualizerState());
      debugPrint('[eq] off: $flat');
      for (final (db, auto, change) in [
        (6.0, false, 6.0),
        (-12.0, false, -12.0),
        // Lowered by as much as it is raised: back where it was, unclipped.
        (12.0, true, 0.0),
      ]) {
        final got = await render(
          EqualizerState(enabled: true, gains: only1k(db), autoVolume: auto),
        );
        debugPrint('[eq] 1 kHz $db dB, auto volume $auto: $got');
        expect(got.rms - flat.rms, closeTo(change, 0.3), reason: '$db dB');
        // A sine that is not clipped peaks 3 dB over its RMS level.
        expect(got.peak - got.rms, closeTo(3.01, 0.15), reason: '$db dB');
      }
    });
  });

  testWidgets('forty changes while playing leave the player running', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final engine = MediaKitEngine();
      try {
        await engine.set('ao', 'null');
        await engine.load(media(2, 'long.wav'), play: true);
        await engine.position.firstWhere((p) => p > Duration.zero);
        Future<double> at() async => double.parse(await engine.get('time-pos'));
        final from = await at();
        final watch = Stopwatch()..start();
        late EqualizerState last;
        for (var i = 0; i < 40; i++) {
          last = EqualizerState(
            enabled: true,
            gains: [for (var b = 0; b < 10; b++) ((i + b) % 25) - 12.0],
          );
          await engine.setEqualizer(last).timeout(const Duration(seconds: 5));
        }
        final went = await at() - from;
        final took = watch.elapsedMilliseconds / 1000;
        debugPrint('[eq] 40 changes in $took s, played $went s');
        expect(await engine.get('af'), contains('equalizer@b9='));
        expect(went, closeTo(took, took * 0.15 + 0.5));

        await engine.seek(const Duration(seconds: 40));
        await engine.position
            .firstWhere((p) => p > const Duration(seconds: 41))
            .timeout(const Duration(seconds: 10));
        await engine.setEqualizer(EqualizerState());
        expect(await engine.get('af'), isEmpty);
      } finally {
        await engine.dispose();
      }
    });
  });
}

/// A stereo 16-bit sine at 48 kHz.
Uint8List _tone(double hz, double amplitude, {required int seconds}) {
  const rate = 48000;
  final frames = rate * seconds;
  final data = ByteData(44 + frames * 4);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + frames * 4, Endian.little);
  text(8, 'WAVEfmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 2, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 4, Endian.little)
    ..setUint16(32, 4, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, frames * 4, Endian.little);
  for (var i = 0; i < frames; i++) {
    final v = (32767 * amplitude * math.sin(2 * math.pi * hz * i / rate))
        .round();
    data
      ..setInt16(44 + i * 4, v, Endian.little)
      ..setInt16(46 + i * 4, v, Endian.little);
  }
  return data.buffer.asUint8List();
}
