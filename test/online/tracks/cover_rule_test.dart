import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/tracks/cover_rule.dart';

String? rule(
  String? url, {
  List<String> typed = const [],
  List<String> config = const [],
}) => persistableCoverUrl(
  url,
  typedHosts: typedHostsOf(typed),
  configValues: [...typed, ...config],
);

void main() {
  group('kept', () {
    for (final url in [
      'https://i.ytimg.com/vi/x/hq720.jpg?sqp=abc&rs=def',
      'https://usercontent.jamendo.com/?type=album&id=1&width=300',
      'https://creatornode.audius.co/content/cover/480x480.jpg',
      'https://a.b.hdslb.com/x.jpg',
    ]) {
      test(url, () => expect(rule(url), url));
    }

    test('a config value that only shares letters with a segment', () {
      expect(
        rule('https://i.ytimg.com/vi/abcdef/a.jpg', config: ['abc']),
        isNotNull,
      );
    });
  });

  group('refused', () {
    const subsonic =
        'https://music.example.net/rest/getCoverArt.view?id=1&u=me&t=abc&s=salt';
    final cases = <String, String?>{
      'null': null,
      'http': 'http://i.ytimg.com/vi/x.jpg',
      'local name': 'https://nas.lan/x.jpg',
      'userinfo': 'https://me:pw@i.ytimg.com/x.jpg',
      'port 443': 'https://i.ytimg.com:443/x.jpg',
      'other port': 'https://i.ytimg.com:8443/x.jpg',
      'ip literal': 'https://203.0.113.9/x.jpg',
      'X-Plex-Token': 'https://i.ytimg.com/x.jpg?X-Plex-Token=abc',
      'X-Emby-Token': 'https://i.ytimg.com/x.jpg?X-Emby-Token=abc',
      'jwt': 'https://i.ytimg.com/x.jpg?jwt=abc',
      'sid': 'https://i.ytimg.com/x.jpg?SID=abc',
      'a name ending in key': 'https://i.ytimg.com/x.jpg?client_key=abc',
      'a name holding secret': 'https://i.ytimg.com/x.jpg?clientSecret=abc',
      'a name holding session': 'https://i.ytimg.com/x.jpg?sessionid=abc',
      'token': 'https://i.ytimg.com/x.jpg?token=abc',
      'a name holding auth': 'https://i.ytimg.com/x.jpg?authsig=abc',
      'a name holding signature': 'https://i.ytimg.com/x.jpg?X-Signature=abc',
      'a name holding pass': 'https://i.ytimg.com/x.jpg?passwd=abc',
      'a name holding credential': 'https://i.ytimg.com/x.jpg?X-Credential=abc',
      'sig': 'https://i.ytimg.com/x.jpg?sig=abc',
      'sign': 'https://i.ytimg.com/x.jpg?sign=abc',
      'API_KEY in upper case': 'https://i.ytimg.com/x.jpg?API_KEY=abc',
      'fragment': 'https://i.ytimg.com/x.jpg#frag',
      'subsonic signature': subsonic,
      'X-Amz-Signature': 'https://i.ytimg.com/x.jpg?X-Amz-Signature=ab',
      'X-Amz-Credential': 'https://i.ytimg.com/x.jpg?X-Amz-Credential=ab',
      'X-Amz-Security-Token':
          'https://i.ytimg.com/x.jpg?x-amz-security-token=a',
      'Key-Pair-Id': 'https://i.ytimg.com/x.jpg?Key-Pair-Id=K1',
      'Policy': 'https://i.ytimg.com/x.jpg?Policy=eyJ',
      'hdnts': 'https://i.ytimg.com/x.jpg?hdnts=exp~1~hmac~a',
      'hmac': 'https://i.ytimg.com/x.jpg?HMAC=abc',
      'bad escape in the query': 'https://i.ytimg.com/x.jpg?q=%FF',
      'bad escape in the path': 'https://i.ytimg.com/%FF.jpg',
    };
    cases.forEach((name, url) => test(name, () => expect(rule(url), isNull)));

    test('a host the user typed, however it was typed', () {
      const art = 'https://music.example.net/c.jpg';
      expect(rule(art), art);
      for (final typed in [
        'https://music.example.net/rest',
        'http://music.example.net:4533',
        'music.example.net',
        'Music.Example.NET:4533',
        ' music.example.net. ',
      ]) {
        expect(rule(art, typed: [typed]), isNull, reason: typed);
      }
      // An e-mail address is a user name, not a server.
      expect(rule(art, typed: ['me@music.example.net']), art);
    });

    test('a host only the plugin storage holds is kept', () {
      const art = 'https://i.ytimg.com/vi/x.jpg';
      expect(rule(art, config: ['https://i.ytimg.com/api']), art);
    });

    test('a query value equal to a config value', () {
      expect(
        rule(
          'https://usercontent.jamendo.com/?id=1&c=secret123',
          config: ['secret123'],
        ),
        isNull,
      );
    });

    test('a path segment equal to a config value', () {
      expect(
        rule('https://i.ytimg.com/secret123/x.jpg', config: ['secret123']),
        isNull,
      );
      expect(rule('https://i.ytimg.com/a%20b/x.jpg', config: ['a b']), isNull);
    });

    test('an empty config value never matches', () {
      expect(rule('https://i.ytimg.com/vi/x.jpg', config: ['']), isNotNull);
    });

    test('a bad percent escape returns null and never throws', () {
      expect(() => rule('https://i.ytimg.com/%FF.jpg'), returnsNormally);
      expect(() => rule('https://i.ytimg.com/x.jpg?q=%FF'), returnsNormally);
    });

    test('a URL over 2048 characters', () {
      final long = 'https://i.ytimg.com/${'a' * 2048}.jpg';
      expect(long.length, greaterThan(2048));
      expect(rule(long), isNull);
    });
  });
}
