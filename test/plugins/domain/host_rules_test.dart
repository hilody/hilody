import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/host_rules.dart';
import 'package:hilody/src/plugins/domain/package/wildcard_denylist.dart';

void main() {
  group('publicHostProblem', () {
    for (final host in [
      'xn--80ak6aa92e.com',
      'music.xn--p1ai',
      'a1.example.co.uk',
      'lrclib.net',
      'x.${'a' * 63}.com',
    ]) {
      test('accepts $host', () => expect(publicHostProblem(host), isNull));
    }

    for (final host in [
      'localhost',
      'api.localhost',
      '10.0.0.1',
      '127.0.0.1',
      '169.254.1.1',
      '127.0.0.0x1',
      '0x7f.0x1',
      '127.1.0x0',
      '1.2.3.4a',
      'example.1com',
      '[::1]',
      'music',
      'lyrics.test.net:8443',
      'lyrics.test.net/path',
      'user@lyrics.test.net',
      'printer.local',
      'nas.home.arpa',
      'box.localdomain',
      'a.internal',
      'a.lan',
      'a.test',
      'a.invalid',
      'a.example',
      'hidden.onion',
      'a.corp',
      'a.home',
      'a.intranet',
      'x.${'a' * 64}.com',
      '${List.filled(60, 'abcd').join('.')}.com',
      '',
      'a..b.com',
      '-a.example.com',
      'a-.example.com',
      'https://lyrics.test.net',
      'UPPER.example.com',
    ]) {
      test('refuses "$host"', () => expect(publicHostProblem(host), isNotNull));
    }
  });

  group('wildcardBaseDenied', () {
    test('a shared-hosting suffix is denied', () {
      expect(deniedWildcardBases, hasLength(22));
      for (final base in deniedWildcardBases) {
        expect(wildcardBaseDenied(base), isTrue, reason: base);
      }
    });

    test('a country registry name is denied', () {
      for (final base in ['co.uk', 'com.vn', 'com.br', 'or.jp', 'ac.nz']) {
        expect(wildcardBaseDenied(base), isTrue, reason: base);
      }
    });

    test('a vendor name under a registry is not', () {
      for (final base in ['vendor.co.jp', 'vendor.com.vn', 'example.com']) {
        expect(wildcardBaseDenied(base), isFalse, reason: base);
      }
    });

    test('a name under a multi-tenant suffix is denied', () {
      for (final base in [
        's3.amazonaws.com',
        'bucket.s3.amazonaws.com',
        'blob.core.windows.net',
        'ngrok.io',
        'ngrok-free.app',
        'trycloudflare.com',
        'googleusercontent.com',
        'lh3.googleusercontent.com',
      ]) {
        expect(wildcardBaseDenied(base), isTrue, reason: base);
      }
    });
  });
}
