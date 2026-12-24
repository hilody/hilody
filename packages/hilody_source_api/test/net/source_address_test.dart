import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

void main() {
  /// Accepted inputs and the normalised text they become.
  const accepted = <String, String>{
    'http://192.168.1.5:4533': 'http://192.168.1.5:4533',
    'https://music.example.com': 'https://music.example.com',
    'HTTPS://Music.Example.COM': 'https://music.example.com',
    'http://nas.local': 'http://nas.local',
    'http://nas.local:8080/': 'http://nas.local:8080',
    'http://media.lan/dav': 'http://media.lan/dav',
    'http://nas': 'http://nas',
    'http://my_nas.home': 'http://my_nas.home',
    'http://100.64.0.1:8096': 'http://100.64.0.1:8096',
    'http://100.127.255.254': 'http://100.127.255.254',
    'http://127.0.0.1:3000': 'http://127.0.0.1:3000',
    'http://localhost:4040': 'http://localhost:4040',
    'http://[::1]:8080': 'http://[::1]:8080',
    'http://[::1]': 'http://[::1]',
    'https://[2001:DB8::1]:8443/music': 'https://[2001:db8::1]:8443/music',
    'http://[fd00::10]/dav/': 'http://[fd00::10]/dav',
    'http://example.com:80': 'http://example.com',
    'https://example.com:443/': 'https://example.com',
    'https://example.com:80': 'https://example.com:80',
    'http://example.com:443': 'http://example.com:443',
    'http://example.com/Music/Library/': 'http://example.com/Music/Library',
    'http://example.com///': 'http://example.com',
    'http://example.com.': 'http://example.com',
    '  http://example.com/x  ': 'http://example.com/x',
    'http://a-b.example.com': 'http://a-b.example.com',
    'http://bücher.example': 'http://xn--bcher-kva.example',
    'http://BÜCHER.example': 'http://xn--bcher-kva.example',
    'http://例え.jp': 'http://xn--r8jz45g.jp',
    'http://example.com/a%20b': 'http://example.com/a%20b',
    'http://example.com/a%20B': 'http://example.com/a%20B',
    'http://example.com:65535': 'http://example.com:65535',
    'http://example.com:1': 'http://example.com:1',
  };

  /// Refused inputs and the reason shown to the user.
  const refused = <String, SourceAddressError>{
    '': SourceAddressError.empty,
    '   ': SourceAddressError.empty,
    'nas.local': SourceAddressError.missingScheme,
    '192.168.1.5:8096': SourceAddressError.missingScheme,
    'localhost:4533': SourceAddressError.missingScheme,
    'javascript:alert(1)': SourceAddressError.missingScheme,
    'ftp://example.com': SourceAddressError.unsupportedScheme,
    'file:///etc/passwd': SourceAddressError.unsupportedScheme,
    'ws://example.com': SourceAddressError.unsupportedScheme,
    'smb://nas/music': SourceAddressError.unsupportedScheme,
    'http://': SourceAddressError.missingHost,
    'https:///path': SourceAddressError.missingHost,
    'http://:8080': SourceAddressError.missingHost,
    'http://user@example.com': SourceAddressError.userInfo,
    'http://user:pass@example.com': SourceAddressError.userInfo,
    'http://:pass@example.com/': SourceAddressError.userInfo,
    'http://example.com@evil.com': SourceAddressError.userInfo,
    'http://example.com/?token=abc': SourceAddressError.query,
    'http://example.com?x=1': SourceAddressError.query,
    'http://example.com/#top': SourceAddressError.fragment,
    'http://example.com#top': SourceAddressError.fragment,
    'http://example.com:0': SourceAddressError.invalidPort,
    'http://example.com:65536': SourceAddressError.invalidPort,
    'http://example.com:abc': SourceAddressError.invalidPort,
    'http://example.com:-1': SourceAddressError.invalidPort,
    'http://example.com:': SourceAddressError.invalidPort,
    'http://999.1.1.1': SourceAddressError.invalidHost,
    'http://1.2.3': SourceAddressError.invalidHost,
    'http://-bad.example': SourceAddressError.invalidHost,
    'http://bad..example': SourceAddressError.invalidHost,
    'http://bad host.example': SourceAddressError.malformed,
    'http://ex\u0000ample.com': SourceAddressError.malformed,
    'http://[::1': SourceAddressError.malformed,
    'http://[::1]x': SourceAddressError.malformed,
    'http://[not-an-address]': SourceAddressError.invalidHost,
    'http://[1.2.3.4]': SourceAddressError.invalidHost,
    'http://exa!mple.com': SourceAddressError.invalidHost,
    'http://\u{D83D}example.com': SourceAddressError.invalidHost,
  };

  group('accepts and normalises', () {
    accepted.forEach((input, expected) {
      test(input.trim().isEmpty ? '<blank>' : input, () {
        final parsed = SourceAddress.parse(input);
        expect(parsed.isOk, isTrue, reason: 'parse of $input failed');
        expect(
          (parsed as Ok<SourceAddress, SourceAddressError>).value.toString(),
          expected,
        );
      });
    });
  });

  group('refuses', () {
    refused.forEach((input, error) {
      test('${input.replaceAll('\u0000', '<NUL>')} -> ${error.name}', () {
        final parsed = SourceAddress.parse(input);
        expect(parsed, isA<Err<SourceAddress, SourceAddressError>>());
        expect((parsed as Err<SourceAddress, SourceAddressError>).error, error);
      });
    });
  });

  group('fields', () {
    SourceAddress ok(String input) => (SourceAddress.parse(
      input,
    ) as Ok<SourceAddress, SourceAddressError>).value;

    test('the default port is filled in but not printed', () {
      expect(ok('http://a.example').port, 80);
      expect(ok('https://a.example').port, 443);
      expect(ok('https://a.example').isHttps, isTrue);
      expect(ok('http://a.example:8080').port, 8080);
    });

    test('host keys are the same for the same server', () {
      expect(ok('HTTP://A.example/').hostKey, 'a.example:80');
      expect(ok('http://a.example:80/x').hostKey, 'a.example:80');
      expect(ok('http://[::1]:9').hostKey, '[::1]:9');
      expect(sourceHostKey(Uri.parse('http://A.example/x')), 'a.example:80');
      expect(
        sourceHostKey(Uri.parse('https://a.example:8443')),
        'a.example:8443',
      );
      expect(sourceHostKey(Uri.parse('http://[::1]:9/')), '[::1]:9');
    });

    test('the same server written two ways is equal', () {
      expect(ok('http://NAS.local:80/'), ok('http://nas.local'));
      expect(
        ok('http://NAS.local:80/').hashCode,
        ok('http://nas.local').hashCode,
      );
      expect(ok('http://nas.local/A'), isNot(ok('http://nas.local/a')));
    });

    test('uri has the path without a trailing slash', () {
      expect(ok('https://a.example/dav/').uri.path, '/dav');
      expect(ok('https://a.example/').uri.path, '');
      expect(ok('https://[::1]:8443/x').uri.host, '::1');
    });

    test('normalising twice changes nothing', () {
      for (final input in accepted.keys) {
        final once = ok(input).toString();
        expect(ok(once).toString(), once, reason: input);
      }
    });
  });

  group('http roots', () {
    test('the same server gives the same stored text', () {
      String? root(String input) =>
          normalizeHttpRoot(input).fold((v) => v, (_) => null);
      expect(root('HTTP://Nas.local:80/'), 'http://nas.local');
      expect(root('http://nas.local'), 'http://nas.local');
      expect(root('http://nas.local/Music'), 'http://nas.local/Music');
      expect(root('http://nas.local?a=1'), isNull);
      expect(root('http://u:p@nas.local'), isNull);
    });

    test('same server means scheme, host and port', () {
      expect(
        sameHttpServer('http://a.example/x', 'http://A.example/y'),
        isTrue,
      );
      expect(
        sameHttpServer('http://a.example', 'http://a.example:81'),
        isFalse,
      );
      expect(
        sameHttpServer('http://a.example:443', 'https://a.example'),
        isFalse,
      );
      expect(sameHttpServer('', ''), isFalse);
    });
  });
}
