import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:media_kit/media_kit.dart';

import '../../playback/support/remote_loopback.dart';
import '../../support/async_settle.dart';
import 'support/proxy_rig.dart';
import 'support/sniff_bytes.dart';

/// The libmpv cases are opt-in (`HILODY_MPV_SMOKE=1`). `ao=null`: nothing is
/// played aloud.
final _enabled = Platform.environment['HILODY_MPV_SMOKE'] == '1';

Uint8List _fixture(String name) =>
    File('integration_test/fixtures/music/$name').readAsBytesSync();

Future<ProxyRig> _rig(Uint8List body, String mime) async {
  final rig = await ProxyRig.start(body: body);
  addTearDown(rig.close);
  rig.w.scriptStream(mime: mime);
  return rig;
}

void main() {
  group('the bytes decide the format, not the label', () {
    for (final (name, mime, magic, format, type) in [
      ('FLAC labelled mpeg', 'audio/mpeg', 'fLaC', 'flac', 'audio/flac'),
      ('Ogg labelled mpeg', 'audio/mpeg', 'OggS', 'ogg', 'audio/ogg'),
      ('mp3 labelled flac', 'audio/flac', null, 'mp3', 'audio/mpeg'),
    ]) {
      test(name, () async {
        final body = magic == null
            ? mp3Stream(10000)
            : concat([text(magic), zeros(10000)]);
        final rig = await _rig(body, mime);
        final url = rig.url();
        expect((await rig.w.open(url))?.format, format);
        final got = await rig.get(url);
        expect(got.headers['content-type'], type);
        expect(got.body, body);
      });
    }

    test('a tag over several chunks is served byte for byte', () async {
      final body = concat([
        id3Tag(10000, body: mp3Stream(10000)),
        mp3Stream(8000),
      ]);
      final rig = await ProxyRig.start(
        body: body,
        limits: const ProxyLimits(
          chunkBytes: 4096,
          readBytes: 1024,
          markerScan: 1024,
          maxTagBytes: 16384,
          minChunkProgress: 100,
        ),
      );
      addTearDown(rig.close);
      final url = rig.url();
      expect((await rig.w.open(url))?.format, 'mp3');
      expect((await rig.get(url)).body, body);
    });

    for (final (name, body) in [
      ('HTML', concat([text('<html><body>gone</body></html>'), zeros(2000)])),
      (
        'a playlist behind fLaC',
        concat([text('fLaC'), m3uText(), zeros(2000)]),
      ),
    ]) {
      test('$name labelled flac is refused', () async {
        final rig = await _rig(body, 'audio/flac');
        expect(await rig.w.open(rig.url()), isNull);
      });
    }
  });

  group('real libmpv through the proxy', () {
    setUpAll(() {
      if (_enabled) MediaKit.ensureInitialized();
    });

    for (final (file, mime, format, codec) in [
      ('row_no_artist.flac', 'audio/flac', 'flac', 'flac'),
      ('ogg_plain.ogg', 'audio/ogg', 'ogg', 'vorbis'),
    ]) {
      test('$format loads pinned, seeks and keeps its format', () async {
        final rig = await _rig(_fixture(file), mime);
        final url = '${rig.url()}';
        final options = await rig.w.open(rig.url());
        final port = SmokeRemotePort()..allow(url, options!.format);
        final engine = MediaKitEngine(player: Player(), remote: port);
        addTearDown(engine.dispose);
        final events = EngineRecorder(engine.events);
        await engine.set('ao', 'null');
        await engine.load(
          EngineMedia.remote(
            const EngineToken(entryId: 1, generation: 1, handoff: 1),
            url,
          ),
          play: false,
        );
        await events.waitFor<EngineLoaded>((e) => true);
        expect(await engine.get('file-format'), format);
        expect(await engine.get('audio-codec-name'), codec);
        await engine.seek(const Duration(seconds: 2));
        var at = 0.0;
        await until(() async {
          at = double.tryParse(await engine.get('time-pos')) ?? 0;
          return at > 1.5;
        }, what: 'the seek to land');
        expect(at, closeTo(2, 0.5));
        expect(await engine.get('file-format'), format);
        expect(events.of<EngineFailed>(), isEmpty);
      }, skip: _enabled ? false : 'set HILODY_MPV_SMOKE=1 to load libmpv');
    }
  });
}
