import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/run/web_session.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';

import '../../support/memory_settings_store.dart';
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
    expect(() => decodeWebSessions('on', () => 'here'), throwsFormatException);
    expect(
      decodeWebSessions({
        'a': true,
        'b': {'at': '5', 'host': 'x.com', 'device': 'here'},
        'c': {'at': 5, 'device': 'here'},
      }, () => 'here'),
      isEmpty,
    );
  });

  test('only this device allows it', () {
    Object stored(String? device) => {
      'p': {'at': 5, 'host': 'music.example.com', 'device': ?device},
    };
    expect(decodeWebSessions(stored('here'), () => 'here'), grants);
    // Restored or moved: the settings came, the device id did not.
    expect(decodeWebSessions(stored('there'), () => 'here'), isEmpty);
    // Saved by an earlier version.
    expect(decodeWebSessions(stored(null), () => 'here'), isEmpty);
  });

  test(
    'a switch on survives a restart, not a move to another device',
    () async {
      final store = MemorySettingsStore();
      ProviderContainer app(String device) {
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(store),
            deviceIdProvider.overrideWithValue(device),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      await app('old')
          .read(webSessionProvider.notifier)
          .allow('p', grants['p']!);
      expect(app('old').read(webSessionProvider), grants);
      expect(app('new').read(webSessionProvider), isEmpty);
    },
  );

  test('a permission taken back is counted, one never given is not', () async {
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        deviceIdProvider.overrideWithValue('here'),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(webSessionProvider.notifier);
    final before = WebSessionNotifier.revocations;

    await notifier.revoke('p');
    expect(WebSessionNotifier.revocations, before);

    await notifier.allow('p', grants['p']!);
    expect(WebSessionNotifier.revocations, before);
    await notifier.revokeSite('music.example.com');
    expect(WebSessionNotifier.revocations, before + 1);
  });
}
