import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/hls/hls_values.dart';

import 'hls_test_support.dart';

void main() {
  final base = Uri.parse('https://cdn.example.com/a/b/index.m3u8?t=1');

  String resolve(String text, {Uri? from}) =>
      resolveHlsUri(from ?? base, text).toString();

  group('derived URLs keep the playlist text', () {
    test('an absolute line is returned as written', () {
      for (final text in [
        'https://h.example/p%7eq/%7E%2f%2F?sig=%7e%7E|^{}&x=%ab',
        'https://h.example/a/./b/../c.ts?q=a%2fb',
      ]) {
        final uri = resolveHlsUri(base, text);
        expect(uri.toString(), text);
        expect(uri.host, 'h.example');
        expect(uri.scheme, 'https');
      }
    });

    test('path and query are the raw text, as the request line needs', () {
      final uri = resolveHlsUri(base, 'https://h/a%7eb/c%2f?s=%7e|^{}&h=%ab');
      expect(uri.path, '/a%7eb/c%2f');
      expect(uri.query, 's=%7e|^{}&h=%ab');
      expect(uri.hasQuery, isTrue);
    });

    test('a relative ref is merged on the raw strings', () {
      expect(
        resolve('seg%7e1.ts?s=%7e%7E|x'),
        'https://cdn.example.com/a/b/seg%7e1.ts?s=%7e%7E|x',
      );
      expect(
        resolve('/r/%2f%2F/s.ts'),
        'https://cdn.example.com/r/%2f%2F/s.ts',
      );
      expect(
        resolve('//other.example/x%7e.ts'),
        'https://other.example/x%7e.ts',
      );
      expect(resolve('?k=%7e'), 'https://cdn.example.com/a/b/index.m3u8?k=%7e');
    });

    test('dot segments are removed as RFC 3986 says', () {
      expect(resolve('../c/./d.ts'), 'https://cdn.example.com/a/c/d.ts');
      expect(resolve('../../../../x.ts'), 'https://cdn.example.com/x.ts');
      expect(resolve('..'), 'https://cdn.example.com/a/');
      expect(resolve('.'), 'https://cdn.example.com/a/b/');
      expect(resolve('../%2e%2e/x'), 'https://cdn.example.com/a/%2e%2e/x');
    });

    test('a base that was itself raw keeps its escapes', () {
      final raw = resolveHlsUri(base, 'https://h/p%7e/index.m3u8?a=%7e');
      expect(resolve('s%7e.ts', from: raw), 'https://h/p%7e/s%7e.ts');
    });

    test('text a request line must not carry falls back to the parsed Uri', () {
      for (final text in ['a b.ts', 'a\rb.ts', 'café.ts', 'a"b.ts']) {
        final uri = resolveHlsUri(base, text);
        expect(
          uri.toString(),
          Uri.parse('https://cdn.example.com/a/b/$text').toString(),
        );
        expect(uri.toString().contains(RegExp(r'[\x00-\x20\x7f-￿]')), isFalse);
      }
    });

    test('== and hashCode follow Dart Uri for scheme and host case', () {
      final raw = resolveHlsUri(base, 'HTTPS://H.Example.com/x.ts?a=1');
      final plain = Uri(
        scheme: 'https',
        host: 'h.example.com',
        path: '/x.ts',
        query: 'a=1',
      );
      expect(raw.toString(), 'https://h.example.com/x.ts?a=1');
      expect(raw == plain, isTrue);
      expect(plain == raw, isTrue);
      expect(raw.hashCode, plain.hashCode);
      expect({plain}.contains(raw), isTrue);
    });

    test('a different raw path or query is not equal, both ways', () {
      final raw = resolveHlsUri(base, 'https://h/a%7e.ts');
      final plain = Uri.parse('https://h/a%7e.ts'); // normalised: /a~.ts
      expect(raw == plain, isFalse);
      expect(plain == raw, isFalse);
      final other = resolveHlsUri(base, 'https://h/a%7e.ts?x');
      expect(raw == other, isFalse);
    });

    test('removeFragment keeps the raw path and query', () {
      final raw = resolveHlsUri(base, 'https://h/a%7e.ts?s=%7e|#frag');
      final stripped = raw.removeFragment();
      expect(stripped.path, '/a%7e.ts');
      expect(stripped.query, 's=%7e|');
      expect(stripped.hasFragment, isFalse);
      expect(stripped.toString(), 'https://h/a%7e.ts?s=%7e|');
      expect(stripped.removeFragment(), same(stripped));
    });

    test('equals a Uri of the same text', () {
      final uri = resolveHlsUri(base, 'https://h/a.ts');
      expect(uri, Uri.parse('https://h/a.ts'));
      expect(Uri.parse('https://h/a.ts'), uri);
    });
  });

  group('through the parsers', () {
    test('segment, init, key and variant URLs keep their text', () {
      final parsed = parseMedia(
        media([
          '#EXT-X-KEY:METHOD=AES-128,URI="https://k.example/k%7e?t=%7E|"',
          '#EXTINF:4,',
          'seg%7e.ts?s=%7e|^',
        ]),
      );
      expect(
        parsed.segments.single.uri.toString(),
        'https://cdn.example.com/audio/seg%7e.ts?s=%7e|^',
      );
      expect(
        parsed.segments.single.key!.uri.toString(),
        'https://k.example/k%7e?t=%7E|',
      );
      final top = parseMaster(
        master(['#EXT-X-STREAM-INF:BANDWIDTH=1', 'v%7e.m3u8?a=%2f']),
      );
      expect(
        top.variants.single.uri.toString(),
        'https://cdn.example.com/audio/v%7e.m3u8?a=%2f',
      );
    });
  });
}
