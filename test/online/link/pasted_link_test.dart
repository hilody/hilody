import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';

String? norm(String text) => checkPastedLink('inst', text)?.normalized;

void main() {
  test('share links pass and keep the install id', () {
    expect(
      norm('https://youtu.be/dQw4w9WgXcQ'),
      'https://youtu.be/dQw4w9WgXcQ',
    );
    expect(norm('https://b23.tv/x'), 'https://b23.tv/x');
    expect(
      norm('https://music.youtube.com/watch?v=x'),
      'https://music.youtube.com/watch?v=x',
    );
    expect(checkPastedLink('inst', 'https://b23.tv/x')!.installId, 'inst');
  });

  test('http is rewritten, host lowercased, spaces and fragment removed', () {
    expect(norm('http://youtu.be/x'), 'https://youtu.be/x');
    expect(norm('HTTP://youtu.be/x'), 'https://youtu.be/x');
    expect(norm('  https://YouTu.BE/x  '), 'https://youtu.be/x');
    expect(norm('https://youtu.be/x#frag'), 'https://youtu.be/x');
    expect(norm('https://xn--bcher-kva.example/'), isNotNull);
  });

  test('a backslash is read as a slash before checking', () {
    expect(norm(r'https://audius.co\evil'), 'https://audius.co/evil');
    final c = norm(r'https://evil.example\@audius.co/');
    expect(c, 'https://evil.example/@audius.co/');
    expect(Uri.parse(c!).host, 'evil.example');
    expect(Uri.parse(c).userInfo, isEmpty);
  });

  test('unusable links give null, never a throw', () {
    for (final bad in [
      'ftp://a.example/x',
      'https://u:p@h.example/',
      'https://127.0.0.1/',
      'https://127.0.0.1/x',
      'http://nas.lan/x',
      'https://a.com:8443/x',
      'https://[::1]/',
      'https://localhost/',
      'https://nas.lan/',
      'https://host/',
      'https://*.zmdcdn.me/x',
      'https://audius.co:8443/',
      'https://audius.co:443/',
      'https://bücher.example/',
      'https://a.example/'.padRight(2049, 'a'),
      'https://a.example/\nx',
      '',
      '   ',
      'not a link',
      'https://',
      'https://%zz.example/',
      '//a.example/x',
    ]) {
      expect(() => checkPastedLink('i', bad), returnsNormally, reason: bad);
      expect(checkPastedLink('i', bad), isNull, reason: bad);
    }
  });

  test('hosts a browser reads as numbers are refused', () {
    for (final h in [
      '127.1',
      '0x7f.1',
      '0x7f.0.0.1',
      '0177.0.0.1',
      '10.1',
      '192.168.1',
      '0.0',
    ]) {
      expect(norm('https://$h/'), isNull, reason: h);
    }
  });

  test('odd spellings are refused or normalised as the code does', () {
    for (final bad in [
      'https://[::ffff:127.0.0.1]/',
      'https://@host.example/',
      r'https:\\a.example\x',
    ]) {
      expect(() => checkPastedLink('i', bad), returnsNormally, reason: bad);
    }
    expect(norm('https://[::ffff:127.0.0.1]/'), isNull);
    expect(norm(r'https:\\evil.example\x'), 'https://evil.example/x');
    expect(norm(r'https:\\\\127.0.0.1/'), isNull);
    expect(norm(r'https:\\127.0.0.1\x'), isNull);
    expect(norm('https://youtu.be./x'), isNull);
    expect(norm('https://%79outu.be/x'), 'https://youtu.be/x');
    expect(norm('https://@youtu.be/x'), 'https://youtu.be/x');
    expect(norm('https://youtu.be/x?y@evil'), 'https://youtu.be/x?y@evil');
    expect(Uri.parse(norm('https://youtu.be/x?y@evil')!).host, 'youtu.be');
  });
}
