import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/run/web_session.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';

import 'plugin_test_support.dart';

PluginManifest _manifest([String? webPage]) {
  final json = withMeta((m) {
    if (webPage != null) m['webPage'] = webPage;
  });
  return (parseManifest(jsonEncode(json)) as Ok).value as PluginManifest;
}

void main() {
  const grants = {'p': (installedAt: 5, host: 'music.example.com')};
  final site = _manifest('https://music.example.com/');

  String? host(int installedAt, PluginManifest? manifest) =>
      grantedSessionHost(grants, 'p', installedAt, manifest);

  test('holds for the install and the site the user allowed', () {
    expect(host(5, site), 'music.example.com');
    expect(grantedSessionHost(grants, 'other', 5, site), isNull);
  });

  test('an update that declares another site loses it', () {
    expect(host(5, _manifest('https://mail.example.com/')), isNull);
    expect(host(5, _manifest()), isNull);
    expect(host(5, null), isNull);
  });

  test('a reinstall loses it', () => expect(host(6, site), isNull));

  test('a stored value of the wrong shape allows nothing', () {
    expect(() => decodeWebSessions('on'), throwsFormatException);
    expect(
      decodeWebSessions({
        'a': true,
        'b': {'at': '5', 'host': 'x.com'},
        'c': {'at': 5},
      }),
      isEmpty,
    );
    expect(
      decodeWebSessions({
        'p': {'at': 5, 'host': 'music.example.com'},
      }),
      grants,
    );
  });
}
