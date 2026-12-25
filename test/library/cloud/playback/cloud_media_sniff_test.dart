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

// Independently specified format sets (never derived from production constants).
const _expectedCloudFormats = <String>{
  'mp3',
  'mov',
  'flac',
  'ogg',
  'wav',
  'aiff',
  'ape',
  'wv',
  'dsf',
  'aac',
};
const _expectedPluginFormats = <String>{
  'mp3',
  'mov',
  'matroska',
  'flac',
  'ogg',
};
const _expectedCloudOnlyFormats = <String>{
  'wav',
  'aiff',
  'ape',
  'wv',
  'dsf',
  'aac',
};

// Literal byte header fixtures for each supported and refused format.
const _flacMagic = <int>[0x66, 0x4C, 0x61, 0x43];
const _oggMagic = <int>[0x4F, 0x67, 0x67, 0x53];
const _wavMagic = <int>[
  0x52,
  0x49,
  0x46,
  0x46,
  0x24,
  0x00,
  0x00,
  0x00,
  0x57,
  0x41,
  0x56,
  0x45,
];
const _aiffMagic = <int>[
  0x46,
  0x4F,
  0x52,
  0x4D,
  0x00,
  0x00,
  0x00,
  0x24,
  0x41,
  0x49,
  0x46,
  0x46,
];
const _aifcMagic = <int>[
  0x46,
  0x4F,
  0x52,
  0x4D,
  0x00,
  0x00,
  0x00,
  0x24,
  0x41,
  0x49,
  0x46,
  0x43,
];
const _apeMagic = <int>[0x4D, 0x41, 0x43, 0x20];
const _wvMagic = <int>[0x77, 0x76, 0x70, 0x6B];
const _dsfMagic = <int>[0x44, 0x53, 0x44, 0x20];
const _adtsMpeg4Magic = <int>[0xFF, 0xF1, 0x50, 0x80];
const _adtsMpeg2Magic = <int>[0xFF, 0xF9, 0x50, 0x80];
const _ebmlMagic = <int>[0x1A, 0x45, 0xDF, 0xA3];
const _mp4FtypMagic = <int>[
  0x00,
  0x00,
  0x00,
  0x18,
  0x66,
  0x74,
  0x79,
  0x70,
  0x69,
  0x73,
  0x6F,
  0x6D,
  0x00,
  0x00,
  0x02,
  0x00,
  0x69,
  0x73,
  0x6F,
  0x6D,
  0x6D,
  0x70,
  0x34,
  0x31,
];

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
      'wav': _wavMagic,
      'aiff': _aiffMagic,
      'aifc': _aifcMagic,
      'ape': _apeMagic,
      'wv': _wvMagic,
      'dsf': _dsfMagic,
      'aac-mpeg4': _adtsMpeg4Magic,
      'aac-mpeg2': _adtsMpeg2Magic,
    };

    final expectedFormat = <String, String>{
      'wav': 'wav',
      'aiff': 'aiff',
      'aifc': 'aiff',
      'ape': 'ape',
      'wv': 'wv',
      'dsf': 'dsf',
      'aac-mpeg4': 'aac',
      'aac-mpeg2': 'aac',
    };

    test('cloud and plugin sniff allowlists match documented sets exactly', () {
      expect(cloudSniffFormats, _expectedCloudFormats);
      expect(pluginSniffFormats, _expectedPluginFormats);
    });

    cloudOnly.forEach((name, magic) {
      test('accepts $name on cloud and refuses on plugin', () {
        final body = _padded(magic);
        expect(_sniffCloud(body), _format(expectedFormat[name]!));
        expect(_sniffPlugin(body), isA<SniffRefused>());
      });
    });

    test('accepts mp3 and mov on both routes; matroska on plugin only', () {
      expect(_sniffCloud(mp3Stream(_window)), _format('mp3'));
      expect(_sniffPlugin(mp3Stream(_window)), _format('mp3'));
      expect(_sniffCloud(_padded(_mp4FtypMagic)), _format('mov'));
      expect(_sniffPlugin(_padded(_mp4FtypMagic)), _format('mov'));
      expect(_sniffPlugin(_padded(_ebmlMagic)), _format('matroska'));
      expect(_sniffCloud(_padded(_ebmlMagic)), isA<SniffRefused>());
    });

    test('accepts FLAC and Ogg on both routes', () {
      for (final (magic, format) in [
        (_flacMagic, 'flac'),
        (_oggMagic, 'ogg'),
      ]) {
        expect(_sniffCloud(_padded(magic)), _format(format));
        expect(_sniffPlugin(_padded(magic)), _format(format));
      }
    });

    test('accepts ID3v2 then FLAC on both routes, ADTS on cloud only', () {
      final id3Flac = concat([id3Tag(64), _flacMagic, zeros(_window)]);
      final id3Aac = concat([id3Tag(64), _adtsMpeg4Magic, zeros(_window)]);
      expect(_sniffCloud(id3Flac), _format('flac'));
      expect(_sniffCloud(id3Aac), _format('aac'));
      expect(_sniffPlugin(id3Flac), _format('flac'));
      expect(_sniffPlugin(id3Aac), isA<SniffRefused>());
    });

    test('refuses non-audio containers, playlists and reserved ADTS rates', () {
      final bad = <String, List<int>>{
        'RIFF AVI': [
          0x52,
          0x49,
          0x46,
          0x46,
          0x24,
          0x00,
          0x00,
          0x00,
          0x41,
          0x56,
          0x49,
          0x20,
        ],
        'FORM ILBM': [
          0x46,
          0x4F,
          0x52,
          0x4D,
          0x00,
          0x00,
          0x00,
          0x24,
          0x49,
          0x4C,
          0x42,
          0x4D,
        ],
        'ADTS reserved freq 15': [0xFF, 0xF1, 0x7C, 0x80],
        'HTML': text('<html><body>error</body></html>'),
        'JSON': text('{"error":"not audio"}'),
        'FLAC with embedded m3u': [..._flacMagic, ...m3uText()],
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

    test('route format sets match documented cloud and plugin lists', () {
      expect(remoteFormats(_cloudUrl), _expectedCloudFormats);
      expect(remoteFormats(_pluginUrl), _expectedPluginFormats);
    });

    for (final format in _expectedCloudFormats) {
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

    for (final format in _expectedPluginFormats) {
      test(
        'source-plugin pins $format with protocol_whitelist=[none]',
        () async {
          expect(await runHook(_pluginUrl, format), HookOutcome.pinned);
          expect(mpv.props['file-local-options/demuxer-lavf-format'], format);
          expect(codes, isEmpty);
        },
      );
    }

    for (final format in _expectedCloudOnlyFormats) {
      test('source-plugin refuses cloud-only format $format', () async {
        expect(await runHook(_pluginUrl, format), HookOutcome.refused);
        expect(codes, [(_token, codeOptionsNotApplied)]);
        expect(mpv.props['stream-open-filename'], refusedStreamUrl);
      });
    }

    for (final refused in ['matroska', 'hls']) {
      test('source-cloud refuses $refused outside its allowlist', () async {
        expect(await runHook(_cloudUrl, refused), HookOutcome.refused);
        expect(codes, [(_token, codeOptionsNotApplied)]);
        expect(mpv.props['stream-open-filename'], refusedStreamUrl);
      });
    }
  });
}
