import 'package:flutter_test/flutter_test.dart';

import 'plugin_test_support.dart';

const _hosts = ['music.example.com', '*.cdn.example.com'];

/// A streaming manifest whose `metadata.webPage` is [value].
Map<String, Object?> _manifest(Object? value, {List<String> hosts = _hosts}) {
  final json = streamingManifest(hosts: hosts);
  return json..['metadata'] = {...json['metadata']! as Map, 'webPage': value};
}

void main() {
  String? webPage(Object? value) =>
      parseOk(_manifest(value)).webPage?.toString();

  void refused(Object? value, {List<String> hosts = _hosts}) =>
      expectInvalid(_manifest(value, hosts: hosts), 'metadata.webPage');

  test('missing and null mean no page', () {
    expect(parseOk(streamingManifest(hosts: _hosts)).webPage, isNull);
    expect(webPage(null), isNull);
  });

  test('an https address on a plain host is kept, fragment included', () {
    expect(
      webPage('https://music.example.com/app?x=a@b#/home'),
      'https://music.example.com/app?x=a@b#/home',
    );
    expect(
      webPage('HTTPS://Music.Example.COM/A'),
      'https://music.example.com/A',
    );
  });

  test('an @ after the host is part of the page address', () {
    for (final url in const [
      'https://music.example.com//@artist',
      'https://music.example.com/#//@me',
      'https://music.example.com/r?next=https://u@x.com/',
    ]) {
      expect(webPage(url), url);
    }
  });

  test('a backslash is refused', () {
    refused(r'https:\\music.example.com:443/');
    refused(r'https:\\@music.example.com/');
  });

  test('only text is taken', () {
    refused(1);
    refused(['https://music.example.com/']);
  });

  test('only https addresses with an authority', () {
    refused('http://music.example.com/');
    refused('');
    refused('/abc');
    refused('music.example.com');
  });

  test('no user info, not even an empty one', () {
    refused('https://user@music.example.com/');
    refused('https://user:pw@music.example.com/');
    refused('https://@music.example.com/');
  });

  test('no written port, the default one too', () {
    refused('https://music.example.com:443/');
    refused('https://music.example.com:8443/');
  });

  test('any public host name, declared or not', () {
    for (final url in const [
      'https://other.example.com/',
      'https://a.cdn.example.com/',
    ]) {
      expect(webPage(url), url);
    }
    expect(
      parseOk(_manifest('https://music.example.com/', hosts: [])).webPage,
      isNotNull,
    );
  });

  test('no IP, local name or trailing dot', () {
    refused('https://127.0.0.1/');
    refused('https://[::1]/');
    refused('https://localhost/');
    refused('https://nas.lan/');
    refused('https://music.example.com./');
    refused('https://müsic.example.com/');
  });

  test('at most 2048 characters', () {
    const base = 'https://music.example.com/';
    final longest = base + 'a' * (2048 - base.length);
    expect(webPage(longest), longest);
    refused('${longest}a');
  });
}
