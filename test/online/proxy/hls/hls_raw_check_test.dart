import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_raw_check.dart';
import 'package:kanaru/src/online/domain/hls/hls_values.dart';

void main() {
  final base = Uri.parse('https://cdn.example.com/a/index.m3u8');

  bool? check(String playlist, Uri target) =>
      rawEqualOf(utf8.encode(playlist), base, target);

  String body(String line) => '#EXTM3U\n#EXTINF:4,\n$line\n';

  group('the URL handed to the fetch is the raw one', () {
    test('escaped relative and absolute lines: true', () {
      for (final line in [
        'seg%7e.ts?s=%7e|^&x=%2f',
        '../b/s%7E.ts?k=%ab',
        '/r/%2f%2F/s.ts',
        'https://cdn.example.com/p%7eq/s.ts?a=%7e|',
      ]) {
        expect(
          check(body(line), resolveHlsUri(base, line)),
          isTrue,
          reason: line,
        );
      }
    });

    test('plain lines: true', () {
      expect(
        check(body('s1.ts?x=1'), resolveHlsUri(base, 's1.ts?x=1')),
        isTrue,
      );
      expect(check(body('s1.ts'), resolveHlsUri(base, 's1.ts')), isTrue);
    });

    test('a URI attribute is found too', () {
      const line = '#EXT-X-MAP:URI="init%7e.mp4?t=%7E"';
      final target = resolveHlsUri(base, 'init%7e.mp4?t=%7E');
      expect(check('#EXTM3U\n$line\n#EXTINF:4,\ns.ts\n', target), isTrue);
    });
  });

  group('the URL handed to the fetch was normalised', () {
    test('escaped lines: false', () {
      for (final line in [
        'seg%7e.ts?s=%7e|^',
        'https://cdn.example.com/p%7e/s.ts',
      ]) {
        final normalised = Uri.parse(resolveHlsUri(base, line).toString());
        expect(check(body(line), normalised), isFalse, reason: line);
      }
    });

    test('a different query: false', () {
      final line = 's.ts?a=%7e';
      expect(
        check(body(line), Uri.parse('https://cdn.example.com/a/s.ts?a=~')),
        isFalse,
      );
    });
  });

  group('null when there is nothing to compare', () {
    test('no line names the target', () {
      expect(
        check(body('s.ts'), Uri.parse('https://cdn.example.com/other.ts')),
        isNull,
      );
    });

    test('a playlist that does not lex', () {
      expect(
        check('not a playlist', Uri.parse('https://cdn.example.com/a/s.ts')),
        isNull,
      );
    });
  });
}
