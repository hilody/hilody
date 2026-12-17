import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/handed_out_urls.dart';
import 'package:hilody/src/playback/data/remote_load_hook.dart';
import 'package:hilody/src/playback/data/stream_proxy/media_sniff.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../../online/proxy/support/sniff_bytes.dart';
import '../../../playback/support/fake_mpv_console.dart';

const _window = 64 * 1024;
const _big = 10 * 1024 * 1024;
const _token = EngineToken(entryId: 11, generation: 1, handoff: 1);
const _cloudUrl = 'http://127.0.0.1:4000/secrettoken/source-cloud/src:abc/7';
const _pluginUrl =
    'http://127.0.0.1:4000/secrettoken/source-plugin/inst-1/1/song';

Uint8List _padded(List<int> header) => concat([header, zeros(_window)]);

SniffResult _sniffCloud(List<int> head, {int total = _big}) => sniffMedia(
  Uint8List.fromList(head),
  total: total,
  allowed: cloudSniffFormats,
);

SniffResult _sniffPlugin(List<int> head, {int total = _big}) =>
    sniffMedia(Uint8List.fromList(head), total: total);

Matcher _format(String f) =>
    isA<SniffFormat>().having((r) => r.format, 'format', f);

void main() {
  group('cloud media sniff', () {
    final cloudOnly = <String, List<int>>{
      'flac': text('fLaC'),
      'ogg': text('OggS'),
      'wav': [...text('RIFF'), 0x24, 0, 0, 0, ...text('WAVE')],
      'aiff': [...text('FORM'), 0, 0, 0, 0x24, ...text('AIFF')],
      'aifc': [...text('FORM'), 0, 0, 0, 0x24, ...text('AIFC')],
      'ape': text('MAC '),
      'wv': text('wvpk'),
      'dsf': text('DSD '),
      'aac-mpeg4': [0xFF, 0xF1, 0x50, 0x80],
      'aac-mpeg2': [0xFF, 0xF9, 0x50, 0x80],
    };

    final expectedFormat = <String, String>{
      'flac': 'flac',
      'ogg': 'ogg',
      'wav': 'wav',
      'aiff': 'aiff',
      'aifc': 'aiff',
      'ape': 'ape',
      'wv': 'wv',
      'dsf': 'dsf',
      'aac-mpeg4': 'aac',
      'aac-mpeg2': 'aac',
    };

    cloudOnly.forEach((name, magic) {
      test('accepts $name on cloud and refuses on plugin', () {
        final body = _padded(magic);
        expect(_sniffCloud(body), _format(expectedFormat[name]!));
        expect(_sniffPlugin(body), isA<SniffRefused>());
      });
    });

    test('accepts mp3, mov and matroska on both routes', () {
      expect(_sniffCloud(mp3Stream(_window)), _format('mp3'));
      expect(_sniffCloud(_padded(ftyp(32))), _format('mov'));
      expect(_sniffCloud(_padded(ebml())), _format('matroska'));
    });

    test('accepts ID3v2 followed by FLAC or ADTS on cloud only', () {
      final id3Flac = concat([id3Tag(64), text('fLaC'), zeros(_window)]);
      final id3Aac = concat([
        id3Tag(64),
        [0xFF, 0xF1, 0x50, 0x80],
        zeros(_window),
      ]);
      expect(_sniffCloud(id3Flac), _format('flac'));
      expect(_sniffCloud(id3Aac), _format('aac'));
      expect(_sniffPlugin(id3Flac), isA<SniffRefused>());
      expect(_sniffPlugin(id3Aac), isA<SniffRefused>());
    });

    test('refuses non-audio containers, playlists and reserved ADTS rates', () {
      final bad = <String, List<int>>{
        'RIFF AVI': [...text('RIFF'), 0x24, 0, 0, 0, ...text('AVI ')],
        'FORM ILBM': [...text('FORM'), 0, 0, 0, 0x24, ...text('ILBM')],
        'ADTS reserved freq 15': [0xFF, 0xF1, 0x7C, 0x80],
        'HTML': text('<html><body>error</body></html>'),
        'JSON': text('{"error":"not audio"}'),
        'FLAC with embedded m3u': [...text('fLaC'), ...m3uText()],
        'unknown bytes': [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08],
      };
      bad.forEach((name, bytes) {
        expect(_sniffCloud(_padded(bytes)), isA<SniffRefused>(), reason: name);
      });
    });

    test('contentTypeOf returns audio MIME types for cloud formats', () {
      expect(contentTypeOf('flac'), 'audio/flac');
      expect(contentTypeOf('ogg'), 'audio/ogg');
      expect(contentTypeOf('wav'), 'audio/wav');
      expect(contentTypeOf('aiff'), 'audio/aiff');
      expect(contentTypeOf('ape'), 'audio/x-ape');
      expect(contentTypeOf('wv'), 'audio/x-wavpack');
      expect(contentTypeOf('dsf'), 'audio/x-dsf');
      expect(contentTypeOf('aac'), 'audio/aac');
    });
  });

  group('route-scoped load hook allowlist', () {
    late FakeMpvConsole mpv;
    late HandedOutSlots slots;
    late List<(EngineToken, String)> codes;

    setUp(() {
      mpv = FakeMpvConsole();
      slots = HandedOutSlots();
      codes = [];
    });

    Future<HookOutcome> runHook(String url, String format) {
      slots.replaceWith(
        LoadSlot(
          token: _token,
          url: url,
          options: RemoteOpenOptions(format),
          start: Duration.zero,
          abandoned: Completer<void>(),
        ),
      );
      mpv.props['path'] = url;
      return runRemoteLoadHook(
        mpv: mpv,
        slots: slots,
        onCode: (t, c) => codes.add((t, c)),
      );
    }

    for (final format in cloudRemoteFormats) {
      test(
        'source-cloud pins $format with protocol_whitelist=[none]',
        () async {
          expect(await runHook(_cloudUrl, format), HookOutcome.pinned);
          expect(mpv.props['file-local-options/demuxer-lavf-format'], format);
          expect(
            mpv.props['file-local-options/demuxer-lavf-o'],
            format == 'mp3'
                ? 'protocol_whitelist=none,usetoc=1'
                : 'protocol_whitelist=none',
          );
          expect(codes, isEmpty);
        },
      );
    }

    for (final format in cloudRemoteFormats.difference(pluginRemoteFormats)) {
      test('source-plugin refuses cloud-only format $format', () async {
        expect(await runHook(_pluginUrl, format), HookOutcome.refused);
        expect(codes, [(_token, codeOptionsNotApplied)]);
        expect(mpv.props['stream-open-filename'], refusedStreamUrl);
      });
    }

    test('source-cloud refuses formats outside its allowlist', () async {
      expect(await runHook(_cloudUrl, 'hls'), HookOutcome.refused);
      expect(codes, [(_token, codeOptionsNotApplied)]);
      expect(mpv.props['stream-open-filename'], refusedStreamUrl);
    });
  });
}
